<?php

namespace Tests\Feature\Performance;

use App\Events\GroupOneTimeChangedEvent;
use App\Models\Group;
use App\Models\GroupMember;
use App\Models\GroupMessage;
use App\Models\GroupMessageRead;
use App\Models\GroupMessageUserStatus;
use App\Models\MessageEmoji;
use App\Models\User;
use App\Services\OneTimeMediaService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Collection;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Event;
use Illuminate\Support\Facades\Route;
use Illuminate\Support\Facades\Storage;
use PHPUnit\Framework\Attributes\Test;
use Tests\TestCase;

/**
 * Locks how many database queries opening a group conversation
 * (`GET /api/auth/group/{group_id}/messages`) runs, so it stays fast when
 * the database is a few milliseconds away.
 *
 * It used to run several queries per message (160 for 36 messages, 304 for 72); the
 * count must not depend on how many messages or members the group has.
 */
class GroupMessagesQueryCountTest extends TestCase
{
    use RefreshDatabase;

    /** Messages one call of {@see exchange()} leaves in the thread. */
    private const MESSAGES_PER_EXCHANGE = 12;

    /** @var list<string> SQL of every query since the last reset. */
    private array $queries = [];

    protected function setUp(): void
    {
        parent::setUp();
        Storage::fake('local');
        Event::fake([GroupOneTimeChangedEvent::class]);
        $this->travelTo('2026-12-30 12:00:00');
        DB::listen(function ($query) {
            $this->queries[] = $query->sql;
        });
        // The request comes from an app that shows one-time media.
        $this->withHeader(OneTimeMediaService::CLIENT_HEADER, '1');
    }

    /** The query count is the same for 8 members with 36 messages and for twice that, and small. */
    #[Test]
    public function group_thread_runs_the_same_few_queries_when_members_and_messages_double(): void
    {
        [$viewer, $group] = $this->groupWithThread(members: 8, exchanges: 3);
        [$bigViewer, $bigGroup] = $this->groupWithThread(members: 16, exchanges: 6);

        $small = $this->threadQueries($viewer, $group, 3 * self::MESSAGES_PER_EXCHANGE);
        $big = $this->threadQueries($bigViewer, $bigGroup, 6 * self::MESSAGES_PER_EXCHANGE);

        $this->assertSame($small, $big, 'Opening a group runs more queries when it has more messages or members (N+1).');
        // 24 today = last activity stamp (1) + the group and the membership
        // check (2) + one-time cleanup of this group (3: live media, their
        // reactions, who has not finished) + the page (2: count, messages) +
        // senders (1) + read receipts (2: rows, readers) + the person's own
        // row per message (1) + replied-to messages (3: messages, senders,
        // the person's rows) + rows for messages older than per-member rows
        // (2: insert, read back) + receipts of the person's own messages (2:
        // members with what their apps fetched, every member's row) + which
        // reactions to hold back (2) + emojis (2: rows, who reacted) + the
        // admin check (1). Signing in adds none here (actingAs); a real
        // token adds one.
        $this->assertSame(24, $small);
    }

    /** Opens [$group] as [$viewer] and returns how many queries it ran. */
    private function threadQueries(User $viewer, Group $group, int $expectedMessages): int
    {
        // A real request builds its controller anew, which stamps the person's
        // last activity (one query); the test app would reuse the first one.
        foreach (Route::getRoutes() as $route) {
            $route->flushController();
        }
        $this->queries = [];

        $response = $this->actingAs($viewer, 'api')->getJson("/api/auth/group/{$group->id}/messages")->assertOk();

        $this->assertCount($expectedMessages, $response->json('data.messages'));

        return count($this->queries);
    }

    /**
     * A group of [$members] people with [$exchanges] rounds of every kind of
     * message the thread shows.
     *
     * @return array{0: User, 1: Group} The person who opens it, and the group.
     */
    private function groupWithThread(int $members, int $exchanges): array
    {
        $viewer = User::factory()->create();
        $others = User::factory()->count($members - 1)->create();
        $group = Group::factory()->create(['created_by' => $viewer->id]);
        GroupMember::factory()->admin()->create(['group_id' => $group->id, 'user_id' => $viewer->id]);
        foreach ($others as $member) {
            GroupMember::factory()->create(['group_id' => $group->id, 'user_id' => $member->id]);
        }
        $everyone = $others->concat([$viewer]);

        for ($i = 0; $i < $exchanges; $i++) {
            $this->exchange($group, $everyone, $viewer, $others[$i % $others->count()], $others[($i + 1) % $others->count()], $i);
        }
        // Half of the others' apps have fetched everything sent so far.
        User::whereIn('id', $others->take(intdiv($members, 2))->pluck('id'))->update(['delivered_up_to' => now()]);

        return [$viewer, $group];
    }

    /**
     * One round between the viewer, [$amy] and [$ben]: texts, a reply, sealed
     * media in both directions, reactions in both directions, one-time
     * photos in both directions with a reaction, a message from before
     * per-member rows existed, emojis and read receipts.
     *
     * @param  Collection<int, User>  $everyone  Every member of the group.
     */
    private function exchange(Group $group, Collection $everyone, User $viewer, User $amy, User $ben, int $round): void
    {
        $send = function (User $from, array $attributes, bool $sealed = false) use ($group, $everyone): GroupMessage {
            $this->travel(1)->seconds();
            $message = GroupMessage::factory()->create(['group_id' => $group->id, 'sender_id' => $from->id] + $attributes);
            // As the send endpoint does: one row per member, the sender's own unsealed.
            GroupMessageUserStatus::insert($everyone->map(fn (User $member) => [
                'message_id' => $message->id,
                'user_id' => $member->id,
                'is_viewed' => false,
                'is_blurred' => $sealed && $member->id !== $from->id,
                'created_at' => now(),
                'updated_at' => now(),
            ])->all());

            return $message;
        };
        $status = fn (GroupMessage $message, User $member) => GroupMessageUserStatus::where('message_id', $message->id)
            ->where('user_id', $member->id);
        $photo = ['file' => 'fake/path/group-photo.jpg', 'text' => null];
        $reaction = ['message_type' => 'reaction', 'file' => 'fake/path/reaction.mp4', 'text' => null];

        // The viewer's text: read by one member, or by everybody in the first round.
        $text = $send($viewer, ['text' => 'Who is coming tonight?']);
        foreach ($round === 0 ? $everyone->reject(fn (User $member) => $member->is($viewer)) : [$amy] as $reader) {
            GroupMessageRead::create(['group_message_id' => $text->id, 'user_id' => $reader->id, 'read_at' => now()]);
        }
        MessageEmoji::create(['message_type' => 'group', 'message_id' => $text->id, 'user_id' => $amy->id, 'emoji' => '👍']);

        // A text the viewer has read, and a reply to the viewer's text.
        $read = $send($amy, ['text' => 'Me!']);
        GroupMessageRead::create(['group_message_id' => $read->id, 'user_id' => $viewer->id, 'read_at' => now()]);
        $send($ben, ['text' => 'Maybe', 'reply_to_message_id' => $text->id]);

        // A sealed photo the viewer has not opened.
        $send($amy, $photo, sealed: true);

        // The viewer's photo, opened by one member who reacted to it.
        $mine = $send($viewer, $photo, sealed: true);
        $status($mine, $ben)->update(['is_viewed' => true, 'is_blurred' => false]);
        $send($ben, $reaction + ['reply_to_message_id' => $mine->id]);
        MessageEmoji::create(['message_type' => 'group', 'message_id' => $mine->id, 'user_id' => $viewer->id, 'emoji' => '😂']);

        // A photo the viewer opened and reacted to; its sender watched the
        // reaction in every other round.
        $theirs = $send($ben, $photo, sealed: true);
        $status($theirs, $viewer)->update(['is_viewed' => true, 'is_blurred' => false]);
        $myReaction = $send($viewer, $reaction + ['reply_to_message_id' => $theirs->id]);
        $status($myReaction, $ben)->update(['is_viewed' => $round % 2 === 0]);

        // The viewer's one-time photo: one member opened it and reacted, and
        // the viewer is watching that reaction right now.
        $myOnce = $send($viewer, ['file' => "one-time/group/mine-$round.jpg", 'text' => null, 'one_time' => true], sealed: true);
        $status($myOnce, $ben)->update(['opened_at' => now()]);
        $onceReaction = $send($ben, [
            'message_type' => 'reaction', 'file' => "one-time/group/reaction-$round.mp4", 'text' => null,
            'one_time' => true, 'reply_to_message_id' => $myOnce->id,
        ]);
        $status($onceReaction, $viewer)->update(['opened_at' => now()]);

        // A one-time photo the viewer has not opened.
        $send($amy, ['file' => "one-time/group/theirs-$round.jpg", 'text' => null, 'one_time' => true], sealed: true);

        // A message from before per-member rows existed: opening the thread
        // creates the viewer's row.
        $this->travel(1)->seconds();
        GroupMessage::factory()->create(['group_id' => $group->id, 'sender_id' => $amy->id, 'text' => 'An old one']);
    }
}

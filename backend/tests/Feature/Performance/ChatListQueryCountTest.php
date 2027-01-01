<?php

namespace Tests\Feature\Performance;

use App\Models\Chat;
use App\Models\ChatSetting;
use App\Models\Group;
use App\Models\GroupMember;
use App\Models\GroupMessage;
use App\Models\GroupMessageRead;
use App\Models\GroupMessageUserStatus;
use App\Models\MessageEmoji;
use App\Models\Room;
use App\Models\User;
use Illuminate\Cache\DatabaseStore;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Route;
use PHPUnit\Framework\Attributes\Test;
use Tests\TestCase;

/**
 * Locks how many database queries the chat list (`GET /api/auth/chat/list`)
 * runs, so it stays fast when the database is a few milliseconds away.
 *
 * The list used to run several queries per conversation (60 for ten chats, 112 for twenty);
 * the count must not depend on how many conversations the person has.
 */
class ChatListQueryCountTest extends TestCase
{
    use RefreshDatabase;

    /** @var list<string> SQL of every query since the last reset. */
    private array $queries = [];

    protected function setUp(): void
    {
        parent::setUp();
        $this->travelTo('2026-12-30 12:00:00');
        DB::listen(function ($query) {
            $this->queries[] = $query->sql;
        });
        // The first chat list of the hour also runs the one-time media
        // cleanup after it answers (OneTimeMediaService::sweepEverywhereHourly);
        // mark this hour as done so the count below is an ordinary open.
        Cache::put('one-time-media:last-sweep', true, now()->addHour());
    }

    /** The query count is the same for 10 and for 20 conversations, and small. */
    #[Test]
    public function chat_list_runs_the_same_few_queries_for_ten_and_for_twenty_conversations(): void
    {
        $ten = $this->viewerWithConversations(5);
        $twenty = $this->viewerWithConversations(10);

        $forTen = $this->chatListQueries($ten, 10);
        $forTwenty = $this->chatListQueries($twenty, 20);

        $this->assertSame($forTen, $forTwenty, 'The chat list runs more queries when there are more conversations (N+1).');
        // 18 today = last activity stamp (1) + delivered receipts (3: stamp
        // the person, find rooms with undelivered messages, mark them
        // delivered) + chat settings (1) + people chatted with (1, carrying
        // each last message id) + last 1:1 messages (1) + 1:1 unread counts
        // (1) + rooms (1) + 1:1 emoji previews (2: rows, who reacted) +
        // groups (1, carrying member count and last message id) + last group
        // messages (1) + their senders (1) + the person's view state of them
        // (1) + group unread counts (1) + group emoji previews (2: rows, who
        // reacted). Signing in adds none here (actingAs); a real token adds one.
        //
        // Plus one where the cache itself lives in the database (the
        // "PHP Tests (MySQL 8.4)" job, as on AWS): the "cleanup already ran
        // this hour?" check of sweepEverywhereHourly reads its cache row,
        // `select * from cache where key in (?)`. The array cache of the
        // plain job answers that from memory. Still fixed per open.
        $cacheReads = Cache::getStore() instanceof DatabaseStore ? 1 : 0;
        $this->assertSame(18 + $cacheReads, $forTen);
    }

    /** Opens the chat list as [$viewer] and returns how many queries it ran. */
    private function chatListQueries(User $viewer, int $expectedChats): int
    {
        // A real request builds its controller anew, which stamps the person's
        // last activity (one query); the test app would reuse the first one.
        foreach (Route::getRoutes() as $route) {
            $route->flushController();
        }
        $this->queries = [];

        $response = $this->actingAs($viewer, 'api')->getJson('/api/auth/chat/list')->assertOk();

        $this->assertCount($expectedChats, $response->json('data.chats'));

        return count($this->queries);
    }

    /**
     * A person with [$each] 1:1 conversations and [$each] groups, every one
     * with unread messages, media, a reaction and an emoji.
     */
    private function viewerWithConversations(int $each): User
    {
        $viewer = User::factory()->create();
        for ($i = 0; $i < $each; $i++) {
            $this->travel(1)->minutes();
            $this->directConversation($viewer, muted: $i === 0, viewerSpeaksLast: $i % 2 === 0);
            $this->groupConversation($viewer, viewerSpeaksLast: $i % 2 === 1);
        }

        return $viewer;
    }

    /** A 1:1 chat: an unread text, a sealed photo, an emoji, and maybe the viewer's reaction last. */
    private function directConversation(User $viewer, bool $muted, bool $viewerSpeaksLast): void
    {
        $partner = User::factory()->create(['last_activity_at' => now()]);
        $room = Room::factory()->between($viewer, $partner)->create();
        $fromPartner = ['sender_id' => $partner->id, 'receiver_id' => $viewer->id, 'room_id' => $room->id];

        $text = Chat::factory()->create($fromPartner + ['text' => 'Hello there']);
        $this->travel(1)->seconds();
        $photo = Chat::factory()->blurredMedia()->create($fromPartner);
        $this->travel(1)->seconds();
        MessageEmoji::create(['message_type' => 'single', 'message_id' => $text->id, 'user_id' => $partner->id, 'emoji' => '👍']);
        if ($viewerSpeaksLast) {
            $this->travel(1)->seconds();
            Chat::factory()->reactionTo($photo)->create([
                'sender_id' => $viewer->id, 'receiver_id' => $partner->id, 'room_id' => $room->id,
            ]);
        }
        if ($muted) {
            ChatSetting::create(['user_id' => $viewer->id, 'chat_type' => 'single', 'chat_id' => $partner->id, 'muted_until' => now()->addDay()]);
        }
    }

    /** A group of three: a text the viewer read, a sealed photo, an emoji, and maybe the viewer's text last. */
    private function groupConversation(User $viewer, bool $viewerSpeaksLast): void
    {
        [$amy, $ben] = User::factory()->count(2)->create();
        $group = Group::factory()->create(['created_by' => $viewer->id]);
        foreach ([$viewer, $amy, $ben] as $member) {
            GroupMember::factory()->create(['group_id' => $group->id, 'user_id' => $member->id]);
        }

        $text = GroupMessage::factory()->create(['group_id' => $group->id, 'sender_id' => $amy->id]);
        GroupMessageRead::create(['group_message_id' => $text->id, 'user_id' => $viewer->id, 'read_at' => now()]);
        $this->travel(1)->seconds();
        $photo = GroupMessage::factory()->withMedia()->create(['group_id' => $group->id, 'sender_id' => $ben->id]);
        GroupMessageUserStatus::create(['message_id' => $photo->id, 'user_id' => $viewer->id, 'is_blurred' => true, 'is_viewed' => false]);
        $this->travel(1)->seconds();
        MessageEmoji::create(['message_type' => 'group', 'message_id' => $photo->id, 'user_id' => $amy->id, 'emoji' => '😂']);
        if ($viewerSpeaksLast) {
            $this->travel(1)->seconds();
            GroupMessage::factory()->create(['group_id' => $group->id, 'sender_id' => $viewer->id]);
        }
    }
}

<?php

namespace Tests\Feature\Group;

use App\Events\GroupMessageSendEvent;
use App\Models\Group;
use App\Models\GroupMember;
use App\Models\GroupMessage;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Collection;
use Illuminate\Support\Facades\Event;
use PHPUnit\Framework\Attributes\Test;
use Tests\TestCase;

/**
 * A live group reaction carries its video only to members allowed to watch
 * it (the original's sender and members who already reacted), matching the
 * react-to-unlock rule of the chat fetch. Everyone else gets it without the
 * video, so their app can count it as waiting.
 */
class GroupReactionBroadcastTest extends TestCase
{
    use RefreshDatabase;

    /** @return Collection<int, GroupMessageSendEvent> The events sent for $message. */
    private function sentFor(GroupMessage $message): Collection
    {
        Event::fake([GroupMessageSendEvent::class]);
        GroupMessageSendEvent::sendToMembers($message);

        return collect(Event::dispatched(GroupMessageSendEvent::class))->map(fn ($call) => $call[0]);
    }

    #[Test]
    public function a_reaction_reaches_members_who_have_not_reacted_without_its_video(): void
    {
        [$owner, $reacted, $waiting, $reactor] = User::factory()->count(4)->create()->all();
        $group = Group::factory()->create(['created_by' => $owner->id]);
        foreach ([$owner, $reacted, $waiting, $reactor] as $user) {
            GroupMember::factory()->create(['group_id' => $group->id, 'user_id' => $user->id]);
        }
        $original = GroupMessage::factory()->withMedia()->create(['group_id' => $group->id, 'sender_id' => $owner->id]);
        $reaction = fn (User $by) => GroupMessage::factory()->withMedia()->create([
            'group_id' => $group->id, 'sender_id' => $by->id,
            'message_type' => 'reaction', 'reply_to_message_id' => $original->id,
        ]);
        $reaction($reacted);
        $new = $reaction($reactor);

        $events = $this->sentFor($new);

        $this->assertCount(2, $events);
        [$withVideo, $withoutVideo] = [$events->firstWhere('withoutMedia', false), $events->firstWhere('withoutMedia', true)];
        $this->assertEqualsCanonicalizing([$owner->id, $reacted->id, $reactor->id], $withVideo->userIds);
        $this->assertSame([$waiting->id], $withoutVideo->userIds);
        $this->assertSame(["private-group-message.{$waiting->id}"], array_map(fn ($c) => $c->name, $withoutVideo->broadcastOn()));
        $this->assertNull($withoutVideo->broadcastWith()['message']['file']);
        $this->assertSame('reaction', $withoutVideo->broadcastWith()['message']['message_type']);
    }

    #[Test]
    public function a_normal_message_goes_to_every_member_once(): void
    {
        $message = GroupMessage::factory()->withMedia()->create();

        $events = $this->sentFor($message);

        $this->assertCount(1, $events);
        $this->assertNull($events->first()->userIds);
        $this->assertFalse($events->first()->withoutMedia);
    }
}

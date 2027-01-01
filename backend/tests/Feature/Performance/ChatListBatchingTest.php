<?php

namespace Tests\Feature\Performance;

use App\Models\Chat;
use App\Models\Group;
use App\Models\GroupMember;
use App\Models\GroupMessage;
use App\Models\GroupMessageRead;
use App\Models\GroupMessageUserStatus;
use App\Models\Room;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use PHPUnit\Framework\Attributes\Test;
use Tests\TestCase;

/**
 * Locks the values the chat list (`GET /api/auth/chat/list`) and the group
 * thread (`GET /api/auth/group/{group_id}/messages`) give each conversation
 * and each message.
 *
 * Both look everything up once for all rows. The query-count tests next to
 * this one would still pass if such a lookup handed one conversation's
 * numbers to another; these would not.
 */
class ChatListBatchingTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        $this->travelTo('2026-12-30 12:00:00');
    }

    /** Every chat-list row carries its own room, unread count, last message, sender name and member count. */
    #[Test]
    public function chat_list_gives_each_conversation_its_own_unread_count_last_message_and_member_count(): void
    {
        $viewer = User::factory()->create();
        $amy = User::factory()->create(['first_name' => 'Amy']);
        $ben = User::factory()->create(['first_name' => 'Ben']);
        $this->makeFriends($viewer, $amy, $ben);
        $amyRoom = Room::factory()->between($viewer, $amy)->create();
        $benRoom = Room::factory()->between($viewer, $ben)->create();
        $direct = function (User $from, Room $room, string $text, string $status = 'sent') use ($viewer): void {
            $this->travel(1)->seconds();
            Chat::factory()->create([
                'sender_id' => $from->id, 'receiver_id' => $viewer->id, 'room_id' => $room->id,
                'text' => $text, 'status' => $status,
            ]);
        };
        $inGroup = function (Group $group, User $from, string $text, bool $read = false) use ($viewer): void {
            $this->travel(1)->seconds();
            $message = GroupMessage::factory()->create(['group_id' => $group->id, 'sender_id' => $from->id, 'text' => $text]);
            if ($read) {
                GroupMessageRead::create(['group_message_id' => $message->id, 'user_id' => $viewer->id, 'read_at' => now()]);
            }
        };
        // Amy: one unread of two. Ben: three unread.
        $direct($amy, $amyRoom, 'Old news', 'read');
        $direct($amy, $amyRoom, 'Coffee tomorrow?');
        $direct($ben, $benRoom, 'Hey');
        $direct($ben, $benRoom, 'Are you there?');
        $direct($ben, $benRoom, 'See you at eight');
        // Hiking (3 members): two unread of three. Family (5 members): all read.
        $hiking = $this->groupOf($viewer, $amy, $ben);
        $family = $this->groupOf($viewer, $amy, $ben, ...User::factory()->count(2)->create()->all());
        $inGroup($hiking, $ben, 'Old plan', read: true);
        $inGroup($hiking, $amy, 'Who brings water?');
        $inGroup($hiking, $amy, 'Trail at nine');
        $inGroup($family, $amy, 'Lunch?', read: true);
        $inGroup($family, $ben, 'Dinner on Sunday', read: true);

        $response = $this->actingAs($viewer, 'api')->getJson('/api/auth/chat/list')->assertOk();

        // A friend's id and a group's id can be the same number, so the type is part of the key.
        $rows = collect($response->json('data.chats'))
            ->keyBy(fn (array $row) => $row['type'].':'.$row['id'])
            ->map(fn (array $row) => [$row['room_id'], $row['unread_count'], $row['last_message'], $row['last_message_at'], $row['member_count']]);
        $this->assertCount(4, $rows);
        $this->assertSame([$amyRoom->id, 1, 'Coffee tomorrow?', '2026-12-30T12:00:02Z', null], $rows["single:{$amy->id}"]);
        $this->assertSame([$benRoom->id, 3, 'See you at eight', '2026-12-30T12:00:05Z', null], $rows["single:{$ben->id}"]);
        $this->assertSame([$hiking->id, 2, 'Amy: Trail at nine', '2026-12-30T12:00:08Z', 3], $rows["group:{$hiking->id}"]);
        $this->assertSame([$family->id, 0, 'Ben: Dinner on Sunday', '2026-12-30T12:00:10Z', 5], $rows["group:{$family->id}"]);
    }

    /** The viewer's own messages each carry their own receipts; another member's message carries none. */
    #[Test]
    public function group_thread_gives_each_own_message_its_own_receipts_and_none_to_another_members_message(): void
    {
        [$viewer, $amy, $ben] = User::factory()->count(3)->create()->all();
        $group = $this->groupOf($viewer, $amy, $ben);
        $send = function (User $from, string $text) use ($group, $viewer, $amy, $ben): GroupMessage {
            $this->travel(1)->seconds();
            $message = GroupMessage::factory()->create(['group_id' => $group->id, 'sender_id' => $from->id, 'text' => $text]);
            // As the send endpoint does: one row per member.
            foreach ([$viewer, $amy, $ben] as $member) {
                GroupMessageUserStatus::create(['message_id' => $message->id, 'user_id' => $member->id, 'is_blurred' => false, 'is_viewed' => false]);
            }

            return $message;
        };
        $openedBy = function (GroupMessage $message, User $member): void {
            GroupMessageRead::create(['group_message_id' => $message->id, 'user_id' => $member->id, 'read_at' => now()]);
            GroupMessageUserStatus::where('message_id', $message->id)->where('user_id', $member->id)->update(['is_viewed' => true]);
        };
        // Amy opened the first; Ben's phone fetched it without opening it.
        $seen = $send($viewer, 'Who is coming tonight?');
        $openedBy($seen, $amy);
        $this->travel(1)->seconds();
        User::whereKey($ben->id)->update(['delivered_up_to' => now()]);
        // Nobody has the second.
        $unseen = $send($viewer, 'Anyone?');
        // Everybody opened Amy's: were it the viewer's own, all three would be true.
        $theirs = $send($amy, 'Me!');
        $openedBy($theirs, $viewer);
        $openedBy($theirs, $ben);

        $response = $this->actingAs($viewer, 'api')->getJson("/api/auth/group/{$group->id}/messages")->assertOk();

        $receipts = collect($response->json('data.messages'))
            ->keyBy('id')
            ->map(fn (array $row) => [$row['seen_by_others'], $row['seen_by_all'], $row['delivered_to_all'], $row['one_time_opened']]);
        $this->assertCount(3, $receipts);
        $this->assertSame([true, false, true, null], $receipts[$seen->id]);
        $this->assertSame([false, false, false, null], $receipts[$unseen->id]);
        $this->assertSame([false, false, false, null], $receipts[$theirs->id]);
    }

    /** A group with exactly [$members] in it. */
    private function groupOf(User ...$members): Group
    {
        $group = Group::factory()->create(['created_by' => $members[0]->id]);
        foreach ($members as $member) {
            GroupMember::factory()->create(['group_id' => $group->id, 'user_id' => $member->id]);
        }

        return $group;
    }
}

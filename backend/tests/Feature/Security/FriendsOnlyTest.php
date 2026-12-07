<?php

namespace Tests\Feature\Security;

use App\Models\Chat;
use App\Models\Group;
use App\Models\GroupMember;
use App\Models\Room;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use PHPUnit\Framework\Attributes\Test;
use Tests\TestCase;

/**
 * Reacti is friends-only, and the server now enforces it.
 *
 * Opening a sealed photo films the viewer and sends the clip to the
 * sender, so a stranger, or someone the viewer blocked, must never be
 * able to put a sealed photo in front of them. Before this, the server
 * only checked that the receiver existed: the app hid the gap, a direct
 * API call did not.
 */
class FriendsOnlyTest extends TestCase
{
    use RefreshDatabase;

    protected function setUp(): void
    {
        parent::setUp();
        Storage::fake('public');
    }

    /** Send a text from $from to $to and return the response. */
    private function sendText(User $from, User $to)
    {
        return $this->actingAs($from, 'api')
            ->postJson("/api/auth/chat/send/{$to->id}", ['text' => 'hi']);
    }

    #[Test]
    public function a_friend_can_send(): void
    {
        [$a, $b] = User::factory()->count(2)->create();
        $this->makeFriends($a, $b);

        $this->sendText($a, $b)->assertOk();
        $this->assertSame(1, Chat::count());
    }

    /**
     * Older friendships (and the staging seeder) are a single row in one
     * direction. Both people must still be able to message each other.
     */
    #[Test]
    public function a_one_row_friendship_works_both_ways(): void
    {
        [$a, $b] = User::factory()->count(2)->create();
        DB::table('friends')->insert(['user_id' => $a->id, 'friend_id' => $b->id]);

        $this->sendText($a, $b)->assertOk();
        $this->sendText($b, $a)->assertOk();
    }

    #[Test]
    public function a_stranger_cannot_send(): void
    {
        [$a, $stranger] = User::factory()->count(2)->create();

        $this->sendText($stranger, $a)->assertStatus(403)
            ->assertJsonPath('message', 'You can only message friends.');
        $this->assertSame(0, Chat::count());
    }

    #[Test]
    public function a_block_stops_sending_both_ways(): void
    {
        [$a, $b] = User::factory()->count(2)->create();
        $this->makeFriends($a, $b);
        DB::table('user_blocks')->insert(['user_id' => $a->id, 'block_user_id' => $b->id]);

        $this->sendText($b, $a)->assertStatus(403);
        $this->sendText($a, $b)->assertStatus(403);
        $this->assertSame(0, Chat::count());
    }

    /**
     * The case that matters most: a sealed photo from someone who is no
     * longer a friend. Its reaction (the viewer's face) must not reach them.
     */
    #[Test]
    public function a_reaction_cannot_reach_an_ex_friend(): void
    {
        [$sender, $viewer] = User::factory()->count(2)->create();
        $room = Room::factory()->between($sender, $viewer)->create();
        $photo = Chat::factory()->blurredMedia()->create([
            'sender_id' => $sender->id,
            'receiver_id' => $viewer->id,
            'room_id' => $room->id,
        ]);

        $this->actingAs($viewer, 'api')->postJson("/api/auth/chat/send/{$sender->id}", [
            'message_type' => 'reaction',
            'reply_to_id' => $photo->id,
            'text' => 'reaction',
        ])->assertStatus(403);

        $this->assertSame(0, Chat::where('message_type', 'reaction')->count());
    }

    #[Test]
    public function the_conversation_says_whether_you_can_still_message(): void
    {
        [$a, $b] = User::factory()->count(2)->create();
        $this->makeFriends($a, $b);
        $this->sendText($a, $b)->assertOk();

        $this->actingAs($a, 'api')->getJson("/api/auth/chat/conversation/{$b->id}")
            ->assertJsonPath('data.can_message', true);

        DB::table('friends')->delete();

        $this->actingAs($a, 'api')->getJson("/api/auth/chat/conversation/{$b->id}")
            ->assertJsonPath('data.can_message', false);
    }

    #[Test]
    public function forwarding_to_a_stranger_is_skipped(): void
    {
        [$author, $friend, $stranger] = User::factory()->count(3)->create();
        $this->makeFriends($author, $friend);
        $room = Room::factory()->between($author, $friend)->create();
        $msg = Chat::factory()->create([
            'sender_id' => $author->id,
            'receiver_id' => $friend->id,
            'room_id' => $room->id,
            'text' => 'forward me',
            'message_type' => 'normal',
        ]);

        $this->actingAs($author, 'api')->postJson('/api/auth/chat/forward', [
            'message_id' => $msg->id,
            'source_type' => 'single',
            'recipients' => [['type' => 'single', 'id' => $stranger->id]],
        ])->assertOk()->assertJsonPath('data.forwarded_count', 0);

        $this->assertDatabaseMissing('chats', ['receiver_id' => $stranger->id]);
    }

    #[Test]
    public function a_new_group_only_takes_the_creators_friends(): void
    {
        [$creator, $friend, $stranger] = User::factory()->count(3)->create();
        $this->makeFriends($creator, $friend);

        $this->actingAs($creator, 'api')->postJson('/api/auth/group/create', [
            'name' => 'Weekend',
            'members' => [$friend->id, $stranger->id],
        ])->assertOk();

        $this->assertDatabaseHas('group_members', ['user_id' => $friend->id]);
        $this->assertDatabaseMissing('group_members', ['user_id' => $stranger->id]);
    }

    #[Test]
    public function an_admin_can_only_add_friends_they_have_not_blocked(): void
    {
        [$admin, $friend, $stranger, $blockedFriend] = User::factory()->count(4)->create();
        $this->makeFriends($admin, $friend, $blockedFriend);
        DB::table('user_blocks')->insert(['user_id' => $blockedFriend->id, 'block_user_id' => $admin->id]);
        $group = Group::factory()->create(['created_by' => $admin->id]);
        GroupMember::factory()->admin()->create(['group_id' => $group->id, 'user_id' => $admin->id]);

        $this->actingAs($admin, 'api')->postJson("/api/auth/group/{$group->id}/add-members", [
            'members' => [$friend->id, $stranger->id, $blockedFriend->id],
        ])->assertOk()->assertJsonPath('data.added_members', [$friend->id]);
    }

    /** The unused list of every user outside a group is gone. */
    #[Test]
    public function the_list_of_all_users_outside_a_group_is_gone(): void
    {
        $admin = User::factory()->create();
        $group = Group::factory()->create(['created_by' => $admin->id]);
        GroupMember::factory()->admin()->create(['group_id' => $group->id, 'user_id' => $admin->id]);

        $this->actingAs($admin, 'api')
            ->getJson("/api/auth/group/{$group->id}/available-users")
            ->assertNotFound();
    }
}

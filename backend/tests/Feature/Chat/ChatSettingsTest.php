<?php

namespace Tests\Feature\Chat;

use App\Models\Chat;
use App\Models\Group;
use App\Models\GroupMember;
use App\Models\GroupMessage;
use App\Models\Room;
use App\Models\User;
use App\Services\ChatService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use PHPUnit\Framework\Attributes\Test;
use Tests\TestCase;

/**
 * Mute and "mark as unread" (WhatsApp's chat list actions), the app icon
 * number that leaves muted chats out, and group "Read by / Delivered to".
 */
class ChatSettingsTest extends TestCase
{
    use RefreshDatabase;

    /** Dana and Maya, friends, with one unread message from Dana to Maya. */
    private function pair(): array
    {
        [$dana, $maya] = User::factory()->count(2)->create();
        $this->makeFriends($dana, $maya);
        $room = Room::factory()->between($dana, $maya)->create();
        Chat::factory()->create(['sender_id' => $dana->id, 'receiver_id' => $maya->id, 'room_id' => $room->id, 'status' => 'sent']);

        return [$dana, $maya];
    }

    private function row(User $viewer): array
    {
        return $this->actingAs($viewer, 'api')->getJson('/api/auth/chat/list')->json('data.chats.0');
    }

    #[Test]
    public function the_list_shows_a_muted_chat_and_the_badge_leaves_it_out(): void
    {
        [$dana, $maya] = $this->pair();
        $badge = fn () => app(ChatService::class)->unseenConversationCountForUser($maya->id);
        $this->assertSame(1, $badge());

        $this->actingAs($maya, 'api')->putJson('/api/auth/chat/settings', ['type' => 'single', 'id' => $dana->id, 'mute' => '1w'])
            ->assertOk()->assertJsonPath('data.marked_unread', false);

        $this->assertTrue($this->row($maya)['muted']);
        $this->assertSame(0, $badge());
    }

    #[Test]
    public function mark_as_unread_counts_until_the_chat_is_opened(): void
    {
        [$dana, $maya] = $this->pair();
        $this->actingAs($maya, 'api')->getJson("/api/auth/chat/conversation/{$dana->id}")->assertOk();
        $badge = fn () => app(ChatService::class)->unseenConversationCountForUser($maya->id);
        $this->assertSame(0, $badge());

        $this->actingAs($maya, 'api')->putJson('/api/auth/chat/settings', ['type' => 'single', 'id' => $dana->id, 'unread' => true]);
        $this->assertTrue($this->row($maya)['marked_unread']);
        $this->assertSame(1, $badge());

        $this->actingAs($maya, 'api')->getJson("/api/auth/chat/conversation/{$dana->id}")->assertOk();
        $this->assertFalse($this->row($maya)['marked_unread']);
        $this->assertSame(0, $badge());
    }

    #[Test]
    public function bad_choices_are_refused(): void
    {
        $maya = User::factory()->create();
        $this->actingAs($maya, 'api')->putJson('/api/auth/chat/settings', ['type' => 'single', 'id' => 1, 'mute' => '3d'])
            ->assertStatus(422);
        $this->actingAs($maya, 'api')->putJson('/api/auth/chat/settings', ['type' => 'room', 'id' => 1])
            ->assertStatus(422);
    }

    #[Test]
    public function group_message_info_lists_read_by_with_times_and_delivered_to(): void
    {
        [$author, $reader, $delivered, $offline] = User::factory()->count(4)->create();
        $group = Group::factory()->create(['created_by' => $author->id]);
        foreach ([$author, $reader, $delivered, $offline] as $m) {
            GroupMember::factory()->create(['group_id' => $group->id, 'user_id' => $m->id]);
        }
        $msg = GroupMessage::factory()->create(['group_id' => $group->id, 'sender_id' => $author->id]);

        $this->actingAs($reader, 'api')->postJson("/api/auth/group/{$group->id}/read")->assertOk();
        $this->actingAs($delivered, 'api')->getJson('/api/auth/chat/list')->assertOk();

        $info = $this->actingAs($author, 'api')->getJson("/api/auth/group/message/{$msg->id}/info")->assertOk();
        $this->assertSame([$reader->id], array_column($info->json('data.read_by'), 'id'));
        $this->assertNotNull($info->json('data.read_by.0.at'));
        $this->assertSame([$delivered->id], array_column($info->json('data.delivered_to'), 'id'));

        // Someone else's message: no info.
        $this->actingAs($reader, 'api')->getJson("/api/auth/group/message/{$msg->id}/info")->assertNotFound();
    }

    #[Test]
    public function a_group_message_is_delivered_to_all_once_every_phone_has_it(): void
    {
        [$author, $b, $c] = User::factory()->count(3)->create();
        $group = Group::factory()->create(['created_by' => $author->id]);
        foreach ([$author, $b, $c] as $m) {
            GroupMember::factory()->create(['group_id' => $group->id, 'user_id' => $m->id]);
        }
        GroupMessage::factory()->create(['group_id' => $group->id, 'sender_id' => $author->id]);
        $delivered = fn () => $this->actingAs($author, 'api')
            ->getJson("/api/auth/group/{$group->id}/messages")->json('data.messages.0.delivered_to_all');

        $this->actingAs($b, 'api')->getJson('/api/auth/chat/list');
        $this->assertFalse($delivered());

        $this->actingAs($c, 'api')->getJson('/api/auth/chat/list');
        $this->assertTrue($delivered());
    }
}

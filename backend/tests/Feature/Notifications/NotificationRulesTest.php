<?php

namespace Tests\Feature\Notifications;

use App\Models\FirebaseTokens;
use App\Models\Group;
use App\Models\GroupMember;
use App\Models\GroupMessage;
use App\Models\User;
use App\Services\PushNotificationService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;
use PHPUnit\Framework\Attributes\Test;
use Tests\Support\RecordingPush;
use Tests\TestCase;

/**
 * Notifications as WhatsApp does them: words that name the moment, the
 * Notifications page switches, Show preview, mute (a reply to you in a
 * muted group still comes through), reactions to the author only, and
 * friend request / accepted / added-to-group pushes.
 */
class NotificationRulesTest extends TestCase
{
    use RefreshDatabase;

    private RecordingPush $push;

    protected function setUp(): void
    {
        parent::setUp();
        Storage::fake('public');
        $this->push = new RecordingPush;
        $this->app->instance(PushNotificationService::class, $this->push);
    }

    /** A user with a phone registered, so group pushes reach them. */
    private function withPhone(User $u): User
    {
        FirebaseTokens::create(['user_id' => $u->id, 'device_id' => 'd'.$u->id, 'token' => 't'.$u->id]);

        return $u->fresh();
    }

    private function send(User $from, User $to, array $body = ['text' => 'hi'])
    {
        return $this->actingAs($from, 'api')->postJson("/api/auth/chat/send/{$to->id}", $body);
    }

    #[Test]
    public function a_text_names_the_sender_and_opens_the_message(): void
    {
        [$dana, $maya] = User::factory()->count(2)->create(['first_name' => 'Dana', 'last_name' => 'Levi']);
        $this->makeFriends($dana, $maya);

        $this->send($dana, $maya)->assertOk();

        $sent = $this->push->to($maya)[0];
        $this->assertSame('Dana Levi', $sent['title']);
        $this->assertSame('hi', $sent['body']);
        $this->assertNotEmpty($sent['data']['messageId']);
    }

    #[Test]
    public function show_preview_off_hides_the_words(): void
    {
        [$dana, $maya] = User::factory()->count(2)->create();
        $this->makeFriends($dana, $maya);
        $this->actingAs($maya, 'api')->putJson('/api/notification-settings', ['preview' => false])
            ->assertOk()->assertJsonPath('data.preview', false)->assertJsonPath('data.messages', true);

        $this->send($dana, $maya, ['text' => 'secret plans']);

        $this->assertSame('New message', $this->push->to($maya)[0]['body']);
    }

    #[Test]
    public function the_messages_switch_off_sends_nothing(): void
    {
        [$dana, $maya] = User::factory()->count(2)->create();
        $this->makeFriends($dana, $maya);
        $this->actingAs($maya, 'api')->putJson('/api/notification-settings', ['messages' => false]);

        $this->send($dana, $maya);

        $this->assertSame([], $this->push->to($maya));
    }

    #[Test]
    public function a_muted_chat_sends_nothing_until_unmuted(): void
    {
        [$dana, $maya] = User::factory()->count(2)->create();
        $this->makeFriends($dana, $maya);
        $this->actingAs($maya, 'api')->putJson('/api/auth/chat/settings', ['type' => 'single', 'id' => $dana->id, 'mute' => '8h'])
            ->assertOk();

        $this->send($dana, $maya);
        $this->assertSame([], $this->push->to($maya));

        $this->actingAs($maya, 'api')->putJson('/api/auth/chat/settings', ['type' => 'single', 'id' => $dana->id, 'mute' => 'off']);
        $this->send($dana, $maya);
        $this->assertCount(1, $this->push->to($maya));
    }

    #[Test]
    public function an_eight_hour_mute_ends_by_itself(): void
    {
        [$dana, $maya] = User::factory()->count(2)->create();
        $this->makeFriends($dana, $maya);
        $this->actingAs($maya, 'api')->putJson('/api/auth/chat/settings', ['type' => 'single', 'id' => $dana->id, 'mute' => '8h']);

        $this->travel(9)->hours();
        $this->send($dana, $maya);

        $this->assertCount(1, $this->push->to($maya));
    }

    #[Test]
    public function a_reaction_names_the_moment_and_never_the_camera(): void
    {
        [$dana, $maya] = User::factory()->count(2)->create(['first_name' => 'Maya']);
        $this->makeFriends($dana, $maya);
        $photo = $this->send($dana, $maya)->json('data.id');

        $this->send($maya, $dana, ['message_type' => 'reaction', 'reply_to_id' => $photo, 'text' => 'r']);

        $body = $this->push->to($dana)[0]['body'];
        $this->assertSame("Maya's reaction is back", $body);
        $this->assertStringNotContainsStringIgnoringCase('camera', $body);
        $this->assertStringNotContainsStringIgnoringCase('record', $body);
    }

    #[Test]
    public function the_reactions_switch_off_silences_reactions_only(): void
    {
        [$dana, $maya] = User::factory()->count(2)->create();
        $this->makeFriends($dana, $maya);
        $this->actingAs($dana, 'api')->putJson('/api/notification-settings', ['reactions' => false]);
        $photo = $this->send($dana, $maya)->json('data.id');

        $this->send($maya, $dana, ['message_type' => 'reaction', 'reply_to_id' => $photo, 'text' => 'r']);
        $this->send($maya, $dana, ['text' => 'and a text']);

        $this->assertSame(['and a text'], array_column($this->push->to($dana), 'body'));
    }

    /** @return array{Group, User, User, User} group, author, reactor, other */
    private function groupOfThree(): array
    {
        [$author, $reactor, $other] = array_map(fn ($u) => $this->withPhone($u), User::factory()->count(3)->create()->all());
        $group = Group::factory()->create(['created_by' => $author->id, 'name' => 'Weekend']);
        foreach ([$author, $reactor, $other] as $m) {
            GroupMember::factory()->create(['group_id' => $group->id, 'user_id' => $m->id]);
        }

        return [$group, $author, $reactor, $other];
    }

    #[Test]
    public function a_group_reaction_reaches_only_the_photos_author(): void
    {
        [$group, $author, $reactor, $other] = $this->groupOfThree();
        $photo = GroupMessage::factory()->create(['group_id' => $group->id, 'sender_id' => $author->id]);

        $this->actingAs($reactor, 'api')->postJson("/api/auth/group/{$group->id}/send", [
            'message_type' => 'reaction', 'reply_to_message_id' => $photo->id, 'text' => 'r',
        ])->assertOk();

        $this->assertCount(1, $this->push->to($author));
        $this->assertSame([], $this->push->to($other));
    }

    #[Test]
    public function in_a_muted_group_only_a_reply_to_you_comes_through(): void
    {
        [$group, $author, $sender, $other] = $this->groupOfThree();
        $mine = GroupMessage::factory()->create(['group_id' => $group->id, 'sender_id' => $author->id]);
        $this->actingAs($author, 'api')->putJson('/api/auth/chat/settings', ['type' => 'group', 'id' => $group->id, 'mute' => 'always']);

        $this->actingAs($sender, 'api')->postJson("/api/auth/group/{$group->id}/send", ['text' => 'plain'])->assertOk();
        $this->actingAs($sender, 'api')->postJson("/api/auth/group/{$group->id}/send", [
            'text' => 'replying to you', 'reply_to_message_id' => $mine->id,
        ])->assertOk();

        $this->assertSame(['replying to you'], array_column($this->push->to($author), 'body'));
        $this->assertCount(2, $this->push->to($other));
    }

    #[Test]
    public function a_friend_request_notifies_when_you_share_a_friend_and_is_quiet_otherwise(): void
    {
        [$dana, $maya, $common, $stranger] = User::factory()->count(4)->create(['first_name' => 'Dana']);
        $this->makeFriends($common, $dana, $maya);

        $this->actingAs($dana, 'api')->postJson('/api/friends/send-request', ['receiver_id' => $maya->id])->assertSuccessful();
        $this->actingAs($stranger, 'api')->postJson('/api/friends/send-request', ['receiver_id' => $maya->id])->assertSuccessful();

        $this->assertSame(['Dana wants to be friends'], array_column($this->push->to($maya), 'body'));
    }

    #[Test]
    public function accepting_tells_the_requester(): void
    {
        [$dana, $maya] = User::factory()->count(2)->create(['first_name' => 'Maya']);
        DB::table('friend_requests')->insert(['sender_id' => $dana->id, 'receiver_id' => $maya->id, 'status' => 'pending']);

        $this->actingAs($maya, 'api')->postJson('/api/friends/accept-request', ['sender_id' => $dana->id])->assertSuccessful();

        $this->assertSame(
            ['You and Maya are friends now. Send your first Reacti.'],
            array_column($this->push->to($dana), 'body'),
        );
    }

    #[Test]
    public function new_group_members_hear_who_added_them(): void
    {
        [$dana, $maya] = User::factory()->count(2)->create(['first_name' => 'Dana']);
        $this->makeFriends($dana, $maya);

        $this->actingAs($dana, 'api')->postJson('/api/auth/group/create', ['name' => 'Weekend', 'members' => [$maya->id]])
            ->assertOk();

        $this->assertSame(['Dana added you to Weekend'], array_column($this->push->to($maya), 'body'));
        $this->assertSame([], $this->push->to($dana));
    }
}

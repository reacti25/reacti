<?php

namespace Tests\Feature\Chat;

use App\Events\TypingEvent;
use App\Models\Group;
use App\Models\GroupMember;
use App\Models\User;
use App\Services\PresenceService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Event;
use PHPUnit\Framework\Attributes\Test;
use Tests\TestCase;

/**
 * "online", "last seen" and "typing…", with WhatsApp's privacy rules,
 * friends only.
 */
class PresenceTest extends TestCase
{
    use RefreshDatabase;

    #[Test]
    public function a_friend_sees_online_then_last_seen(): void
    {
        [$dana, $friend] = User::factory()->count(2)->create();
        $this->makeFriends($dana, $friend);

        $this->actingAs($dana, 'api')->postJson('/api/presence', ['online' => true])->assertOk();
        $this->actingAs($friend, 'api')->getJson("/api/presence/{$dana->id}")
            ->assertJsonPath('data.online', true);

        $this->actingAs($dana, 'api')->postJson('/api/presence', ['online' => false])->assertOk();
        $res = $this->actingAs($friend, 'api')->getJson("/api/presence/{$dana->id}");
        $res->assertJsonPath('data.online', false);
        $this->assertNotNull($res->json('data.last_seen_at'));
    }

    #[Test]
    public function a_killed_app_drops_off_by_itself(): void
    {
        [$dana, $friend] = User::factory()->count(2)->create();
        $this->makeFriends($dana, $friend);

        $this->actingAs($dana, 'api')->postJson('/api/presence', ['online' => true]);

        $this->travel(PresenceService::ONLINE_SECONDS + 1)->seconds();
        $this->actingAs($friend, 'api')->getJson("/api/presence/{$dana->id}")
            ->assertJsonPath('data.online', false);
    }

    #[Test]
    public function a_stranger_sees_nothing(): void
    {
        [$dana, $stranger] = User::factory()->count(2)->create();
        $this->actingAs($dana, 'api')->postJson('/api/presence', ['online' => true]);

        $this->actingAs($stranger, 'api')->getJson("/api/presence/{$dana->id}")
            ->assertJsonPath('data.online', false)
            ->assertJsonPath('data.last_seen_at', null);
    }

    #[Test]
    public function last_seen_nobody_is_reciprocal_like_whatsapp(): void
    {
        [$dana, $friend] = User::factory()->count(2)->create();
        $this->makeFriends($dana, $friend);
        $dana->update(['last_activity_at' => now()]);
        $friend->update(['last_activity_at' => now()]);

        $this->actingAs($friend, 'api')->putJson('/api/presence-privacy', ['last_seen' => 'nobody', 'online' => 'friends'])
            ->assertOk();

        // Hidden from Dana, and the friend no longer sees Dana's either.
        $this->actingAs($dana, 'api')->getJson("/api/presence/{$friend->id}")->assertJsonPath('data.last_seen_at', null);
        $this->actingAs($friend, 'api')->getJson("/api/presence/{$dana->id}")->assertJsonPath('data.last_seen_at', null);
    }

    #[Test]
    public function online_same_as_last_seen_nobody_hides_online(): void
    {
        [$dana, $friend] = User::factory()->count(2)->create();
        $this->makeFriends($dana, $friend);
        $dana->update(['last_seen_privacy' => 'nobody', 'online_privacy' => 'same']);

        $this->actingAs($dana, 'api')->postJson('/api/presence', ['online' => true]);

        $this->actingAs($friend, 'api')->getJson("/api/presence/{$dana->id}")->assertJsonPath('data.online', false);
    }

    #[Test]
    public function privacy_values_are_checked(): void
    {
        $dana = User::factory()->create();
        $this->actingAs($dana, 'api')->putJson('/api/presence-privacy', ['last_seen' => 'everyone', 'online' => 'friends'])
            ->assertStatus(422);
    }

    #[Test]
    public function typing_reaches_a_friend_but_not_a_stranger(): void
    {
        Event::fake([TypingEvent::class]);
        [$dana, $friend, $stranger] = User::factory()->count(3)->create();
        $this->makeFriends($dana, $friend);

        $this->actingAs($dana, 'api')->postJson("/api/auth/chat/typing/{$friend->id}")->assertOk();
        $this->actingAs($dana, 'api')->postJson("/api/auth/chat/typing/{$stranger->id}")->assertOk();

        Event::assertDispatchedTimes(TypingEvent::class, 1);
        Event::assertDispatched(TypingEvent::class, fn ($e) => $e->receiverId === $friend->id
            && $e->senderId === $dana->id && $e->groupId === null);
    }

    #[Test]
    public function group_typing_reaches_the_other_members_only(): void
    {
        Event::fake([TypingEvent::class]);
        [$dana, $b, $c, $outsider] = User::factory()->count(4)->create();
        $group = Group::factory()->create(['created_by' => $dana->id]);
        foreach ([$dana, $b, $c] as $m) {
            GroupMember::factory()->create(['group_id' => $group->id, 'user_id' => $m->id]);
        }

        $this->actingAs($dana, 'api')->postJson("/api/auth/group/{$group->id}/typing")->assertOk();
        $this->actingAs($outsider, 'api')->postJson("/api/auth/group/{$group->id}/typing")->assertStatus(403);

        Event::assertDispatchedTimes(TypingEvent::class, 2);
        Event::assertNotDispatched(TypingEvent::class, fn ($e) => $e->receiverId === $dana->id);
    }
}

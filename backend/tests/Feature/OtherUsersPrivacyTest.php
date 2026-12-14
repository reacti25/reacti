<?php

namespace Tests\Feature;

use App\Models\Chat;
use App\Models\Group;
use App\Models\GroupMember;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Testing\TestResponse;
use PHPUnit\Framework\Attributes\Test;
use Tests\TestCase;

/**
 * Other people's email and last-active time never reach a user: contact
 * matching, group details, the group list and a conversation all leave them
 * empty. Last seen is shown only through /presence, which applies the
 * person's privacy setting.
 */
class OtherUsersPrivacyTest extends TestCase
{
    use RefreshDatabase;

    /** A user with an email and a recent last-active time worth hiding. */
    private function otherUser(array $attributes = []): User
    {
        return User::factory()->create($attributes + [
            'email' => 'hidden.person@example.com',
            'last_activity_at' => now()->subMinutes(3),
        ]);
    }

    /** Fails if the response shows the email or any non-empty last_activity_at. */
    private function assertNothingPrivate(TestResponse $response): void
    {
        $response->assertOk();
        $this->assertStringNotContainsString('hidden.person@example.com', $response->getContent());

        $json = $response->json();
        array_walk_recursive($json, function ($value, $key) {
            if ($key === 'last_activity_at') {
                $this->assertNull($value, 'last_activity_at must stay empty');
            }
        });
    }

    /** Makes a group owned by $owner with $member in it. */
    private function groupWith(User $owner, User $member): Group
    {
        $group = Group::factory()->create(['created_by' => $owner->id]);
        GroupMember::factory()->admin()->create(['group_id' => $group->id, 'user_id' => $owner->id]);
        GroupMember::factory()->create(['group_id' => $group->id, 'user_id' => $member->id]);

        return $group;
    }

    #[Test]
    public function contact_matching_keeps_the_phone_but_not_the_email(): void
    {
        $me = User::factory()->create();
        $this->otherUser(['phone' => '+12025550111']);

        $response = $this->actingAs($me, 'api')->postJson('/api/find-contacts', [
            'contacts' => ['+12025550111'],
        ]);

        $this->assertNothingPrivate($response);
        $response->assertJsonPath('data.data.0.phone', '+12025550111');
    }

    #[Test]
    public function contact_search_does_not_match_on_email(): void
    {
        $me = User::factory()->create();
        $this->otherUser(['phone' => '+12025550111']);

        $response = $this->actingAs($me, 'api')->postJson('/api/find-contacts?search=hidden.person', [
            'contacts' => ['+12025550111'],
        ]);

        $response->assertOk();
        $this->assertSame([], $response->json('data.data'));
    }

    #[Test]
    public function group_details_hide_the_creator_and_members_private_fields(): void
    {
        $me = User::factory()->create();
        $group = $this->groupWith($this->otherUser(), $me);

        $this->assertNothingPrivate($this->actingAs($me, 'api')->getJson("/api/auth/group/{$group->id}"));
    }

    #[Test]
    public function the_group_list_hides_members_last_active_time(): void
    {
        $me = User::factory()->create();
        $this->groupWith($this->otherUser(), $me);

        $this->assertNothingPrivate($this->actingAs($me, 'api')->getJson('/api/auth/group/list'));
    }

    #[Test]
    public function a_conversation_hides_the_other_persons_last_active_time(): void
    {
        $me = User::factory()->create();
        $other = $this->otherUser();
        Chat::factory()->create(['sender_id' => $other->id, 'receiver_id' => $me->id]);

        $this->assertNothingPrivate($this->actingAs($me, 'api')->getJson("/api/auth/chat/conversation/{$other->id}"));
    }
}

<?php

namespace Tests\Feature\User;

use App\Models\Friend;
use App\Models\Group;
use App\Models\GroupMember;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use PHPUnit\Framework\Attributes\Test;
use Tests\TestCase;

/**
 * The friend profile's part about the two of you: friends since, the
 * groups you share (only those), and whether you muted the chat.
 */
class FriendProfileBetweenTest extends TestCase
{
    use RefreshDatabase;

    #[Test]
    public function it_shows_since_when_the_shared_groups_and_the_mute(): void
    {
        [$me, $maya, $other] = User::factory()->count(3)->create();
        $this->makeFriends($me, $maya);
        Friend::query()->update(['became_friends_at' => '2026-03-04 10:00:00']);
        $shared = Group::factory()->create(['created_by' => $me->id, 'name' => 'Weekend']);
        $mine = Group::factory()->create(['created_by' => $me->id, 'name' => 'Work']);
        foreach ([[$shared, $me], [$shared, $maya], [$mine, $me], [$mine, $other]] as [$g, $u]) {
            GroupMember::factory()->create(['group_id' => $g->id, 'user_id' => $u->id]);
        }
        $this->actingAs($me, 'api')->putJson('/api/auth/chat/settings', ['type' => 'single', 'id' => $maya->id, 'mute' => 'always'])->assertOk();

        $between = $this->actingAs($me, 'api')->getJson("/api/user-profile/{$maya->id}")->assertOk()->json('data.between');

        $this->assertSame([['id' => $shared->id, 'name' => 'Weekend']], $between['common_groups']);
        $this->assertTrue($between['muted']);
        $this->assertStringStartsWith('2026-03-04', $between['friends_since']);
    }

    #[Test]
    public function a_stranger_has_no_friends_since(): void
    {
        [$me, $stranger] = User::factory()->count(2)->create();

        $between = $this->actingAs($me, 'api')->getJson("/api/user-profile/{$stranger->id}")->assertOk()->json('data.between');

        $this->assertNull($between['friends_since']);
        $this->assertSame([], $between['common_groups']);
        $this->assertFalse($between['muted']);
    }
}

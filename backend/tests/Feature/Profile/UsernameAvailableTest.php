<?php

namespace Tests\Feature\Profile;

use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use PHPUnit\Framework\Attributes\Test;
use Tests\TestCase;

/**
 * GET /api/username-available: the "is it free?" answer the app shows while
 * someone types an @name. It must agree with what saving would say about the
 * name itself, and never report the 14-day change limit.
 */
class UsernameAvailableTest extends TestCase
{
    use RefreshDatabase;

    private function check(User $user, string $name)
    {
        return $this->actingAs($user, 'api')->getJson('/api/username-available?username='.urlencode($name));
    }

    /** Without a login nobody can list which names exist. */
    #[Test]
    public function returns_401_without_a_token(): void
    {
        $this->getJson('/api/username-available?username=dana')->assertUnauthorized();
    }

    /** A request with no name is a client bug, answered in the envelope. */
    #[Test]
    public function returns_422_when_no_name_is_sent(): void
    {
        $response = $this->actingAs(User::factory()->create(), 'api')->getJson('/api/username-available');

        $response->assertStatus(422)->assertJsonPath('success', false);
    }

    /** A free, well formed name: available, no reason. Capitals and "@" are forgiven. */
    #[Test]
    public function a_free_name_is_available(): void
    {
        $response = $this->check(User::factory()->create(), '@Dana.Levi');

        $response->assertOk()->assertJsonPath('success', true);
        $this->assertSame(['available' => true, 'reason' => null], $response->json('data'));
    }

    /** Someone else's name is not available, whatever the capitals. */
    #[Test]
    public function a_name_someone_else_has_is_taken(): void
    {
        User::factory()->create(['username' => '@achia']);

        $response = $this->check(User::factory()->create(), 'Achia');

        $response->assertOk();
        $this->assertSame(['available' => false, 'reason' => 'That @name is taken.'], $response->json('data'));
    }

    /** A name someone gave up less than 14 days ago is still held for them. */
    #[Test]
    public function a_name_on_hold_for_someone_else_is_taken(): void
    {
        $owner = User::factory()->create(['username' => '@new_name']);
        DB::table('username_changes')->insert([
            'user_id' => $owner->id, 'old_username' => '@old_name', 'created_at' => now(), 'updated_at' => now(),
        ]);

        $this->check(User::factory()->create(), 'old_name')->assertJsonPath('data.available', false);
        $this->check($owner, 'old_name')->assertJsonPath('data.available', true);
    }

    /** A name that breaks the writing rules comes back with the rule, not "taken". */
    #[Test]
    public function a_badly_formed_name_gives_its_reason(): void
    {
        $user = User::factory()->create();

        $this->assertSame('Your @name needs 3 to 20 characters.', $this->check($user, 'ab')->json('data.reason'));
        $this->assertSame(
            'Use small English letters, numbers, dots and underscores, starting with a letter.',
            $this->check($user, '1dana')->json('data.reason'),
        );
        $this->assertSame('That @name is reserved.', $this->check($user, 'support')->json('data.reason'));
        $this->check($user, 'ab')->assertJsonPath('data.available', false);
    }

    /** The name the caller already has counts as free: keeping it must not look like an error. */
    #[Test]
    public function the_callers_own_name_is_available(): void
    {
        $user = User::factory()->create(['username' => '@dana']);

        $this->check($user, 'dana')->assertJsonPath('data.available', true);
    }

    /** Someone who used their change still sees "free": the limit is reported on save. */
    #[Test]
    public function the_change_limit_is_not_reported_here(): void
    {
        $user = User::factory()->create(['username' => '@dana']);
        $this->actingAs($user, 'api')->postJson('/api/update-username', ['username' => 'dana2'])->assertOk();

        $this->check($user, 'dana3')->assertJsonPath('data.available', true);
    }
}

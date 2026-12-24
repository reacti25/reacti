<?php

namespace Tests\Feature\Auth;

use App\Models\User;
use App\Services\UsernameService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\DB;
use PHPUnit\Framework\Attributes\Test;
use Tests\TestCase;

/**
 * Choosing an @name at sign-up: the server suggests one that already obeys
 * the rules, tells the app it may show the "Your @name" screen, and lets the
 * new person replace the suggestion once without using their one change in
 * 14 days.
 */
class SignupUsernamePickTest extends TestCase
{
    use RefreshDatabase;

    /** Finishes a sign-up the way the app does and returns the new user. */
    private function signUp(string $email = 'dana@example.com', string $username = '@dana_levi'): User
    {
        Cache::put("register_otp_{$email}", 1234, 300);
        Cache::put("register_data_{$email}", [
            'first_name' => 'Dana',
            'last_name' => 'Levi',
            'email' => $email,
            'phone' => null,
            'username' => $username,
            'password' => bcrypt('correct-horse'),
            'date_of_birth' => '1990-01-01',
            'otp' => 1234, 'otp_expires_at' => now()->addMinutes(5), 'attempts' => 0,
        ], 300);
        $this->postJson('/api/email-verify', ['email' => $email, 'otp' => 1234])->assertOk();

        return User::where('email', $email)->firstOrFail();
    }

    private function rename(User $user, string $name)
    {
        return $this->actingAs($user, 'api')->postJson('/api/update-username', ['username' => $name]);
    }

    private function suggest(string $first, ?string $last = null): string
    {
        return app(UsernameService::class)->suggest($first, $last);
    }

    /** The marker the app waits for: an older server has none, so the app skips the screen. */
    #[Test]
    public function the_verify_answer_tells_the_app_it_may_ask_for_an_at_name(): void
    {
        Cache::put('register_otp_dana@example.com', 1234, 300);
        Cache::put('register_data_dana@example.com', [
            'first_name' => 'Dana', 'last_name' => 'Levi', 'email' => 'dana@example.com', 'phone' => null,
            'username' => '@dana_levi', 'password' => bcrypt('correct-horse'), 'date_of_birth' => '1990-01-01',
            'otp' => 1234, 'otp_expires_at' => now()->addMinutes(5), 'attempts' => 0,
        ], 300);

        $response = $this->postJson('/api/email-verify', ['email' => 'dana@example.com', 'otp' => 1234]);

        $response->assertOk()
            ->assertJsonPath('data.can_pick_username', true)
            ->assertJsonPath('data.username', '@dana_levi');
    }

    /** The pick at sign-up is free: no change is recorded and the suggestion is not held. */
    #[Test]
    public function the_first_pick_uses_no_change_and_frees_the_suggestion(): void
    {
        $user = $this->signUp();

        $this->rename($user, 'dana')->assertOk()->assertJsonPath('data', '@dana');

        $this->assertDatabaseHas('users', ['id' => $user->id, 'username' => '@dana']);
        $this->assertDatabaseCount('username_changes', 0);
        $this->actingAs(User::factory()->create(), 'api')
            ->getJson('/api/username-available?username=dana_levi')
            ->assertJsonPath('data.available', true);
    }

    /** After the free pick the usual limit is back: one more change, then 14 days of waiting. */
    #[Test]
    public function after_the_first_pick_the_change_limit_applies(): void
    {
        $user = $this->signUp();
        $this->rename($user, 'dana')->assertOk();

        $this->rename($user->fresh(), 'dana2')->assertOk();
        $this->assertDatabaseCount('username_changes', 1);
        $this->rename($user->fresh(), 'dana3')
            ->assertStatus(422)
            ->assertJsonPath('message', 'You can change your @name once in 14 days.');
    }

    /** Keeping the suggestion is also a pick: the next change is a normal, counted one. */
    #[Test]
    public function keeping_the_suggestion_closes_the_free_pick(): void
    {
        $user = $this->signUp();

        $this->rename($user, 'dana_levi')->assertOk()->assertJsonPath('data', '@dana_levi');
        $this->assertDatabaseCount('username_changes', 0);

        $this->rename($user->fresh(), 'dana')->assertOk();
        $this->assertDatabaseHas('username_changes', ['user_id' => $user->id, 'old_username' => '@dana_levi']);
    }

    /** The free pick does not last: an hour later a change is a normal, counted one. */
    #[Test]
    public function the_free_pick_ends_after_an_hour(): void
    {
        $user = $this->signUp();

        $this->travel(61)->minutes();

        $this->rename($user, 'dana')->assertOk();
        $this->assertDatabaseCount('username_changes', 1);
    }

    /** The free pick still obeys the name rules: it cannot take someone's name. */
    #[Test]
    public function the_first_pick_cannot_take_a_name_in_use(): void
    {
        User::factory()->create(['username' => '@dana']);
        $user = $this->signUp();

        $this->rename($user, 'dana')->assertStatus(422)->assertJsonPath('message', 'That @name is taken.');
        $this->assertDatabaseHas('users', ['id' => $user->id, 'username' => '@dana_levi']);
    }

    /** An ordinary name becomes first_last, with the "@" the database stores. */
    #[Test]
    public function a_suggestion_is_built_from_the_name(): void
    {
        $this->assertSame('@dana_levi', $this->suggest('Dana', 'Levi'));
        $this->assertSame('@dana', $this->suggest('Dana'));
        $this->assertSame('@direction_fan', $this->suggest('1Direction', 'Fan'));
        $this->assertSame('@maximiliano_wolfesch', $this->suggest('Maximiliano', 'Wolfeschlegelstein'));
    }

    /** Names that leave nothing usable get "@user" and four digits, never a broken name. */
    #[Test]
    public function a_name_that_cannot_make_a_good_at_name_falls_back_to_user_and_digits(): void
    {
        foreach ([['Jo', null], ['Support', null], ['Reacti', 'Team'], ['Porn', 'Star'], ['😀', null], ['123', '456']] as [$first, $last]) {
            $this->assertMatchesRegularExpression('/^@user\d{4}$/', $this->suggest($first, $last), "{$first} {$last}");
        }
    }

    /** Hebrew and Arabic names still end as a name the rules accept. */
    #[Test]
    public function names_in_other_alphabets_give_a_name_inside_the_rules(): void
    {
        $user = User::factory()->create();

        foreach ([['דנה', 'לוי'], ['محمد', 'علي'], ['Zoë', 'Müller']] as [$first, $last]) {
            $name = ltrim($this->suggest($first, $last), '@');

            $this->assertNull(app(UsernameService::class)->nameProblem($user, $name), "{$first} {$last} gave {$name}");
        }
    }

    /** A name in use, or still held for its last owner, gets four digits added. */
    #[Test]
    public function a_taken_or_held_name_gets_digits_added(): void
    {
        $owner = User::factory()->create(['username' => '@dana_levi']);
        DB::table('username_changes')->insert([
            'user_id' => $owner->id, 'old_username' => '@noa_cohen', 'created_at' => now(), 'updated_at' => now(),
        ]);

        $this->assertMatchesRegularExpression('/^@dana_levi\d{4}$/', $this->suggest('Dana', 'Levi'));
        $this->assertMatchesRegularExpression('/^@noa_cohen\d{4}$/', $this->suggest('Noa', 'Cohen'));
    }

    /** Digits added to a long name still fit in 20 characters. */
    #[Test]
    public function digits_added_to_a_long_name_keep_it_inside_the_length_limit(): void
    {
        User::factory()->create(['username' => '@maximiliano_wolfesch']);

        $this->assertMatchesRegularExpression('/^@maximiliano_wolf\d{4}$/', $this->suggest('Maximiliano', 'Wolfeschlegelstein'));
    }
}

<?php

namespace Tests\Feature\Auth;

use App\Mail\EmailVerifyMail;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Mail;
use PHPUnit\Framework\Attributes\Test;
use Tests\TestCase;

/**
 * One phone may create only a few accounts in 30 days
 * (config reacti.signup_limit_per_device, 3 by default; 0 switches it off).
 * The check runs when the form is sent, so nobody waits for a code they
 * cannot use, and again when the account is created.
 */
class SignupDeviceLimitTest extends TestCase
{
    use RefreshDatabase;

    private const LIMIT_MESSAGE = 'Too many accounts were created on this phone. Please log in to one of them, or try again later.';

    private function register(?string $deviceId)
    {
        return $this->postJson('/api/register', array_filter([
            'first_name' => 'Dana',
            'last_name' => 'Levi',
            'email' => 'dana@example.com',
            'date_of_birth' => '1990-01-01',
            'password' => 'correct-horse',
            'password_confirmation' => 'correct-horse',
            'device_id' => $deviceId,
        ]));
    }

    /** Sends the right code for a pending sign-up that came from $deviceId. */
    private function verify(?string $deviceId)
    {
        Cache::put('register_otp_dana@example.com', 1234, 300);
        Cache::put('register_data_dana@example.com', [
            'first_name' => 'Dana', 'last_name' => 'Levi', 'email' => 'dana@example.com', 'phone' => null,
            'username' => '@dana_levi', 'password' => bcrypt('correct-horse'), 'date_of_birth' => '1990-01-01',
            'signup_device_id' => $deviceId, 'otp' => 1234, 'otp_expires_at' => now()->addMinutes(5), 'attempts' => 0,
        ], 300);

        return $this->postJson('/api/email-verify', ['email' => 'dana@example.com', 'otp' => 1234]);
    }

    /** The third account on a phone is still fine. */
    #[Test]
    public function a_phone_under_the_limit_may_sign_up(): void
    {
        User::factory()->count(2)->create(['signup_device_id' => 'phone-1']);

        $this->register('phone-1')->assertOk();
    }

    /** The fourth is refused before any code is mailed. */
    #[Test]
    public function returns_429_when_the_phone_reached_its_limit(): void
    {
        Mail::fake();
        User::factory()->count(3)->create(['signup_device_id' => 'phone-1']);

        $response = $this->register('phone-1');

        $response->assertStatus(429)
            ->assertJsonPath('success', false)
            ->assertJsonPath('message', self::LIMIT_MESSAGE);
        Mail::assertNothingSent();
        $this->assertFalse(Cache::has('register_data_dana@example.com'));
    }

    /** Another phone is not affected by a full one. */
    #[Test]
    public function the_limit_counts_each_phone_by_itself(): void
    {
        User::factory()->count(3)->create(['signup_device_id' => 'phone-1']);

        $this->register('phone-2')->assertOk();
    }

    /** Accounts older than 30 days no longer count: a family phone is not locked for good. */
    #[Test]
    public function accounts_older_than_30_days_are_not_counted(): void
    {
        User::factory()->count(3)->create(['signup_device_id' => 'phone-1', 'created_at' => now()->subDays(31)]);

        $this->register('phone-1')->assertOk();
    }

    /** 0 switches the limit off (the testing lab signs up many times from one phone). */
    #[Test]
    public function a_limit_of_zero_switches_the_check_off(): void
    {
        config(['reacti.signup_limit_per_device' => 0]);
        User::factory()->count(5)->create(['signup_device_id' => 'phone-1']);

        $this->register('phone-1')->assertOk();
    }

    /** The app in the stores today sends no id, and must keep working. */
    #[Test]
    public function a_sign_up_without_a_phone_id_is_not_limited(): void
    {
        Mail::fake();
        User::factory()->count(5)->create(['signup_device_id' => null]);

        $this->register(null)->assertOk();
        Mail::assertSent(EmailVerifyMail::class);
    }

    /** The new account remembers its phone, and no answer gives the id back. */
    #[Test]
    public function the_phone_id_is_saved_with_the_account_and_never_returned(): void
    {
        $response = $this->verify('phone-1');

        $response->assertOk();
        $this->assertDatabaseHas('users', ['email' => 'dana@example.com', 'signup_device_id' => 'phone-1']);
        $this->assertStringNotContainsString('signup_device_id', $response->getContent());
        $this->assertStringNotContainsString('phone-1', $response->getContent());
        $profile = $this->actingAs(User::where('email', 'dana@example.com')->firstOrFail(), 'api')->getJson('/api/profile');
        $this->assertStringNotContainsString('phone-1', $profile->assertOk()->getContent());
    }

    /** Several forms sent before any code is entered cannot pass the limit together. */
    #[Test]
    public function returns_429_at_the_code_step_when_the_phone_filled_up_meanwhile(): void
    {
        User::factory()->count(3)->create(['signup_device_id' => 'phone-1']);

        $response = $this->verify('phone-1');

        $response->assertStatus(429)->assertJsonPath('message', self::LIMIT_MESSAGE);
        $this->assertDatabaseMissing('users', ['email' => 'dana@example.com']);
    }
}

<?php

namespace Tests\Feature\Auth;

use App\Models\User;
use App\Services\OtpAttemptGuard;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\RateLimiter;
use PHPUnit\Framework\Attributes\Test;
use Tests\TestCase;

/**
 * Pins the cap on wrong 4-digit codes (sign-up and password reset).
 *
 * After {@see OtpAttemptGuard::MAX_WRONG} wrong codes for one email, that
 * email is locked for a while, even for the right code.
 */
class OtpAttemptLimitTest extends TestCase
{
    use RefreshDatabase;

    /** Put a pending sign-up for $email in the cache with code 1234. */
    private function pendingSignup(string $email): void
    {
        Cache::put("register_otp_{$email}", 1234, 300);
        Cache::put("register_data_{$email}", [
            'first_name' => 'Alice',
            'last_name' => 'Anders',
            'email' => $email,
            'phone' => '+12025550100',
            'username' => 'alice',
            'password' => bcrypt('correct-horse'),
            'otp' => 1234,
            'otp_expires_at' => now()->addMinutes(5),
            'attempts' => 0,
        ], 300);
    }

    /** Create a user with an active reset code 1234. */
    private function userWithResetCode(string $email): User
    {
        return User::factory()->create([
            'email' => $email,
            'status' => 'active',
            'otp' => '1234',
            'otp_expires_at' => now()->addMinutes(5),
        ]);
    }

    #[Test]
    public function sign_up_code_is_locked_after_too_many_wrong_codes(): void
    {
        $email = 'alice@example.com';
        $this->pendingSignup($email);

        for ($i = 0; $i < OtpAttemptGuard::MAX_WRONG; $i++) {
            $this->postJson('/api/email-verify', ['email' => $email, 'otp' => 9999])->assertStatus(403);
        }

        $resp = $this->postJson('/api/email-verify', ['email' => $email, 'otp' => 1234]);

        $resp->assertStatus(429);
        $resp->assertJsonPath('success', false);
        $this->assertStringContainsString('Too many wrong codes', $resp->json('message'));
        $this->assertDatabaseMissing('users', ['email' => $email]);
    }

    #[Test]
    public function reset_code_is_locked_after_too_many_wrong_codes(): void
    {
        $email = 'bob@example.com';
        $user = $this->userWithResetCode($email);

        for ($i = 0; $i < OtpAttemptGuard::MAX_WRONG; $i++) {
            $this->postJson('/api/verify-otp', ['email' => $email, 'otp' => '9999'])->assertStatus(400);
        }

        $this->postJson('/api/verify-otp', ['email' => $email, 'otp' => '1234'])->assertStatus(429);
        $this->assertNull($user->fresh()->reset_password_token);
    }

    /** A few typos followed by the right code still work, and the count starts over. */
    #[Test]
    public function the_right_code_after_a_few_typos_works_and_clears_the_count(): void
    {
        $email = 'carol@example.com';
        $this->userWithResetCode($email);

        for ($i = 0; $i < OtpAttemptGuard::MAX_WRONG - 1; $i++) {
            $this->postJson('/api/verify-otp', ['email' => $email, 'otp' => '9999'])->assertStatus(400);
        }

        $this->postJson('/api/verify-otp', ['email' => $email, 'otp' => '1234'])->assertOk();
        $this->assertFalse(RateLimiter::tooManyAttempts('otp-wrong:reset:'.$email, 1));
    }

    /** The lock is per email: another account is not affected. */
    #[Test]
    public function locking_one_email_does_not_lock_another(): void
    {
        $this->userWithResetCode('dave@example.com');
        $this->userWithResetCode('erin@example.com');

        for ($i = 0; $i < OtpAttemptGuard::MAX_WRONG; $i++) {
            $this->postJson('/api/verify-otp', ['email' => 'dave@example.com', 'otp' => '9999']);
        }

        $this->postJson('/api/verify-otp', ['email' => 'erin@example.com', 'otp' => '1234'])->assertOk();
    }
}

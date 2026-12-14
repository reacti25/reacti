<?php

namespace Tests\Feature\Auth;

use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Hash;
use PHPUnit\Framework\Attributes\Test;
use Tests\TestCase;
use Tymon\JWTAuth\Facades\JWTAuth;

/**
 * A new password signs out the account's other devices: login tokens issued
 * before the change stop working, the device that changed it stays in, and
 * a fresh login works. Uses real bearer tokens, as the check reads them.
 */
class PasswordChangeSignsOutOtherDevicesTest extends TestCase
{
    use RefreshDatabase;

    /** Calls GET /profile with $token and returns the HTTP status. */
    private function profileStatus(string $token): int
    {
        // Each call is a new request: in tests the guard and the JWT service
        // live on between requests and would reuse the last token and user.
        $this->app['auth']->forgetGuards();
        $this->app['tymon.jwt']->unsetToken();

        return $this->withHeader('Authorization', 'Bearer '.$token)
            ->getJson('/api/profile')->status();
    }

    #[Test]
    public function changing_the_password_signs_out_other_devices_but_not_this_one(): void
    {
        $user = User::factory()->create(['password' => Hash::make('old-password')]);
        $otherPhone = JWTAuth::fromUser($user);
        $thisPhone = JWTAuth::fromUser($user);
        $this->travel(5)->seconds();

        $this->withHeader('Authorization', 'Bearer '.$thisPhone)
            ->postJson('/api/update-password', [
                'current_password' => 'old-password',
                'password' => 'new-password',
                'password_confirmation' => 'new-password',
            ])->assertOk();

        $this->assertSame(401, $this->profileStatus($otherPhone));
        $this->assertSame(200, $this->profileStatus($thisPhone));
    }

    #[Test]
    public function resetting_the_password_signs_out_every_device(): void
    {
        $user = User::factory()->create([
            'email' => 'alice@example.com',
            'reset_password_token' => 'valid-token',
            'reset_password_token_expire_at' => now()->addMinutes(5),
        ]);
        $phone = JWTAuth::fromUser($user);
        $this->travel(5)->seconds();

        $this->postJson('/api/reset-password', [
            'email' => 'alice@example.com',
            'token' => 'valid-token',
            'password' => 'new-password',
            'password_confirmation' => 'new-password',
        ])->assertOk();

        $this->assertSame(401, $this->profileStatus($phone));
    }

    #[Test]
    public function a_login_after_the_change_works(): void
    {
        $user = User::factory()->create(['password_changed_at' => now()]);
        $this->travel(5)->seconds();

        $this->assertSame(200, $this->profileStatus(JWTAuth::fromUser($user)));
    }
}

<?php

namespace Tests\Contract;

use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Mail;
use PHPUnit\Framework\Attributes\Test;
use Tests\Support\SignsSocialTokens;

/**
 * Contract tests for the auth/identity endpoints the iOS app depends on
 * for its session token and profile screen.
 *
 * Locks the response shape of login and profile so a backend change that
 * alters either (e.g. dropping `data.token` or renaming `total_friends`)
 * is caught before it can break the live app.
 */
class AuthContractTest extends ContractTestCase
{
    use RefreshDatabase, SignsSocialTokens;

    /** POST /api/login matches the login contract (the session-token payload). */
    #[Test]
    public function login_matches_contract(): void
    {
        User::factory()->create([
            'email' => 'contract@reacti.test',
            'password' => Hash::make('contract-password'),
        ]);

        $response = $this->postJson('/api/login', [
            'email' => 'contract@reacti.test',
            'password' => 'contract-password',
        ]);

        $response->assertOk();
        $this->assertMatchesContract($response->json(), 'login');
    }

    /** POST /api/social-login matches its contract, first for a new person and then for the account. */
    #[Test]
    public function social_login_matches_contract(): void
    {
        $this->fakeSocialProviders();
        $body = ['provider' => 'google', 'id_token' => $this->googleToken()];

        $ask = $this->postJson('/api/social-login', $body)->assertOk();
        $this->assertMatchesContract($ask->json(), 'social-login-signup-required');

        $created = $this->postJson('/api/social-login', $body + ['date_of_birth' => '1990-01-01', 'first_name' => 'Dana', 'username' => 'dana'])->assertOk();
        $this->assertMatchesContract($created->json(), 'social-login');
    }

    /** GET /api/profile matches the profile contract. */
    #[Test]
    public function profile_matches_contract(): void
    {
        $user = User::factory()->create();

        $response = $this->actingAs($user, 'api')->getJson('/api/profile');

        $response->assertOk();
        $this->assertMatchesContract($response->json(), 'profile');
    }

    /**
     * POST /api/register matches the register contract (the OTP-sent payload).
     *
     * Registration does not create the account — it emails a verification
     * OTP and returns the pending email/username — so the mailer is faked.
     */
    #[Test]
    public function register_matches_contract(): void
    {
        Mail::fake();

        $response = $this->postJson('/api/register', [
            'first_name' => 'Reg',
            // last_name is sent by the live app; the register service reads it
            // unguarded (a separate latent bug when omitted — out of scope here).
            'last_name' => 'Tester',
            'email' => 'newreg@reacti.test',
            // Required since the age gate shipped (config reacti.min_age).
            'date_of_birth' => '1990-01-01',
            'password' => 'password123',
            'password_confirmation' => 'password123',
        ]);

        $response->assertOk();
        $this->assertMatchesContract($response->json(), 'register');
    }

    /** GET /api/user-profile/{id} matches the user-profile contract. */
    #[Test]
    public function user_profile_matches_contract(): void
    {
        $viewer = User::factory()->create();
        $target = User::factory()->create();

        $response = $this->actingAs($viewer, 'api')->getJson('/api/user-profile/'.$target->id);

        $response->assertOk();
        $this->assertMatchesContract($response->json(), 'user-profile');
    }

    /**
     * POST /api/email-verify matches the email-verify contract: the app reads
     * the token and `can_pick_username`, which opens its "Your @name" screen.
     */
    #[Test]
    public function email_verify_matches_contract(): void
    {
        Cache::put('register_otp_verify@reacti.test', 1234, 300);
        Cache::put('register_data_verify@reacti.test', [
            'first_name' => 'Contract',
            'last_name' => 'Tester',
            'email' => 'verify@reacti.test',
            'phone' => null,
            'username' => '@contract_tester',
            'password' => bcrypt('password123'),
            'date_of_birth' => '1990-01-01',
            'otp' => 1234, 'otp_expires_at' => now()->addMinutes(5), 'attempts' => 0,
        ], 300);

        $response = $this->postJson('/api/email-verify', ['email' => 'verify@reacti.test', 'otp' => 1234]);

        $response->assertOk();
        $this->assertMatchesContract($response->json(), 'email-verify');
    }

    /** GET /api/username-available matches the username-available contract, free and taken. */
    #[Test]
    public function username_available_matches_contract(): void
    {
        User::factory()->create(['username' => '@taken_name']);
        $caller = User::factory()->create();

        foreach (['free_name', 'taken_name'] as $name) {
            $response = $this->actingAs($caller, 'api')->getJson('/api/username-available?username='.$name);

            $response->assertOk();
            $this->assertMatchesContract($response->json(), 'username-available');
        }
    }
}

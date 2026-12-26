<?php

namespace Tests\Feature\Auth;

use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Http;
use Illuminate\Testing\TestResponse;
use PHPUnit\Framework\Attributes\DataProvider;
use PHPUnit\Framework\Attributes\Test;
use Tests\Support\SignsSocialTokens;
use Tests\TestCase;
use Tymon\JWTAuth\Facades\JWTAuth;

/**
 * POST /api/social-login: sign in with Google or Apple.
 *
 * Covers which proofs are accepted, which account they open, and that a new
 * person passes the same age gate and phone limit as an email sign-up.
 */
class SocialLoginTest extends TestCase
{
    use RefreshDatabase, SignsSocialTokens;

    private const REFUSED = 'We could not confirm your sign-in. Please try again.';

    protected function setUp(): void
    {
        parent::setUp();
        $this->fakeSocialProviders();
    }

    /** Send a proof the way the app does. */
    private function socialLogin(string $token, array $extra = [], string $provider = 'google'): TestResponse
    {
        return $this->postJson('/api/social-login', ['provider' => $provider, 'id_token' => $token] + $extra);
    }

    /** A known Google account logs in, whatever its email is today, and the token works. */
    #[Test]
    public function a_known_google_account_logs_in(): void
    {
        $user = User::factory()->create(['google_id' => 'google-dana', 'email' => 'old@example.com']);

        $response = $this->socialLogin($this->googleToken())
            ->assertOk()
            ->assertJsonPath('data.id', $user->id)
            ->assertJsonPath('data.signup_required', false);

        $this->withToken($response->json('data.token'))->getJson('/api/profile')->assertOk();
    }

    /** Same Gmail address as an existing account: linked, logged in, password kept. */
    #[Test]
    public function the_same_email_links_the_existing_account(): void
    {
        $user = User::factory()->create(['email' => 'dana@gmail.com', 'password' => Hash::make('my-password')]);

        $this->socialLogin($this->googleToken())->assertOk()->assertJsonPath('data.id', $user->id);

        $user->refresh();
        $this->assertSame('google-dana', $user->google_id);
        $this->assertTrue(Hash::check('my-password', $user->password));
        $this->assertDatabaseCount('users', 1);
    }

    /** A password set before anybody proved the email stops working once the owner arrives. */
    #[Test]
    public function linking_an_unconfirmed_account_drops_its_password(): void
    {
        $user = User::factory()->create(['email' => 'dana@gmail.com', 'password' => Hash::make('strangers-pass'), 'otp_verified_at' => null]);

        $this->socialLogin($this->googleToken())->assertOk();

        $user->refresh();
        $this->assertNull($user->password);
        $this->assertNotNull($user->otp_verified_at);
    }

    /** A phone that got into the account before its email was proved is signed out; the owner's phone is not. */
    #[Test]
    public function linking_an_unconfirmed_account_ends_its_older_sessions(): void
    {
        $user = User::factory()->create(['email' => 'dana@gmail.com', 'otp_verified_at' => null]);
        $this->travel(-5)->minutes();
        $oldPhone = JWTAuth::fromUser($user);
        $this->travelBack();

        $ownersPhone = $this->socialLogin($this->googleToken())->assertOk()->json('data.token');

        foreach ([[$oldPhone, 401], [$ownersPhone, 200]] as [$token, $status]) {
            // Each call is a new request: tests would otherwise reuse the last token.
            $this->app['auth']->forgetGuards();
            $this->app['tymon.jwt']->unsetToken();
            $this->getJson('/api/profile', ['Authorization' => "Bearer {$token}"])->assertStatus($status);
        }
    }

    /** An account made with Google has no password, and guessing one is refused, not a crash. */
    #[Test]
    public function password_login_is_refused_without_a_password(): void
    {
        User::factory()->create(['email' => 'dana@gmail.com', 'password' => null]);

        $this->postJson('/api/login', ['email' => 'dana@gmail.com', 'password' => 'any-password'])
            ->assertStatus(401)
            ->assertJsonPath('message', 'Invalid password.');
    }

    /** Google cannot say who owns a non-Gmail address today, so it never opens an existing account. */
    #[Test]
    public function an_address_google_does_not_host_is_not_linked(): void
    {
        $user = User::factory()->create(['email' => 'dana@example.com']);

        $this->socialLogin($this->googleToken(['email' => 'dana@example.com']))
            ->assertStatus(409)
            ->assertJsonPath('message', 'This email already has an account. Please log in with your password.');

        $this->assertNull($user->refresh()->google_id);
    }

    /** A company address that Google hosts is as good as a Gmail address. */
    #[Test]
    public function a_company_address_google_hosts_is_linked(): void
    {
        $user = User::factory()->create(['email' => 'dana@example.com']);

        $this->socialLogin($this->googleToken(['email' => 'dana@example.com', 'hd' => 'example.com']))
            ->assertOk()
            ->assertJsonPath('data.id', $user->id);
    }

    /** A blocked account stays closed on this path too. */
    #[Test]
    public function an_inactive_account_is_refused(): void
    {
        User::factory()->create(['google_id' => 'google-dana', 'status' => 'inactive']);

        $this->socialLogin($this->googleToken())->assertStatus(403);
    }

    /** The first call of a new person creates nothing and hands back the name Google knows, with a free @name. */
    #[Test]
    public function a_new_person_is_asked_to_finish_the_sign_up(): void
    {
        $this->socialLogin($this->googleToken())
            ->assertOk()
            ->assertJsonPath('data', [
                'signup_required' => true, 'first_name' => 'Dana', 'last_name' => 'Levi', 'username' => '@dana_levi',
            ]);

        $this->assertDatabaseCount('users', 0);
    }

    /** Apple tells the name only to the phone, so the suggestion is built from what the app sends. */
    #[Test]
    public function an_apple_suggestion_uses_the_name_from_the_phone(): void
    {
        $this->socialLogin($this->appleToken(), ['first_name' => 'Noa', 'last_name' => 'Bar'], 'apple')
            ->assertOk()
            ->assertJsonPath('data.username', '@noa_bar');
    }

    /** No name from anywhere still gives an @name to start from. */
    #[Test]
    public function a_person_without_a_name_still_gets_a_suggestion(): void
    {
        $response = $this->socialLogin($this->appleToken(), [], 'apple')->assertOk();

        $this->assertMatchesRegularExpression('/^@user\d{4}$/', $response->json('data.username'));
    }

    /** With a birthday, a name and the chosen @name the account is made, in one step. */
    #[Test]
    public function a_new_person_with_a_birthday_gets_an_account(): void
    {
        $response = $this->socialLogin($this->googleToken(), [
            'date_of_birth' => '1990-01-01', 'first_name' => 'Dana', 'last_name' => 'Levi', 'device_id' => 'phone-1',
            'username' => '@Dana.L',
        ]);

        $response->assertOk()
            ->assertJsonPath('data.username', '@dana.l')
            ->assertJsonPath('data.signup_required', false);
        $this->assertDatabaseHas('users', [
            'username' => '@dana.l', 'email' => 'dana@gmail.com', 'google_id' => 'google-dana', 'is_google_signin' => true,
            'password' => null, 'status' => 'active', 'signup_device_id' => 'phone-1',
        ]);
    }

    /** @return array<string, array{?string, string}> A chosen @name, and what the person is told. */
    public static function refusedNames(): array
    {
        return [
            'taken, in other letters' => ['@NOA', 'That @name is taken.'],
            'too short' => ['ab', 'Your @name needs 3 to 20 characters.'],
            'none' => [null, 'Please choose an @name.'],
        ];
    }

    /** An @name nobody can have makes no account; the person changes it and sends again. */
    #[Test]
    #[DataProvider('refusedNames')]
    public function a_refused_name_makes_no_account(?string $username, string $message): void
    {
        User::factory()->create(['username' => '@noa']);

        $this->socialLogin($this->googleToken(), [
            'date_of_birth' => '1990-01-01', 'first_name' => 'Dana', 'username' => $username,
        ])->assertStatus(422)->assertJsonPath('message', $message);

        $this->assertDatabaseCount('users', 1);
    }

    /** An email sign-up still waiting for its code cannot collide with the new account. */
    #[Test]
    public function a_waiting_email_sign_up_is_dropped(): void
    {
        Cache::put('register_otp_dana@gmail.com', 1234, 300);
        Cache::put('register_data_dana@gmail.com', ['email' => 'dana@gmail.com'], 300);

        $this->socialLogin($this->googleToken(), ['date_of_birth' => '1990-01-01', 'first_name' => 'Dana', 'username' => 'dana'])->assertOk();

        $this->assertFalse(Cache::has('register_otp_dana@gmail.com'));
        $this->assertFalse(Cache::has('register_data_dana@gmail.com'));
    }

    /** The age gate holds on this path: one day short of 16 is refused. */
    #[Test]
    public function a_person_under_16_is_refused(): void
    {
        $this->socialLogin($this->googleToken(), [
            'date_of_birth' => now()->subYears(16)->addDay()->toDateString(), 'first_name' => 'Dana', 'username' => 'dana',
        ])->assertStatus(422)->assertJsonPath('message', 'You must be at least 16 to use Reacti.');

        $this->assertDatabaseCount('users', 0);
    }

    /** Apple may give no name, so the app has to ask for one. */
    #[Test]
    public function a_new_account_needs_a_first_name(): void
    {
        $this->socialLogin($this->appleToken(), ['date_of_birth' => '1990-01-01', 'username' => 'dana'], 'apple')
            ->assertStatus(422)
            ->assertJsonPath('message', 'First name is required.');
    }

    /** The limit on accounts per phone counts here too, before the birthday is asked. */
    #[Test]
    public function a_phone_at_its_limit_cannot_sign_up(): void
    {
        User::factory()->count(3)->create(['signup_device_id' => 'phone-1']);

        $this->socialLogin($this->googleToken(), ['device_id' => 'phone-1'])->assertStatus(429);
    }

    /** Apple's hidden address makes an account of its own, by design. */
    #[Test]
    public function an_apple_relay_address_signs_up(): void
    {
        $this->socialLogin($this->appleToken(), ['date_of_birth' => '1990-01-01', 'first_name' => 'Dana', 'username' => 'dana'], 'apple')->assertOk();

        $this->assertDatabaseHas('users', [
            'email' => 'abc123@privaterelay.appleid.com', 'apple_id' => 'apple-dana', 'is_apple_signin' => true,
        ]);
    }

    /** An address the provider did not check opens nothing. */
    #[Test]
    public function an_unchecked_email_is_refused(): void
    {
        User::factory()->create(['email' => 'dana@gmail.com']);

        $this->socialLogin($this->googleToken(['email_verified' => false]))->assertStatus(422);
    }

    /** @return array<string, array{array<string, mixed>}> What is wrong with the proof. */
    public static function badProofs(): array
    {
        return [
            'expired' => [['iat' => time() - 7200, 'exp' => time() - 3600]],
            'no end time' => [['exp' => null]],
            'made for another app' => [['aud' => 'somebody-elses-app']],
            'made by somebody else' => [['iss' => 'https://evil.example']],
            'without a user id' => [['sub' => null]],
        ];
    }

    /**
     * A proof that is old, foreign or incomplete is refused, even for a known account.
     *
     * @param  array<string, mixed>  $changes
     */
    #[Test]
    #[DataProvider('badProofs')]
    public function a_bad_proof_is_refused(array $changes): void
    {
        User::factory()->create(['google_id' => 'google-dana']);

        $this->socialLogin($this->googleToken($changes))->assertStatus(401)->assertJsonPath('message', self::REFUSED);
    }

    /** A proof signed with any key but the provider's is refused. */
    #[Test]
    public function a_forged_proof_is_refused(): void
    {
        $this->socialLogin($this->googleToken([], $this->newKey()))->assertStatus(401);
    }

    /** An Apple proof is not a Google proof, although both are good. */
    #[Test]
    public function a_proof_of_the_other_provider_is_refused(): void
    {
        $this->socialLogin($this->appleToken())->assertStatus(401);
    }

    /** Text that is no token at all gets the same plain answer, not a crash. */
    #[Test]
    public function rubbish_is_refused(): void
    {
        $this->socialLogin('not-a-token')->assertStatus(401);
    }

    /** No app ids set on the server means the provider is off. */
    #[Test]
    public function a_provider_without_app_ids_is_off(): void
    {
        config(['reacti.social_client_ids.google' => []]);

        $this->socialLogin($this->googleToken())->assertStatus(404);
        Http::assertNothingSent();
    }

    /** The provider's keys are fetched once and then reused. */
    #[Test]
    public function the_public_keys_are_fetched_once(): void
    {
        $this->socialLogin($this->googleToken())->assertOk();
        $this->socialLogin($this->googleToken())->assertOk();

        Http::assertSentCount(1);
    }

    /** The provider ids never leave the server with a user. */
    #[Test]
    public function provider_ids_are_hidden(): void
    {
        $user = User::factory()->make(['google_id' => 'google-dana', 'apple_id' => 'apple-dana', 'apple_refresh_token' => 'secret']);

        $this->assertArrayNotHasKey('google_id', $user->toArray());
        $this->assertArrayNotHasKey('apple_id', $user->toArray());
        $this->assertArrayNotHasKey('apple_refresh_token', $user->toArray());
    }
}

<?php

namespace Tests\Feature\Auth;

use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\Client\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Testing\TestResponse;
use PHPUnit\Framework\Attributes\Test;
use Tests\Support\SignsSocialTokens;
use Tests\TestCase;
use Tymon\JWTAuth\Facades\JWTAuth;

/**
 * Deleting an account also cancels its "Sign in with Apple", which Apple
 * requires. The server keeps Apple's token at sign-in and uses it on the
 * delete; neither step may ever stop the sign-in or the delete.
 */
class AppleLinkTest extends TestCase
{
    use RefreshDatabase, SignsSocialTokens;

    private const TOKEN_URL = 'https://appleid.apple.com/auth/token';

    private const REVOKE_URL = 'https://appleid.apple.com/auth/revoke';

    protected function setUp(): void
    {
        parent::setUp();
        $this->fakeSocialProviders();
        config(['services.apple' => [
            'team_id' => 'TEAM', 'key_id' => 'KEY', 'private_key' => $this->newAppleKey(),
        ]]);
    }

    /** Sign in with Apple the way the app does, with the one-time code. */
    private function appleLogin(array $extra = []): TestResponse
    {
        return $this->postJson('/api/social-login', $extra + [
            'provider' => 'apple', 'id_token' => $this->appleToken(), 'authorization_code' => 'one-time-code',
        ]);
    }

    /** Delete the account with a real token; the delete ends with a logout that reads it. */
    private function deleteAccount(User $user): TestResponse
    {
        return $this->withHeader('Authorization', 'Bearer '.JWTAuth::fromUser($user))
            ->deleteJson('/api/delete-profile');
    }

    /** The content of the signed token we prove ourselves to Apple with (its middle part). */
    private function secretClaims(Request $request): array
    {
        return json_decode(base64_decode(strtr(explode('.', $request['client_secret'])[1], '-_', '+/')), true);
    }

    /** A sign-in trades the one-time code for Apple's token and stores it encrypted. */
    #[Test]
    public function an_apple_sign_in_keeps_the_token(): void
    {
        Http::fake([self::TOKEN_URL => Http::response(['refresh_token' => 'apple-refresh'])]);
        $user = User::factory()->create(['apple_id' => 'apple-dana']);

        $this->appleLogin()->assertOk();

        $this->assertSame('apple-refresh', $user->refresh()->apple_refresh_token);
        $this->assertStringNotContainsString('apple-refresh', DB::table('users')->value('apple_refresh_token'));
        Http::assertSent(fn (Request $request): bool => $request->url() === self::TOKEN_URL
            && $request['code'] === 'one-time-code'
            && $request['client_id'] === 'apple-app'
            && $this->secretClaims($request)['iss'] === 'TEAM'
            && $this->secretClaims($request)['sub'] === 'apple-app');
    }

    /** A new account keeps the token too; the first call, before the birthday, leaves the code unused. */
    #[Test]
    public function a_new_apple_account_keeps_the_token(): void
    {
        Http::fake([self::TOKEN_URL => Http::response(['refresh_token' => 'apple-refresh'])]);

        $this->appleLogin()->assertOk()->assertJsonPath('data.signup_required', true);
        Http::assertNotSent(fn (Request $request): bool => $request->url() === self::TOKEN_URL);

        $this->appleLogin(['date_of_birth' => '1990-05-20', 'first_name' => 'Dana', 'username' => 'dana'])->assertOk();
        $this->assertSame('apple-refresh', User::firstWhere('apple_id', 'apple-dana')->apple_refresh_token);
    }

    /** Apple refusing the code does not stop the sign-in. */
    #[Test]
    public function a_refused_code_still_signs_in(): void
    {
        Http::fake([self::TOKEN_URL => Http::response(['error' => 'invalid_grant'], 400)]);
        $user = User::factory()->create(['apple_id' => 'apple-dana']);

        $this->appleLogin()->assertOk();

        $this->assertNull($user->refresh()->apple_refresh_token);
    }

    /** Without the Apple key, or without a code, the sign-in works and Apple is not asked. */
    #[Test]
    public function without_a_key_or_a_code_apple_is_not_asked(): void
    {
        User::factory()->create(['apple_id' => 'apple-dana']);

        $this->appleLogin(['authorization_code' => null])->assertOk();
        // The first login stays signed in, and the route is for guests only.
        auth('api')->logout();
        config(['services.apple.private_key' => null]);
        $this->appleLogin()->assertOk();

        Http::assertNotSent(fn (Request $request): bool => $request->url() === self::TOKEN_URL);
    }

    /** Deleting the account cancels the link at Apple. */
    #[Test]
    public function deleting_the_account_cancels_the_link(): void
    {
        Http::fake([self::REVOKE_URL => Http::response()]);
        $user = User::factory()->create(['apple_refresh_token' => 'apple-refresh']);

        $this->deleteAccount($user)->assertOk();

        $this->assertDatabaseMissing('users', ['id' => $user->id]);
        Http::assertSent(fn (Request $request): bool => $request->url() === self::REVOKE_URL
            && $request['token'] === 'apple-refresh'
            && $request['token_type_hint'] === 'refresh_token'
            && $request['client_id'] === 'apple-app');
    }

    /** Apple being down does not stop the delete. */
    #[Test]
    public function the_delete_works_when_apple_is_down(): void
    {
        Http::fake([self::REVOKE_URL => Http::response(status: 503)]);
        $user = User::factory()->create(['apple_refresh_token' => 'apple-refresh']);

        $this->deleteAccount($user)->assertOk();

        $this->assertDatabaseMissing('users', ['id' => $user->id]);
    }

    /** A token stored under an older APP_KEY cannot be read; the delete still works. */
    #[Test]
    public function the_delete_works_with_an_unreadable_token(): void
    {
        $user = User::factory()->create();
        DB::table('users')->where('id', $user->id)->update(['apple_refresh_token' => 'not readable']);

        $this->deleteAccount($user)->assertOk();

        $this->assertDatabaseMissing('users', ['id' => $user->id]);
        Http::assertNothingSent();
    }

    /** Someone who never used Apple is deleted without a word to Apple. */
    #[Test]
    public function an_account_without_apple_sends_nothing(): void
    {
        $this->deleteAccount(User::factory()->create())->assertOk();

        Http::assertNothingSent();
    }
}

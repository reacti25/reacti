<?php

namespace App\Services;

use App\Models\User;
use Firebase\JWT\JWT;
use Illuminate\Http\Client\ConnectionException;
use Illuminate\Http\Client\RequestException;
use Illuminate\Http\Client\Response;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
use Throwable;

/**
 * Cancels "Sign in with Apple" for a person who deletes their account.
 *
 * Apple requires this of every app that offers its sign-in. Cancelling needs
 * a token that Apple gives only at sign-in, so it is kept from then on.
 * Neither step may stop the person: a failure is logged and nothing more.
 * Does nothing until the Apple key is set (config services.apple).
 */
class AppleLinkService
{
    /** Seconds one signature made with our Apple key is good for. */
    private const SECRET_SECONDS = 300;

    /**
     * Keep the token that can cancel this person's Apple link later.
     *
     * Done at every Apple sign-in: someone who cancelled the link in the
     * iPhone's settings and came back has a new token, and the old is dead.
     *
     * @param  User  $user  The person who just signed in with Apple.
     * @param  string|null  $authorizationCode  The one-time code Apple gave the app.
     */
    public function remember(User $user, ?string $authorizationCode): void
    {
        if ($authorizationCode === null || ! $this->hasKey()) {
            return;
        }

        try {
            $answer = $this->post('token', ['grant_type' => 'authorization_code', 'code' => $authorizationCode]);
            $user->update(['apple_refresh_token' => $answer->json('refresh_token')]);
        } catch (Throwable $e) {
            Log::warning('Could not keep the Apple link', ['user_id' => $user->id, 'reason' => $e->getMessage()]);
        }
    }

    /**
     * Tell Apple this person no longer uses Reacti.
     *
     * @param  User  $user  The person whose account was just deleted.
     */
    public function cancel(User $user): void
    {
        try {
            // Inside the try: reading it decrypts, which fails after a change of APP_KEY.
            $token = $user->apple_refresh_token;
            if ($token === null || ! $this->hasKey()) {
                return;
            }

            $this->post('revoke', ['token' => $token, 'token_type_hint' => 'refresh_token']);
        } catch (Throwable $e) {
            Log::warning('Could not cancel the Apple link', ['user_id' => $user->id, 'reason' => $e->getMessage()]);
        }
    }

    /** Whether the server has the Apple key it needs to talk to Apple. */
    private function hasKey(): bool
    {
        return (bool) config('services.apple.private_key');
    }

    /**
     * Send a request to Apple in the name of our app.
     *
     * @param  string  $action  'token' or 'revoke'.
     * @param  array<string, string>  $fields  What this action needs besides who we are.
     * @return Response Apple's good answer.
     *
     * @throws ConnectionException|RequestException When Apple cannot be reached or refuses.
     */
    private function post(string $action, array $fields): Response
    {
        // One app per server: staging and production each have their own id.
        $appId = config('reacti.social_client_ids.apple')[0];

        return Http::asForm()
            ->connectTimeout(3)
            ->timeout(5)
            ->post("https://appleid.apple.com/auth/{$action}", $fields + [
                'client_id' => $appId,
                'client_secret' => $this->clientSecret($appId),
            ])
            ->throw();
    }

    /**
     * Prove who we are the way Apple wants it: a short-lived token signed with our key.
     *
     * @param  string  $appId  The app's bundle id.
     * @return string The signed token.
     */
    private function clientSecret(string $appId): string
    {
        return JWT::encode([
            'iss' => config('services.apple.team_id'),
            'iat' => time(),
            'exp' => time() + self::SECRET_SECONDS,
            'aud' => 'https://appleid.apple.com',
            'sub' => $appId,
        ], base64_decode(config('services.apple.private_key')), 'ES256', config('services.apple.key_id'));
    }
}

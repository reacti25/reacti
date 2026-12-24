<?php

namespace App\Services;

use App\Exceptions\ApiException;
use Exception;
use Firebase\JWT\JWK;
use Firebase\JWT\JWT;
use Illuminate\Http\Client\RequestException;
use Illuminate\Support\Facades\Cache;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
use stdClass;
use UnexpectedValueException;

/**
 * Checks the sign-in proof (an OpenID Connect id token) the app got from
 * Google or Apple.
 *
 * The app is never believed about who signed in: the token must be signed by
 * the provider, be made for one of our own apps and still be valid. Used by
 * {@see AuthService::socialLogin}.
 */
class SocialTokenVerifier
{
    /** Per provider: where its public keys are, and who it says it is. */
    private const PROVIDERS = [
        'google' => [
            'keys' => 'https://www.googleapis.com/oauth2/v3/certs',
            'issuers' => ['https://accounts.google.com', 'accounts.google.com'],
        ],
        'apple' => [
            'keys' => 'https://appleid.apple.com/auth/keys',
            'issuers' => ['https://appleid.apple.com'],
        ],
    ];

    /** Seconds of difference allowed between our clock and the provider's. */
    private const CLOCK_LEEWAY = 60;

    /**
     * Return who a sign-in proof belongs to.
     *
     * In the answer `email` is null unless the provider checked it, and
     * `owns_email` says whether that check is good enough to open an
     * existing account.
     *
     * @param  string  $provider  'google' or 'apple'.
     * @param  string  $idToken  The proof as the app received it.
     * @return array{id: string, email: string|null, owns_email: bool, first_name: string|null, last_name: string|null}
     *
     * @throws ApiException 404 when the provider is switched off, 401 when the proof is not good.
     * @throws RequestException When the provider's keys cannot be fetched.
     */
    public function verify(string $provider, string $idToken): array
    {
        $clientIds = config("reacti.social_client_ids.{$provider}");
        if (empty($clientIds)) {
            throw new ApiException('This way to sign in is not available.', 404);
        }

        // Outside the try: a provider we cannot reach is our problem (500),
        // not a bad proof.
        $keys = $this->publicKeys($provider);

        try {
            JWT::$leeway = self::CLOCK_LEEWAY;
            $claims = JWT::decode($idToken, JWK::parseKeySet($keys, 'RS256'));
            $this->ensureMadeForUs($claims, $provider, $clientIds);
        } catch (Exception $e) {
            // The reason only; the token itself must never reach a log.
            Log::warning("Refused a {$provider} sign-in", ['reason' => $e->getMessage()]);

            throw new ApiException('We could not confirm your sign-in. Please try again.', 401);
        }

        return $this->identity($provider, $claims);
    }

    /**
     * The provider's current public keys, kept for an hour.
     *
     * Both providers publish a new key well before they sign with it.
     *
     * @param  string  $provider  A key of {@see self::PROVIDERS}.
     * @return array The decoded JSON Web Key Set.
     *
     * @throws RequestException When the provider answers with an error.
     */
    private function publicKeys(string $provider): array
    {
        return Cache::remember("social_keys_{$provider}", 3600, fn (): array => Http::connectTimeout(3)
            ->timeout(5)
            ->get(self::PROVIDERS[$provider]['keys'])
            ->throw()
            ->json());
    }

    /**
     * Refuse a correctly signed token that was not made for this app.
     *
     * @param  stdClass  $claims  The token's content, signature already checked.
     * @param  string  $provider  A key of {@see self::PROVIDERS}.
     * @param  list<string>  $clientIds  Our own app ids at that provider.
     *
     * @throws UnexpectedValueException When a claim is missing or wrong.
     */
    private function ensureMadeForUs(stdClass $claims, string $provider, array $clientIds): void
    {
        if (! in_array($claims->iss ?? null, self::PROVIDERS[$provider]['issuers'], true)) {
            throw new UnexpectedValueException('Wrong issuer');
        }
        if (! in_array($claims->aud ?? null, $clientIds, true)) {
            throw new UnexpectedValueException('Made for another app');
        }
        // The library checks the end time only when there is one.
        if (! isset($claims->exp)) {
            throw new UnexpectedValueException('No end time');
        }
        if (! is_string($claims->sub ?? null) || $claims->sub === '') {
            throw new UnexpectedValueException('No user id');
        }
    }

    /**
     * Pick the person out of a checked token.
     *
     * @param  string  $provider  A key of {@see self::PROVIDERS}.
     * @param  stdClass  $claims  Checked token content.
     * @return array{id: string, email: string|null, owns_email: bool, first_name: string|null, last_name: string|null}
     */
    private function identity(string $provider, stdClass $claims): array
    {
        // Apple has sent this flag both as true and as the text "true".
        $verified = filter_var($claims->email_verified ?? false, FILTER_VALIDATE_BOOLEAN);
        $email = $verified && isset($claims->email) ? strtolower(trim($claims->email)) : null;

        return [
            'id' => $claims->sub,
            'email' => $email,
            // Google vouches for who has an address today only for Gmail and
            // for company accounts it hosts ("hd"). Any other address was
            // checked once, maybe years ago, and may have a new owner.
            'owns_email' => $email !== null
                && ($provider === 'apple' || str_ends_with($email, '@gmail.com') || ! empty($claims->hd)),
            // Google only; Apple gives the name to the app, once.
            'first_name' => $claims->given_name ?? null,
            'last_name' => $claims->family_name ?? null,
        ];
    }
}

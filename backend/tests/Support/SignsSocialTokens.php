<?php

namespace Tests\Support;

use Firebase\JWT\JWT;
use Illuminate\Support\Facades\Http;
use OpenSSLAsymmetricKey;

/**
 * Plays Google and Apple in tests: signs id tokens with a key made for the
 * test run and answers the server's request for the providers' public keys.
 */
trait SignsSocialTokens
{
    /** The provider's key, made once for the whole run because it is slow. */
    private static ?OpenSSLAsymmetricKey $providerKey = null;

    /** Switch both providers on and serve their public keys; nothing else may be fetched. */
    protected function fakeSocialProviders(): void
    {
        config(['reacti.social_client_ids' => ['google' => ['google-app', 'google-android'], 'apple' => ['apple-app']]]);

        self::$providerKey ??= $this->newKey();
        $rsa = openssl_pkey_get_details(self::$providerKey)['rsa'];
        Http::preventStrayRequests();
        Http::fake([
            'www.googleapis.com/oauth2/v3/certs' => Http::response($this->keySet($rsa)),
            'appleid.apple.com/auth/keys' => Http::response($this->keySet($rsa)),
        ]);
    }

    /**
     * A good Google proof for Dana, with $changes to its content (null removes a claim).
     *
     * @param  array<string, mixed>  $changes
     */
    protected function googleToken(array $changes = [], ?OpenSSLAsymmetricKey $signedWith = null): string
    {
        return $this->sign($changes + [
            'iss' => 'https://accounts.google.com',
            'aud' => 'google-app',
            'sub' => 'google-dana',
            'email' => 'Dana@gmail.com',
            'email_verified' => true,
            'given_name' => 'Dana',
            'family_name' => 'Levi',
        ], $signedWith);
    }

    /**
     * A good Apple proof for Dana, with $changes to its content.
     *
     * @param  array<string, mixed>  $changes
     */
    protected function appleToken(array $changes = []): string
    {
        return $this->sign($changes + [
            'iss' => 'https://appleid.apple.com',
            'aud' => 'apple-app',
            'sub' => 'apple-dana',
            'email' => 'abc123@privaterelay.appleid.com',
            // Apple's own form of the flag.
            'email_verified' => 'true',
        ]);
    }

    /** A fresh key pair. The small config file is needed on Windows, where PHP has none. */
    protected function newKey(): OpenSSLAsymmetricKey
    {
        $config = tempnam(sys_get_temp_dir(), 'ssl');
        file_put_contents($config, "[req]\ndistinguished_name=dn\n[dn]\n");
        $key = openssl_pkey_new(['config' => $config, 'private_key_bits' => 2048, 'private_key_type' => OPENSSL_KEYTYPE_RSA]);
        unlink($config);

        return $key;
    }

    /** Sign a token that is valid for an hour unless the claims say otherwise. */
    private function sign(array $claims, ?OpenSSLAsymmetricKey $key = null): string
    {
        $claims = array_filter($claims + ['iat' => time(), 'exp' => time() + 3600], fn ($value) => $value !== null);

        return JWT::encode($claims, $key ?? self::$providerKey, 'RS256', 'key-1');
    }

    /** The public half in the form the providers publish it. */
    private function keySet(array $rsa): array
    {
        return ['keys' => [[
            'kty' => 'RSA', 'alg' => 'RS256', 'use' => 'sig', 'kid' => 'key-1',
            'n' => JWT::urlsafeB64Encode($rsa['n']), 'e' => JWT::urlsafeB64Encode($rsa['e']),
        ]]];
    }
}

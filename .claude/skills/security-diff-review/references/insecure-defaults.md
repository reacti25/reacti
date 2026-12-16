# Insecure defaults and fail-open configuration

Use when a diff touches `backend/config/*.php`, `.env.example`, an `env()`
call, a `String.fromEnvironment` in the app, a feature switch, or a security
parameter (lifetime, attempts, window, key). Six categories, each with when
to report and when to skip.

## The one question

Not "is there a literal?" but "does the app **run** with the insecure value
when configuration is missing?"

- **Configurable**: a lookup with a fallback, e.g. `env('X', 'literal')`.
  It is a finding only if the app runs with the fallback. `env('JWT_SECRET')`
  with no fallback returns null and tymon refuses to sign: fail-secure.
- **Unconditional**: insecure as written, no config involved (a hardcoded
  `'*'`, a stack trace in a response). A missing env var is never a reason
  to dismiss one of these.

## Laravel sharp edge: env() outside config/

With `php artisan config:cache` (staging and production both cache config:
see `ios-testflight.yml` and the deploy workflows) `env()` returns null
everywhere except inside `config/*.php`. So an `env('X', 'fallback')` in
`app/` silently takes the fallback on the servers even when `.env` sets X.
Example to know: `backend/app/Services/FirebaseSettingService.php` reads
`env('FIREBASE_CREDENTIALS', '')`. New code should read `config('...')`, with
the `env()` call in a config file.

## 1. Fallback secrets

**Report when:** a default supplied for a missing key feeds signing,
encryption, sessions, tokens or third-party auth.
**Skip when:** the default is random per boot, or only a cache key or
correlation id.

```php
// Finding: tokens signable with a known key if JWT_SECRET is unset
'secret' => env('JWT_SECRET', 'reacti-dev-secret'),
// Current, fail-secure
'secret' => env('JWT_SECRET'),
```

The one-time media HMAC uses `config('app.key')`. Any change that gives
`APP_KEY` a fallback, or signs when it is empty, makes view-once links
forgeable.

## 2. Default credentials

**Report when:** a credential a running deployment can log in with,
including seeded accounts.
**Skip when:** test factories, `.env.example` placeholders, docs.

Reacti specifics: `backend/database/seeders/StagingTestAccountsSeeder.php`
creates `smoke-a@reacti.test` / `smoke-b@reacti.test` with the password from
`STAGING_SEED_PASSWORD` (via `config('seeding.*')`) and refuses to run when
it is unset: the pattern to copy. A seeder or migration that creates an
admin with a literal password, or a seeder that can run on production, is a
finding.

## 3. Fail-open switches

**Report when:** the unconfigured value disables a security control.
**Skip when:** the unconfigured value is the secure one, or the flag is never
read at the enforcement point.

Read the default, not the name:

```php
'debug' => (bool) env('APP_DEBUG', false),          // good: off unless set
'blacklist_enabled' => env('JWT_BLACKLIST_ENABLED', true), // good
'require_friendship' => env('REQUIRE_FRIENDSHIP', false),  // hypothetical: a finding if it gates access
```

Good pattern already in the repo, `InsightsController::index`:

```php
$token = (string) config('analytics.insights_token');
if ($token === '') {
    return $this->error(null, 'Not found', 404);   // unset = route off, not open
}
if (! hash_equals($token, (string) $request->bearerToken())) { ... }
```

Without the empty check, an unset token and a request with no bearer would
compare `'' === ''` and pass. Any new shared-secret check must reject an
empty configured secret first.

Zero, empty and null semantics: what does `0` mean for a one-time open
window, an OTP lifetime, `throttle:` attempts, a JWT TTL? If 0 or null can
mean "forever" or "no limit", the code must reject it or document and test
the meaning.

## 4. Weak crypto

**Report when:** a broken or non-cryptographic primitive stands in for a
security one: passwords, tokens, OTPs, signatures.
**Skip when:** checksums, cache keys, file-name randomness for collision
avoidance only.

- Passwords: Laravel `Hash::make` (bcrypt). Flag `md5`/`sha1`/`hash()` on a
  password, or truncating before hashing.
- Random secrets (OTP, invite codes, reset tokens): `random_int` or
  `Str::random` (both CSPRNG). Flag `rand()`, `mt_rand()`, `uniqid()`,
  `time()` based values for anything secret.
- Comparison of secrets: `hash_equals`, never `==`/`===`.
- HMAC-SHA256 is fine; the algorithm alone is never the finding. Trace to
  the use before filing.

## 5. Permissive access

**Report when:** access is granted to someone who should not have it,
hardcoded or as the unconfigured fallback.
**Skip when:** deliberate public endpoints with a stated reason (the list in
`reacti-attack-surface.md` section 1).

- CORS: `backend/config/cors.php` takes an explicit list from
  `CORS_ALLOWED_ORIGINS`; `'*'` or `supports_credentials => true` is a
  finding.
- Directories: `mkdir($path, 0755, true)` in `Helper.php` (the comment there
  says 0777 was removed). `0777`/`0666` on anything is a finding.
- Storage: private media belongs on the `local` disk; moving it to `public`
  is a finding.
- Channels: a `Broadcast::channel` that returns `true`.

## 6. Debug leakage

**Report when:** internal detail reaches a response, a public port, or a
log a lower-privileged party can read.
**Skip when:** detail goes only to server logs or Sentry and the user sees a
generic message.

- `$e->getMessage()` or a trace in a JSON response.
- Channel callbacks that log user data on every subscription.
- A Flutter error dialog that shows a raw `DioException` with the URL (one-
  time media links and reset tokens live in URLs).

## App (Dart) defaults

`String.fromEnvironment` with a production default
(`app/lib/networks/endpoints.dart`, `realtime_config.dart`) means a build
that forgets `--dart-define` talks to production. Do not add more of these
for keys or secrets; a missing secret should fail the build or the feature,
not fall back.

## Verifying a candidate (refute first)

Start from "not a finding" and stop at the first step that kills it:

1. Is the file reachable in production (not a test, seeder-for-tests, or
   local-only tool)?
2. Is the insecure value the one that runs? For configurable values: does
   the code fail secure instead when the key is missing?
3. Is the value actually insecure for this use?
4. Does it reach a security decision? Name the sink (`hash_equals`, a
   channel callback, a query scope, a JWT signer).
5. Configurable only: does every deployment set the key? Lower the severity
   if the deploy always sets it, but still report a fallback secret: a new
   server or a wiped `.env` would run with it. You cannot read the server
   `.env` (never ask Achia for it); say "unknown" when you cannot tell.

An incomplete trace is not a finding; say what you could not confirm.

---

Source: Adapted from github.com/trailofbits/skills plugins/insecure-defaults (README.md, references/*.md) @ c8b8821 (CC-BY-SA-4.0); changes: tailored to Reacti. This adapted file is licensed CC BY-SA 4.0.

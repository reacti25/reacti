# Reacti attack surface: what to check, and the patterns to compare against

Each section names the current good pattern in the repo (verified at the
time of writing; re-read the file before relying on it, premises go stale)
and what a diff can break. Paths are relative to the repo root.

## 1. Authentication (backend)

- JWT via tymon (`backend/config/jwt.php`): secret is `env('JWT_SECRET')`
  with no fallback; `ttl` defaults to 43200 minutes (30 days); `algo` comes
  from `JWT_ALGO` (HS256 default); `blacklist_enabled` defaults to true.
  Flag a diff that adds a literal fallback secret, turns the blacklist off,
  makes TTL unbounded (`null`), or lets a request choose the algorithm.
- Routes: `backend/routes/api.php`. Guest routes (`login`, `register`, OTP,
  password reset) sit in `guest:api` with `throttle:6,1` or `throttle:12,1`;
  the comment there explains why (a 4-digit OTP falls in minutes without
  it). Everything else is inside `Route::group(['middleware' => 'auth:api'])`.
- Deliberately public routes, each with a reason comment: `/app-version`,
  `/invites/{code}` (throttled against enumeration), the two one-time media
  routes (signature in the link), `/internal/insights` (shared-secret).
- Tests to extend: `backend/tests/Feature/Auth/` (`AuthRateLimitTest.php`,
  `OtpNotInResponseTest.php`, `LoginTest.php`).

Check in a diff:
- New route outside `auth:api` without a reason and a throttle.
- A removed `throttle:` on an auth or OTP route.
- Login errors that tell "no such user" apart from "wrong password".
- An OTP or reset token returned in a response (the OTP test exists because
  this happened), reusable after use, or valid without expiry.

## 2. Authorization and IDOR on ids

The model to copy is scoping in the query, so a foreign id simply finds
nothing:

```php
// ChatService::markAsViewed
$chat = Chat::where('id', $message_id)->where('receiver_id', $user_id)->first();
```

and scoped `exists:` validation rules, proven by
`backend/tests/Feature/Security/ScopedExistsRulesTest.php` (a reply to a
message from another conversation gets 422).

Check in a diff:
- `Chat::find($id)`, `GroupMessage::find($id)`, `Room::find($id)`,
  `User::find($request->user_id)` with no owner/receiver/member condition.
- A route parameter or body field that names another user
  (`{receiver_id}`, `user_id`, `group_id`) used to read or write without
  checking friendship, block state or group membership
  (`backend/tests/Feature/Security/FriendsOnlyTest.php` covers the
  friends-only rule).
- Unscoped `exists:table,id` in a Form Request under
  `backend/app/Http/Requests/`.
- Admin endpoints (`backend/app/Http/Controllers/Web/Backend/`) are behind
  `['web', 'auth', 'admin']` in `backend/bootstrap/app.php`; a new admin
  route outside that group is HIGH.
- Null on both sides: `(int) $user->id === (int) $room?->user_one_id` is
  safe only because a missing room casts to 0 and no user has id 0. A
  rewrite that compares nullable values with `==` can pass for the wrong
  reason.

Prove a fix with a Feature test where user B acts on user A's object and
gets 403/404/422, plus the in-scope case still succeeding.

## 3. File uploads

- App media: `SendChatMessageRequest` and `SendGroupMessageRequest` validate
  `file|mimes:jpg,jpeg,png,gif,mp4,mov,webm|max:51200`; avatars use
  `image|mimes:jpg,jpeg,png,gif|max:5120`.
- One-time media is stored on the private `local` disk with a random
  40-character name (`OneTimeMediaService::store`).
- Older paths write to `public_path('uploads/...')` and build the name from
  `getClientOriginalExtension()` (`backend/app/Helpers/Helper.php`,
  `GroupService.php`, `AdminGroupChatService.php`, `AdminProfileService.php`).
  The admin chat forms accept `svg`, `zip`, `rar`, `doc*`.

Check in a diff:
- New upload without a Form Request rule, or a widened `mimes:` list.
- Client-supplied name or extension reaching a path under `public/`
  (anything served from the web root with an executable or `svg`/`html`
  extension is a stored-XSS or code-execution risk).
- Private media moved to a public disk, or a URL that never expires.
- Path built from request input without a fixed base directory.

## 4. One-time media (view-once)

- `backend/app/Services/OneTimeMediaService.php`: link
  `/api/one-time-media/{message_id}/{signature}`, signature
  `hash_hmac('sha256', 'one-time-media:'.$messageId, config('app.key'))`,
  checked with `hash_equals` before any DB read; `isFetchable` closes the
  link once the open window passes or the exchange is erased.
- `backend/app/Services/GroupOneTimeMediaService.php`: link includes the
  member id and the HMAC binds it (`'group-one-time-media:'.$messageId.':'.$userId`),
  so each member's "once" is their own.
- The 1:1 link is a bearer capability: anyone holding it can fetch within the
  window. That is by design; a diff that logs it, puts it in analytics, or
  sends it in a push payload widens who holds it.
- Tests: `backend/tests/Feature/Chat/OneTimeMediaTest.php`,
  `backend/tests/Feature/Group/GroupOneTimeMediaTest.php`,
  `app/integration_test/group_one_time_test.dart`.

Check in a diff:
- `hash_equals` replaced by `==` or `===` (timing), or the comparison moved
  after a DB lookup that leaks existence.
- Signature input that drops the domain prefix or the user id (a group link
  replayable by another member, or a 1:1 signature valid as a group one).
- A key other than `config('app.key')`, or any fallback key. With an empty
  key `hash_hmac` still returns a value, so signatures become forgeable; the
  signing code should refuse an empty key rather than sign with it.
- The open window lengthened or removed; `finish`/erase callable by the
  wrong party (only the original sender may finish a one-time reaction).

## 5. Websocket channels (Reverb, Pusher protocol)

- Auth endpoints: `/api/broadcasting/auth` (JWT, `withBroadcasting` in
  `backend/bootstrap/app.php`) and `/broadcasting/auth` (web session,
  `Broadcast::routes` in `backend/routes/web.php`).
- `backend/routes/channels.php`: `chat-room.{room_id}` (room member),
  `chat-receiver.{id}`, `chat-sender.{id}`, `group-message.{userId}`,
  `notify.{id}`, `test-notify.{id}` all compare the user to the id. The
  callbacks deliberately do not log (an older version wrote emails to logs).
- Events in `backend/app/Events/` broadcast on `PrivateChannel`s.

Check in a diff:
- A new channel whose callback returns `true`, or checks only that the user
  is logged in.
- `Channel` (public) instead of `PrivateChannel` for anything user-specific.
- An event that broadcasts a full model (`$this->chat`) where `broadcastWith`
  should pick fields; payloads must not carry emails, phone numbers,
  `file` paths of one-time media, or tokens.
- An existing event sent to a wider audience (a group event fanned out to
  non-members, a reaction event to anyone but the original sender).
- The app's channel auth URL default: `realtime_config.dart` falls back to
  `https://reacti.io/api/broadcasting/auth` when `BROADCAST_AUTH_URL` is
  not defined, like `endpoints.dart` falls back to production.
- There is no dedicated test for the channel callbacks today; a diff that
  changes `channels.php` should add one.

## 6. Mobile app (Flutter)

- Bearer token: `app/lib/networks/auth_token_store.dart` keeps it in
  `flutter_secure_storage` (Keychain / Keystore) with an in-memory mirror.
  Only the non-secret user id and FCM token live in GetStorage. Test:
  `app/test/networks/auth_token_store_test.dart`.
- Logging: `app/lib/networks/dio/log.dart` redacts `authorization`,
  `password`, `password_confirmation`, `otp`, `token`, `access_token`,
  `refresh_token`. Test: `app/test/networks/dio_log_redaction_test.dart`.
- TLS: no `HttpOverrides`/`badCertificateCallback`; enforced by
  `app/test/no_tls_override_test.dart`.
- Base URLs: `app/lib/networks/endpoints.dart` and `realtime_config.dart`
  default to production; staging builds must pass `--dart-define`.

Check in a diff:
- A credential written to GetStorage, SharedPreferences or a file.
- A new secret-bearing field (one-time media URL, reset token, invite code)
  logged, sent to Sentry/PostHog, or shown in an error message; extend
  `redactedKeys` if so.
- A new `String.fromEnvironment(..., defaultValue: <prod URL or key>)`.
- Native channels (`call_status`, `clip_maker`, `secure_screen`,
  `selfie_mirror`, `analytics`) given file paths or URLs from untrusted
  message data without validation.
- `secure_screen` (screenshot blocking for one-time media) weakened.

## 7. Responses, errors, debug

- Envelope `{success, message, data, code}` (docs/conventions.md).
- `backend/config/app.php`: `'debug' => (bool) env('APP_DEBUG', false)`.
- `backend/config/cors.php`: explicit origin list from
  `CORS_ALLOWED_ORIGINS`, `supports_credentials` false; test
  `backend/tests/Feature/Security/CorsTest.php`.
- Session cookie flags: `backend/tests/Feature/Security/SessionSecureCookieTest.php`.

Check in a diff:
- Exception messages, SQL errors or traces in a JSON response.
- `data` that returns a whole `User` (email, phone) where a public profile
  is meant; check `$hidden` on the model.
- CORS widened to `*` or credentials turned on.

## 8. Admin panel (Blade)

- Small Blade admin under `backend/resources/views/`. `{!! !!}` appears in a
  few layouts and the privacy-policy page. Chat text, usernames and group
  names are attacker-controlled; rendering them unescaped in admin views is
  stored XSS against the admin. A diff adding `{!! $something !!}` with user
  data is HIGH.

---

Source: Adapted from github.com/trailofbits/skills plugins/differential-review and plugins/sharp-edges (references/auth-patterns.md) @ c8b8821 (CC-BY-SA-4.0); changes: tailored to Reacti. This adapted file is licensed CC BY-SA 4.0.

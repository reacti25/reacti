# PHP 8.3 / Laravel 11 sharp edges, and auth footguns

APIs and idioms where the easy path is the insecure one. The backend runs
PHP 8.3, so some classic PHP 5/7 tricks no longer work; they are marked.

## Loose comparison

```php
"0e123" == "0e456"   // true in PHP 8 too: both numeric strings, compared as 0
"abc" == 0           // false in PHP 8 (was true in PHP 7)
null == false        // true
"0" == false         // true
"" == null           // true
```

Rule: anything that compares a secret, a hash, a token, an id from the
request, or a role uses `hash_equals` (secrets) or `===` (everything else),
and `in_array($x, $list, true)`. Watch `(int)` casts on both sides of an id
check: `(int) null === (int) null` is `0 === 0`, true. It is safe in
`routes/channels.php` only because no user has id 0.

`strcmp($array, $string)` returning null was a PHP 7 bypass; PHP 8 throws a
`TypeError`, which Laravel turns into a 500. Not a bypass any more, but an
unhandled 500 on bad input is still worth a Form Request rule.

## Casting strings to bool

`(bool) "false"` is `true`. Laravel's `env()` converts the literal strings
`true`/`false`/`null`/`empty`, but values read from the `settings` table, a
request field or JSON do not get that treatment. A security switch stored as
text must be compared explicitly (`=== '1'`, `filter_var(..., FILTER_VALIDATE_BOOLEAN)`).

## Mass assignment

- `Model::create($request->all())` or `->update($request->all())` lets the
  caller set any fillable column, and every column when `$guarded = []`.
  `backend/app/Models/Setting.php` uses `$guarded = []`;
  `FirebaseTokens.php` documents why it no longer does (a crafted payload
  could set columns it should not).
- Use `$request->validated()` from a Form Request, and set ownership columns
  (`sender_id`, `user_id`) from `Auth::guard('api')->id()`, never from input.
- A diff adding a column like `is_admin`, `role`, `user_id` to `$fillable`
  needs a look at every `create`/`update` call on that model.

## Raw SQL

- `DB::raw`, `whereRaw`, `selectRaw`, `orderByRaw` with string interpolation
  of request data is SQL injection. Bindings are the fix:
  `selectRaw('... = ?', [$value])`. `FriendService.php` shows the bound form
  with a comment. Column names and sort directions cannot be bound: map them
  through an allowlist.

## Output in Blade (admin panel)

`{{ }}` escapes; `{!! !!}` does not. User-controlled text (messages,
usernames, group names, bios) rendered with `{!! !!}` is stored XSS against
the admin.

## Dangerous functions

| Pattern | Risk | Instead |
|---|---|---|
| `unserialize($input)` | object injection, Laravel has known gadget chains | `json_decode`, or `['allowed_classes' => false]` |
| `extract($request->all())`, `$$name` | overwrites variables like `$isAdmin` | explicit assignment |
| `include`/`require` with input | file inclusion | fixed map of allowed files |
| `exec`, `shell_exec`, `system`, `passthru`, backticks, `Process::run("... $x")` | command injection | array form `Process::run(['cmd', $x])` or a PHP API |
| `preg_replace` with a user-supplied pattern | ReDoS; `/e` is gone since PHP 7 | fixed patterns |
| `Storage::path($request->x)`, `public_path(... $input)` | path traversal | fixed base dir plus a generated name |

## Validation footguns

- `exists:chats,id` without a scope accepts any id in the table (see
  `ScopedExistsRulesTest.php`). Scope it: `Rule::exists('chats', 'id')->where('room_id', $roomId)`.
- `mimes:` checks the content-guessed type, but the stored extension may
  still come from `getClientOriginalExtension()`; generate the name instead.
- Removing `required` or adding `sometimes`/`nullable` on an id field can
  turn a null into "act on everything" when a later filter is conditional,
  e.g. `->when($request->room_id, ...)` is skipped for null.

## Authentication and session footguns

- **Comparison**: `hash_equals` for tokens and signatures; reject an empty
  configured secret before comparing (see `InsightsController`).
- **Enumeration**: login, forgot-password and register must answer the same
  way for "no such user" and "wrong password"/"exists".
- **OTP**: 4 digits means 10,000 tries; the `throttle:6,1` on the guest
  routes is the primary control. An OTP must expire, be single-use, and never
  be returned in a response (`OtpNotInResponseTest.php`).
- **Reset tokens**: single-use, time-limited, invalidated on use and on
  password change.
- **JWT**: logout must invalidate (blacklist on); a password change or
  account deletion should invalidate outstanding tokens; the algorithm comes
  from config, never from the token header.
- **Truncation**: bcrypt ignores bytes past 72; reject over-long passwords
  rather than truncating silently.
- **Randomness**: `random_int`, `random_bytes`, `Str::random` for secrets;
  never `rand`, `mt_rand`, `uniqid`, or anything time-based.

## Authorization footguns

- Check in one endpoint, missing in its sibling: `show` scoped, `delete` not;
  1:1 scoped, group version not; app route scoped, admin route not.
- Substring role checks (`str_contains($role, 'admin')`).
- Any-match logic where all-match was meant.
- A check done only in the Flutter client (hiding a button) with no server
  check.

## Configuration cliffs

For every security number or switch a diff adds, ask what happens with
`0`, `-1`, `''`, `null`, and a typo:

- A window of `0` minutes: closed immediately, or never closes?
- `throttle:0,1`: Laravel treats it as zero attempts allowed, but a custom
  limiter might treat it as "off".
- `ttl => null` in `config/jwt.php` means tokens never expire.
- An env var holding `"false"` read with `(bool)` (see above).

Fix by validating at the point of use (reject non-positive values), not by
documenting.

## Dart notes (app side)

- `==` on `String` is fine in Dart; there is no type juggling, but there is
  no constant-time compare either: secrets are never compared in the app.
- `bool.fromEnvironment`/`String.fromEnvironment` are compile-time; a
  default value ships in every build that forgets the define.
- `jsonDecode` returns `dynamic`; a server field that changes type (int vs
  bool) breaks the live app before it breaks security, but casts like
  `as bool` on a security flag (`is_blurred`, `one_time`) must have a safe
  default when the field is missing: blurred, not unblurred.

---

Source: Adapted from github.com/trailofbits/skills plugins/sharp-edges (references/lang-php.md, auth-patterns.md, config-patterns.md, crypto-apis.md) @ c8b8821 (CC-BY-SA-4.0); changes: tailored to Reacti. This adapted file is licensed CC BY-SA 4.0.

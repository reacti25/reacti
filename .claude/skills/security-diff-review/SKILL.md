---
name: security-diff-review
description: Security review of a Reacti branch diff or PR before merge. Load when asked to "security review", "check this PR for security", "is this safe to merge", or when a diff touches backend/routes/*.php, routes/channels.php, config/{jwt,cors,app,broadcasting}.php, Http/Requests, upload code, OneTimeMediaService/GroupOneTimeMediaService, mark-viewed, app/lib/networks/, auth_token_store.dart or realtime_config.dart. Covers authz/IDOR on message ids, uploads, secrets, fail-open defaults, one-time media HMAC, channel auth, mobile token storage, a false-positive check and a variant hunt.
---

# Security diff review (Reacti)

Review what a branch changes for security regressions before it merges. The
unit of review is the diff (`origin/develop...HEAD` or a PR), not the whole
repo. Every finding must survive a false-positive check, and every real
finding triggers a search for the same bug elsewhere.

Load `clean-code-standards` first (repo rule 16). This skill does not repeat
its rules; it adds the security lens.

## Reacti rules that override this skill

- **Report first; fixes go on their own branch.** Findings go to the chat
  (and to the PR as a comment only if Achia asks). A fix is a normal change:
  its own branch, tests, the testing lab, Achia's yes before develop
  (docs/RULES.md rules 1-3). No report files in the repo.
- **Plain words for Achia.** Lead with one sentence per finding saying who
  could do what to whom ("another logged-in user could open your one-time
  photo"). Technical detail follows.
- **Patent flow.** A fix that touches blur/unblur, `recordVideoSilently()`,
  reaction upload, `POST /auth/chat/mark-viewed/{id}` or its broadcasts needs
  the end-to-end regression test (patent harness
  `app/test/features/chat/widget/patent_flow_interactive_test.dart`,
  `backend/tests/Feature/Patent/`). The reaction video is the most sensitive
  data in the app: it must only ever reach the original sender.
- **Never touch production** to "prove" a finding. Prove it with a failing
  Feature test (PHPUnit, SQLite) or a Dart test with hand-written fakes (no
  mockito/mocktail).
- **Never weaken TLS** (`app/test/no_tls_override_test.dart` enforces it) and
  never ask Achia for a secret to test something.

## When not to use

- Docs-only or formatting-only diffs, unless they touch `.github/workflows/`
  (use `ci-workflow-security` for workflows).
- Whole-repo audits with no diff: say so, and offer a scoped review instead.

## Step 0: scope and triage

```sh
git fetch origin
git diff origin/develop...HEAD --stat          # or: gh pr diff <N> --name-only
git log origin/develop..HEAD --oneline
```

Classify each changed file by risk, not by size (a two-line change can
remove an authorization check):

| Risk | Reacti paths |
|------|--------------|
| HIGH | `backend/routes/api.php`, `backend/routes/channels.php`, `backend/routes/web.php`, `backend/bootstrap/app.php`, `backend/config/{jwt,cors,app,auth,broadcasting,filesystems,session}.php`, `backend/app/Http/Controllers/Api/**`, `backend/app/Http/Requests/**`, `backend/app/Services/*OneTime*`, `ChatService.php`, `GroupMessageService.php`, `AuthService.php`, `PasswordResetService.php`, `backend/app/Helpers/Helper.php` (uploads), `app/lib/networks/**`, `app/lib/features/chat/data/realtime_config.dart`, `receiver_message_widget.dart` |
| MEDIUM | other services, models (`$fillable`, `$guarded`, `$hidden`, casts), migrations, events in `backend/app/Events/`, admin controllers under `Web/Backend/` |
| LOW | tests, docs, UI copy, styling |

A change classed LOW that removes a check is HIGH. "Just a refactor" is HIGH
until you have shown behaviour is unchanged.

## Step 1: read before and after, and the history of removed code

For each HIGH/MEDIUM hunk, read the old and new version in full (not just
the diff lines) and write down: what changed, what it now allows, and what
protection the removed lines gave.

For every removed check, find out why it was added:

```sh
git log -S "where('receiver_id'" --oneline -- backend/
git log --oneline --grep="fix(security)\|security\|IDOR\|leak" -- <file>
git blame origin/develop -- <file> | grep -n "<removed text>"
```

Removed code from a `fix(security)` / "leak" / "IDOR" commit is a red flag:
treat it as a regression until proven otherwise. Code re-added after a
security removal is a regression by default.

## Step 2: walk the Reacti checklist

Apply each area the diff touches. Full detail, with the current good
patterns and real file paths to compare against, is in
[references/reacti-attack-surface.md](references/reacti-attack-surface.md).

1. **Authentication.** New routes sit inside the `auth:api` group in
   `backend/routes/api.php` unless they are deliberately public, and public
   ones carry a `throttle:` and a comment saying why. Guest/OTP routes keep
   their throttles (4-digit OTP is brute-forceable without them).
2. **Authorization and IDOR.** Any `{message_id}`, `{room_id}`, `{group_id}`,
   `{user_id}` from the URL or body must be scoped to the caller in the query
   itself, e.g. `Chat::where('id', $id)->where('receiver_id', $userId)`
   (`ChatService::markAsViewed`). `Chat::find($id)` followed by no ownership
   check is the classic miss. Group actions check membership. Prove the deny
   path with a test where user B gets 403/404 on user A's message.
3. **Uploads.** Validation in a Form Request (`mimes:` + `max:`), storage
   name not taken from the client, private media on the `local` disk. Watch
   `getClientOriginalExtension()` + `public_path('uploads/...')` and admin
   forms that allow `svg`.
4. **One-time media.** Links are `hash_hmac('sha256', ..., config('app.key'))`
   compared with `hash_equals`; the group link binds the member id. Check the
   open window (`isFetchable`), erase paths, and that no response leaks the
   raw `file` path or a non-expiring URL.
5. **Websocket channels.** Every `Broadcast::channel` in
   `backend/routes/channels.php` compares the authenticated user to the
   channel id (or room membership). A new channel, or a new event broadcast
   on an existing one, must not put another user's data on a channel they
   can subscribe to. Broadcast payloads carry no emails, tokens or paths.
6. **Secrets and insecure defaults.** No secret in the diff; no new
   `env('X', 'literal')` fallback for a key, token or URL; no fail-open
   switch. See [references/insecure-defaults.md](references/insecure-defaults.md).
7. **Mobile.** The bearer token stays in `AuthTokenStore`
   (`flutter_secure_storage`), never GetStorage; new log/analytics fields go
   through `redactSensitive` (`app/lib/networks/dio/log.dart`); no new
   `String.fromEnvironment` default that silently points a staging build at
   production; no TLS override.
8. **Response and errors.** The envelope `{success, message, data, code}`
   must not grow user emails, phone numbers, OTPs, tokens, file paths or
   stack traces. `APP_DEBUG` stays false-by-default.
9. **PHP sharp edges.** Loose `==` on secrets, `unserialize`, `extract`,
   raw SQL with interpolation, mass assignment. See
   [references/php-laravel-sharp-edges.md](references/php-laravel-sharp-edges.md).

## Step 3: tests and blast radius

```sh
git diff origin/develop...HEAD --name-only | grep -v -i test   # production code
git diff origin/develop...HEAD --name-only | grep -i test      # tests changed
grep -rn "markAsViewed(" backend/app app/lib | wc -l            # callers of a changed function
```

- New endpoint or changed check with no Feature test for the **denied**
  case: raise the risk one level and say so.
- Changed validation with unchanged tests: HIGH.
- Many callers (20+) of a changed security function: review the callers too.

Run the relevant tests locally before reporting:

```sh
cd backend && php -d extension=sqlite3,pdo_sqlite,gd -d memory_limit=1G vendor/bin/phpunit tests/Feature/Chat/OneTimeMediaTest.php
cd app && flutter test test/networks/
```

## Step 4: false-positive check (before anything is reported)

LLM reviewers over-report. For each suspected bug, follow
[references/verify-and-hunt.md](references/verify-and-hunt.md) part A:
restate the claim precisely, trace the data from the attacker's request to
the sink, look for the guard that makes it safe (middleware, Form Request,
scoped query, channel callback), and pass the gates (reachable, attacker
controls the input, real impact, no framework protection that blocks it).
Re-read the code after reaching a verdict: do not invent a mitigation you
have not seen.

## Step 5: variant hunt (after each true positive)

One root cause usually has siblings: the same unscoped `find($id)` in the
group controller, the same client-extension upload in another service.
Follow [references/verify-and-hunt.md](references/verify-and-hunt.md) part B:
write the root cause as one sentence, grep for the exact instance first,
then generalize one element at a time across the whole repo (`backend/app`,
`app/lib`, admin `Web/Backend`), and record why each rejected candidate is
safe.

## Step 6: report

In the chat, in this order:

1. One line verdict: "No security regressions found" or "N issues, M block
   the merge".
2. Per finding:
   - **Plain words**: who can do what.
   - **Severity / confidence**: High, Medium, Low, Info; and how sure.
   - **Where**: `file:line` in the branch, and the commit that introduced it.
   - **Attack path**: numbered steps through real endpoints.
   - **Evidence**: the code, and the failing test if you wrote one.
   - **Fix direction** and the test that should prove it.
   - **Variants**: other places with the same root cause, or "searched X,
     none".
3. What you did not cover (files skimmed, areas skipped), stated honestly.
4. Rejected candidates in one line each, with the reason, so the next
   reviewer does not redo them.

## Red flags that always need full analysis

- A removed `where('receiver_id'|'sender_id'|'user_id', ...)` or membership
  check.
- A route moved out of the `auth:api` group, or a removed `throttle:`.
- A new `Broadcast::channel` or a callback that returns `true` unconditionally.
- `hash_equals` replaced by `==`/`===`, or a signature that drops the user id.
- `env()` with a literal fallback for a secret, or `APP_DEBUG` defaulting on.
- The token moved out of `AuthTokenStore`, or a key removed from
  `redactedKeys`.

Source: Adapted from github.com/trailofbits/skills plugins/differential-review, plugins/fp-check, plugins/variant-analysis, plugins/insecure-defaults, plugins/sharp-edges @ c8b8821 (CC-BY-SA-4.0); changes: tailored to Reacti. This adapted file is licensed CC BY-SA 4.0.

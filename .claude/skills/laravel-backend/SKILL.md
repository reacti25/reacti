---
name: laravel-backend
description: "How to write Laravel 11 backend code in Reacti's backend/ (JSON API for the iOS/Android app). Load before adding or changing a route in backend/routes/api.php, a controller under app/Http/Controllers/Api, a Form Request, a service in app/Services, a model, an event, a migration, an artisan command, a file upload, or anything that sends push, mail or broadcasts. Triggers: 'new endpoint', 'add a column', 'N+1', 'slow query', 'policy', 'authorization', 'upload', 'migration', 'env()', 'cache:clear', 'queue', 'schedule'."
---

# Reacti Laravel backend

Load `clean-code-standards` first (docs, small functions, tests, branches, staging first). This
skill is the Laravel-specific layer under it. Exact naming and layout live in
`docs/conventions.md`; read its Backend section before touching code.

Stack facts (verified in the repo): Laravel 11.53, PHP 8.3 in CI, PHPUnit 11, JWT auth (`auth:api`,
tymon), Reverb/Pusher broadcasting, kreait Firebase for push, Resend for mail. Streamlined
Laravel 11 layout: middleware, exceptions and routing are in `backend/bootstrap/app.php`; there is
no `Http/Kernel.php` or `Console/Kernel.php`. Prod and staging are one Hostinger CloudPanel server
each, on a MySQL-family database (MariaDB 11 per `.github/workflows/migration-tests.yml`).

## Consistency first

Before writing anything, open the sibling controller, service, Form Request and test for the same
domain and copy their shape. A second way of doing the same job is worse than the old way. The
rules below are defaults for new code; where existing code differs, follow the existing pattern
unless it is a correctness or security bug, and say so in the PR.

## The request path

```
routes/api.php  ->  Form Request (validates)  ->  thin controller  ->  service  ->  envelope
```

1. **Route** in `backend/routes/api.php`: kebab-case path, `{camelCase}` placeholder for new routes
   (old routes still use `{message_id}`; do not rename them, the live app calls them), inside the
   right `Route::middleware(['auth:api'])` group. Sensitive or expensive routes get a
   `throttle:N,1` like the guest routes at the top of the file.
2. **Form Request** under `app/Http/Requests/<Domain>/<Action>Request.php`, extending
   `App\Http\Requests\ApiFormRequest`. That base returns the 422 envelope with the first error
   message. Use array or pipe rules like the neighbours; scope every `exists:` rule to the caller
   (see `SendChatMessageRequest::rules()` and its `reply_to_id` rule, which closed an IDOR).
   Pass `$request->validated()` onward, never `$request->all()`.
3. **Controller** under `app/Http/Controllers/Api/<Domain>/`: get the user, call one service
   method, return the envelope. No queries, no business rules. Use `App\Traits\ApiResponse`
   (`$this->success($data, $message, $code)` / `$this->error($data, $message, $code)`).
4. **Service** in `app/Services/<Domain>Service.php`, injected through the constructor. Expected
   business failures throw `App\Exceptions\ApiException($message, $status)`; the controller catches
   it and maps it to `$this->error([], $e->getMessage(), $e->status())`. Unexpected exceptions are
   logged with `Log::error(...)` and answered with a fixed 500 message, never `$e->getMessage()`.
   Copy the try/catch shape from `AuthenticationController::register()`.

## Response envelope and status codes

Every endpoint returns `{success, message, data, code}` with the HTTP status equal to `code`
(table in `docs/conventions.md`). `ApiResponse::error()` also emits a legacy `status: false` key for
old app builds; keep it, do not read it in new code.

**The live App Store app is older than the code on develop.** It parses today's shapes. So:

- New endpoints: real status codes (201 created, 403, 404, 409, 422, 429), never 200 with
  `success: false`.
- Existing endpoints: the shape AND the status code are a contract. Some still answer 200 with a
  404 body (for example `ChatController::markAsViewed`). Changing that, renaming a field, changing
  a type (int vs bool `is_viewed` broke prod on 2026-05-23) or making a field nullable is a
  breaking change: it needs a Contract test update, a BackwardsCompat check, and the app-first
  release order. See the `laravel-testing` skill.
- Prefer additive changes: a new optional field, an opt-in query parameter
  (`conversation()` takes `limit`/`before` and stays unchanged without them).
- API Resources live in `app/Http/Resources/`. Changing one changes every endpoint that uses it;
  grep for its usages and run the Contract suite.

## Authorization: Policies for object-level checks

There is no `app/Policies/` yet; today ownership is checked inside services (scoped queries,
`ApiException(..., 404)`). For **new** endpoints that act on a specific record (a message, group,
invite), add a Policy so the rule is one testable class:

- `app/Policies/<Model>Policy.php`, methods returning `bool` (`view`, `update`, `delete`).
  Laravel 11 auto-discovers `App\Models\Chat` -> `App\Policies\ChatPolicy`.
- In the controller: `if ($request->user()->cannot('update', $chat)) { return $this->error([], 'Message not found', 404); }`.
  Answer **404, not 403**, when a 403 would tell a stranger the record exists.
- Do not rely on `Gate::authorize()` or a Form Request `authorize()` returning false: both throw an
  `AuthorizationException` whose default rendering is not the Reacti envelope. If you use them,
  render that exception into the envelope and cover it with a test.
- Authentication (`auth:api`) is not authorization, and validation is not authorization.

## Database work

Read `references/eloquent-and-queries.md` before writing a query that touches more than one row,
and `references/migrations.md` before writing any migration. The short version:

- Eager load what you iterate: `->with(['sender:id,first_name,last_name,avatar'])`, keeping the
  keys Eloquent needs. `withCount()` for counts. Lock the query count in a test.
- Multi-row writes that must succeed together go in `DB::transaction(...)` (see
  `ProfileService`'s account delete: tokens and user in one transaction). Side effects (files,
  broadcasts, push) run **after** the commit, never inside it.
- Every list has a deterministic `orderBy` with an `id` tie-breaker.
- Migrations are expand/contract: add nullable, guard with `Schema::hasColumn`, never drop or
  rename in the same deploy as the code that stops using it. **Prod may lack a column that
  SQLite tests have**; a query naming it fails only on MySQL (the 2026-10-15 `thumbnail` incident,
  locked by `tests/Feature/Privacy/MediaDeletionTest.php`).

## Side effects: push, broadcasts, mail, analytics

Reality on the servers today (check before you change it):

- **Whether a queue worker runs is not settled in the repo.** Older docblocks
  (`MessageReadEvent`, `MessageDeliveredEvent`) say staging has none; the operator's server notes
  from 2026-10-21 say supervisor now runs `queue:work` on both prod and staging, and the prod
  deploy runs `queue:restart`. Until someone checks the server, treat queued work as possibly
  never running: a queued job or a queued `ShouldBroadcast` event may be silently dropped.
- So the established pattern for slow work the user should not wait for is Laravel's
  **`defer()`**: answer first, then broadcast and push in the same PHP process
  (`ChatService::send()`, `GroupMessageService`, `ChatService::markAsViewed()`). Analytics uses
  `dispatch(fn)->afterResponse()` (`PostHogTransport`).
- New realtime events implement `ShouldBroadcastNow`, use the `BroadcastsToConfiguredConnections`
  trait, and resolve their payload to a plain array in the constructor (copy `MessageSendEvent`).
- A broadcast or push failure must never fail the request: wrap it in `try { ... } catch
  (\Throwable $e) { Log::error(...); }` inside the deferred callback.
- Mail whose failure the user must see (OTP, password reset) stays synchronous so the controller
  can answer 500 "Failed to send...". Do not make it `ShouldQueue`.
- Introducing real queued jobs (`app/Jobs`, `ShouldQueue`, retries, `failed()`) needs a worker on
  staging and prod first. That is a server change: Achia's decision, staging first. Raise it, do
  not assume it.

## Scheduling

Laravel 11 schedules live in `backend/routes/console.php` (`Schedule::command(...)`), but **nothing useful is scheduled
today**: `routes/console.php` holds only the example `inspire` command, so even if the server
runs a scheduler process (the 2026-10-21 server notes say supervisor does), no real job runs
(see `OneTimeMediaService`). Recurring work is either
triggered lazily from a request (one-time media cleanup on chat-list open) or by a GitHub Actions
cron that SSHes to **staging only** and runs an artisan command (`staging-prune.yml` ->
`chat:prune-stale-staging`). A new command goes in `app/Console/Commands/` (auto-registered),
must be safe to run twice, bounds its work (chunks), and defaults to report-only when it deletes
(`media:prune-orphans`). Adding a server cron is a server change: ask Achia.

## Config and environment

- `env()` only inside `backend/config/*.php`; application code reads `config('file.key')`. After
  `config:cache` (every deploy runs it) `env()` in app code returns null.
- New keys go in `backend/.env.example` with a safe default (`tests/Unit/EnvExampleProdSafeTest.php`
  checks it) and in `docs/configuration.md`. Real values are set on staging first, by the
  operator, never pasted into chat.
- Environment checks: `app()->isProduction()` / `app()->environment('staging')`, not
  `env('APP_ENV')`. Staging-only behaviour must double-gate like `config/staging.php`.

## File uploads

- Validate by content: `'file' => 'nullable|file|mimes:jpg,jpeg,png,gif,mp4,mov,webm|max:51200'`.
- The server chooses the name **and** the extension: `Str::random(40).'.'.$file->extension()` or
  `$file->hashName()` (both derive the extension from the content). Never build a stored name
  from `getClientOriginalName()` or `getClientOriginalExtension()` alone; a `.php` name in a
  public, executable folder is code execution. In this repo use `Helper::fileUpload()` /
  `Helper::uploadImage()`, which pick the extension through `Helper::safeExtension()`.
- Private media goes on the `local` disk and is streamed through a signed route
  (`OneTimeMediaService`); public files under `public/uploads/` are served by the web server and
  cached by Cloudflare.
- Deleting a message or account deletes its files too (`Helper::deleteFiles`). Delete files only
  after the database transaction commits.

## Cache

- The cache store holds **auth state**: the JWT logout blacklist (tymon `Illuminate` storage) and
  the `throttle` rate-limit counters. `php artisan cache:clear` revives logged-out tokens and
  resets OTP brute-force limits. Never run it by hand on a server and never add it to a script
  or a deploy workflow.
- `Cache::remember($key, $ttl, fn () => ...)` for read-through caching; `Cache::add()` for an
  atomic "only if absent"; `Cache::lock()` when two requests must not run a block at once.
- `CACHE_STORE=file` in `.env.example`: no cache tags. Do not use `Cache::tags()`.

## Outbound HTTP

Always set `->timeout(...)` (and `connectTimeout`) on `Http::` calls, `->throw()` or check
`successful()` before trusting a body, and retry only idempotent requests. External calls in a
request path belong in `defer()` or `afterResponse()`.

## Security quick list

- Mass assignment: models list `$fillable`; never `create($request->all())`.
- No raw SQL with interpolated input; map user-chosen sort columns to an allow-list.
- Sensitive model fields in `$hidden` (passwords, tokens, emails of strangers). A Resource that
  exposes a user to non-friends must not leak email or phone.
- Rate limit anything that sends mail, push or OTPs, or is a lookup a stranger could enumerate.

## Before you hand off

From `backend/`:

```sh
php vendor/bin/pint --dirty
php -d memory_limit=1G vendor/bin/phpstan analyse --no-progress
php -d extension=sqlite3 -d extension=pdo_sqlite -d extension=gd -d memory_limit=1G vendor/bin/phpunit tests/Feature/<Area>
```

Then the full suite with the same flags, and the testing lab on the branch (rules 1 and 2 in
`docs/RULES.md`). Tests come from the `laravel-testing` skill.

## Reacti rules that override this skill

- **Patent flow**: anything touching `POST /auth/chat/mark-viewed/{id}`, the send endpoints, a
  `type: "reaction"` message or the broadcast events needs the end-to-end test updated
  (`tests/Feature/Patent/ReactionFlowTest.php`, `GroupReactionFlowTest.php`, plus the app harness).
  `mark-viewed` must keep working even when read receipts are off.
- Response shape changes ship app first (`clean-code-standards` Part 2).
- All work on a branch; nothing into develop, onto staging or prod without Achia's yes; never touch
  the production server; staging config changes are made by the operator after Achia agrees.
- No long dashes in any user-facing string, including API `message` texts the app shows.

Source: Adapted from laravel/boost .ai/laravel/skill/laravel-best-practices (SKILL.md and rules/*), .ai/laravel/11, .ai/pint, .ai/enforce-tests.blade.php @ 1caa4f2 (MIT); changes: tailored to Reacti.

---
name: laravel-testing
description: "How to write and run PHPUnit tests for Reacti's Laravel backend (backend/tests/Unit, Feature, Contract, BackwardsCompat). Load before adding or fixing a backend test, changing an endpoint's response shape, touching mark-viewed or reaction sends, or running the backend suite locally. Triggers: 'write a test', 'contract test', 'PHP Tests failing', 'could not find driver', 'query count', 'Event::fake', 'Storage::fake', 'RefreshDatabase', 'phpunit'."
---

# Reacti backend tests (PHPUnit)

Load `clean-code-standards` first (Part 1 section 4 sets the bar: every change has tests, the
required check "PHP Tests" stays green, never skip or weaken a test to merge). Code-side rules are in
the `laravel-backend` skill. Reacti uses **PHPUnit 11, not Pest**, on Laravel 11.

## Consistency first

Read the tests next to the code you change and copy their structure. A pattern repeated in the suite
is the convention, even where this skill would choose differently. Do not rewrite or delete an
existing test to match this skill; report the drawback instead.

## Where tests go

`backend/phpunit.xml` maps four suites; `php artisan test` in CI runs all of them:

| Dir | What | Base class |
|---|---|---|
| `tests/Unit/` | pure logic (helpers, model accessors, the contract matcher) | `PHPUnit\Framework\TestCase` when no container is needed, else `Tests\TestCase` (follow neighbours) |
| `tests/Feature/<Area>/` | real HTTP requests, services, commands, events, against SQLite | `Tests\TestCase` + `RefreshDatabase` |
| `tests/Contract/` | wire shape of every endpoint the app parses, via committed schemas | `Tests\Contract\ContractTestCase` |
| `tests/BackwardsCompat/` | shapes the live App Store build needs, frozen from its Dart models | `Tests\BackwardsCompat\BackwardsCompatTestCase` |

`tests/Smoke/` runs against a deployed server with `phpunit-smoke.xml` and is not part of the normal
run. Do not add a new top-level test dir without updating `phpunit.xml` and the workflow.

Test environment (from `phpunit.xml`): SQLite `:memory:`, `QUEUE_CONNECTION=sync`,
`CACHE_STORE=array`, `MAIL_MAILER=array`, `BROADCAST_CONNECTION=null`, `BCRYPT_ROUNDS=4`, fixed
`APP_KEY` and `JWT_SECRET`. Because the queue is `sync` in tests, a queued job "works" in tests even
where no worker runs on the servers.

## Running tests locally (Windows)

The local PHP has no SQLite or GD loaded by default, and `php artisan test` starts a child process
that drops `-d` flags (fails with "could not find driver"). Run PHPUnit directly, from `backend/`,
with **one `-d extension=` per extension** (a comma list does not load):

```sh
cd backend
php -d extension=sqlite3 -d extension=pdo_sqlite -d extension=gd -d memory_limit=1G vendor/bin/phpunit tests/Feature/Chat/ChatControllerTest.php
php -d extension=sqlite3 -d extension=pdo_sqlite -d extension=gd -d memory_limit=1G vendor/bin/phpunit --filter=mark_viewed
php -d extension=sqlite3 -d extension=pdo_sqlite -d extension=gd -d memory_limit=1G vendor/bin/phpunit --testsuite=Contract
php -d extension=sqlite3 -d extension=pdo_sqlite -d extension=gd -d memory_limit=1G vendor/bin/phpunit
```

`gd` is needed by `UploadedFile::fake()->image()`. Run the narrowest file first, then the whole suite.
"PHP Tests" in CI also runs `vendor/bin/pint --test` and PHPStan
(`php -d memory_limit=1G vendor/bin/phpstan analyse --no-progress`), and enforces a coverage floor
(`--min=70`); never lower it.

## Writing a test

- Class `FooTest` in the folder of the area; methods use `#[Test]` (from
  `PHPUnit\Framework\Attributes\Test`) and a snake_case sentence name, the dominant style
  (`mark_viewed_withholds_seen_when_off_but_still_marks_viewed`). Some older files use the
  `test_` prefix; keep each file consistent.
- The name states the result and the condition, with the status for API errors
  (`returns_404_when_the_message_belongs_to_another_conversation`). Not `test_store`.
- A one-line docblock above each test says what it locks and why it matters (house style).
- Arrange, act, assert, separated by blank lines. Each test makes its own records with factories
  (`User::factory()`, `Chat::factory()->blurredMedia()`, `Room::factory()->between($a, $b)`) and the
  `makeFriends($a, $b)` helper in `tests/TestCase.php` (only friends can message each other).
- Call endpoints as the app does: `$this->actingAs($user, 'api')->postJson('/api/auth/chat/...')`.
- Assert known literal values, not values computed with the code under test. Use `assertSame`
  over `assertEquals`. Prefer named response assertions (`assertOk`, `assertCreated`,
  `assertNotFound`, `assertForbidden`, `assertUnprocessable`) and `assertJsonPath('data.chat.id', ...)`.
- Check the whole result of a write: the envelope (`success`, `code`, `message`), the database
  (`assertDatabaseHas` / `assertDatabaseMissing`), the files (`Storage::disk(...)->assertExists`) and
  the side effects (events, push, mail). On the failure path, assert none of them happened.
- Freeze time when dates matter: `$this->travelTo('2026-01-01 12:00:00')`, never
  `Carbon::setTestNow()` by hand. Edit windows (10 minutes), the 24 h staging prune and one-time
  expiry all depend on it.

Copy-ready examples for every item below are in `references/test-patterns.md`.

## Fakes and test doubles

Use the first that fits:

1. **Laravel fakes** for facades: `Event::fake([MessageSendEvent::class])` (always pass the class
   names), `Storage::fake('public')`, `Mail::fake()`, `Http::fake(['eu.i.posthog.com/*' => ...])` with
   `Http::preventStrayRequests()`, `Exceptions::fake()` to assert a reported exception.
   Create factory records before `Event::fake()` if a model event matters.
2. **Recording doubles already in `tests/Support/`**: `RecordingPush` (bind with
   `$this->app->instance(PushNotificationService::class, $push)`), `RecordingAnalyticsTransport`,
   `ThrowingBroadcaster`. Reuse them rather than writing a new one.
3. Mockery (`$this->mock(Foo::class)`) only for a boundary that leaves the process and has no
   fake. Never mock Eloquent or the query builder; use the real SQLite database.

`Queue::fake()` is unused in the suite because the app has no queued jobs (see `laravel-backend`).

**Deferred work**: broadcasts and push run in `defer()` after the answer. In a service-level test,
assert nothing was dispatched, then run `defer()->invoke()` (import `use function
Illuminate\Support\defer;`) and assert the dispatch. Pattern:
`ChatControllerTest::send_tells_the_friend_only_after_it_has_answered`.

## Response shape changes: Contract and BackwardsCompat

The old App Store app breaks on a shape change while the staging app (new) looks fine; that emptied
every private chat on 2026-05-23. So:

- Any new endpoint the app will parse gets a schema in `tests/Contract/schemas/<name>.json` and a
  test in `tests/Contract/<Group>ContractTest.php` using
  `$this->assertMatchesContract($response->json(), '<name>')`. Process in
  `tests/Contract/README.md` (capture once, hand-write the schema, delete the capture).
- Schemas are additive-safe: extra fields pass; missing, renamed, retyped or wrongly null fields
  fail. Adding a field needs no schema change; changing one does.
- If a Contract or BackwardsCompat test fails, the change breaks a client. Do not edit the schema
  to make it pass unless the change is intended, the app side ships with it, and the release goes
  app first. Never edit `tests/BackwardsCompat/live-app-*/` schemas to fit new code: they describe
  an app already in users' hands.
- `.github/workflows/contract-tests.yml` and `backwards-compat.yml` also run these suites on PRs.

## Authorization and validation tests

- For each new endpoint: no token (401), another user's record (404 when existence must not leak,
  else 403), invalid input (422 envelope with the exact `message`), success (response + database).
- When a Policy exists, test its full allow/deny matrix in a Policy test with a data provider
  (`#[DataProvider('...')]`, a `public static` method with named keys), and keep **one** HTTP test
  per endpoint proving the controller calls it.
- Test every scoped `exists:` rule with an id from a conversation the caller is not in (the
  `reply_to_id` IDOR).

## Query count (N+1 guard)

For list endpoints and anything that iterates relations, build several rows and lock the count:
`$this->expectsDatabaseQueryCount(7);` before the request. If the number grows with the row count,
there is an N+1. The count includes auth and middleware queries; derive it once, write it as a
literal, and explain it in a comment.

## Columns prod may lack

SQLite does not reproduce MySQL's "Unknown column" error. When code must work without a column,
drop it in the test and fail on any query that names it (`MediaDeletionTest::dropThumbnailColumn`).

## Reacti rules that override this skill

- **Patent flow**: a change to mark-viewed, sends, `type: "reaction"` messages or their broadcast
  events updates `tests/Feature/Patent/ReactionFlowTest.php` / `GroupReactionFlowTest.php` (never
  weaken them) and the app-side harness (`app/test/features/chat/widget/patent_flow_interactive_test.dart`).
  `mark-viewed` must still mark viewed when read receipts are off.
- Never `markTestSkipped`, delete an assertion, or loosen a schema to get green. Fix the cause or
  report the failure honestly.
- Green local tests are not the gate: the testing lab passes on the branch, and nothing goes to
  develop or staging without Achia's yes (`docs/RULES.md`).
- No long dashes in user-facing strings, including API messages asserted in tests.

Source: Adapted from laravel/boost .ai/laravel/skill/testing-best-practices (SKILL.blade.php and rules/*), .ai/phpunit/core.blade.php, .ai/enforce-tests.blade.php @ 1caa4f2 (MIT); changes: tailored to Reacti.

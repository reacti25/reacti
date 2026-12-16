# Reacti backend test patterns

Copy-ready shapes for the `laravel-testing` skill. Each mirrors a real file named in its heading;
open that file before copying, it may have moved on.

## Feature test skeleton (`tests/Feature/Chat/*`)

```php
<?php

namespace Tests\Feature\Chat;

use App\Events\MessageSendEvent;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Event;
use PHPUnit\Framework\Attributes\Test;
use Tests\TestCase;

/**
 * What this file locks, and why it matters to the app.
 */
class ExampleSendTest extends TestCase
{
    use RefreshDatabase;

    /** A friend's text message is stored and answered with 200 and the chat row. */
    #[Test]
    public function sending_text_to_a_friend_stores_it_and_returns_the_chat(): void
    {
        [$alice, $bob] = User::factory()->count(2)->create();
        $this->makeFriends($alice, $bob);

        $response = $this->actingAs($alice, 'api')
            ->postJson("/api/auth/chat/send/{$bob->id}", ['text' => 'hi']);

        $response->assertOk()
            ->assertJsonPath('success', true)
            ->assertJsonPath('code', 200);
        $this->assertDatabaseHas('chats', [
            'sender_id' => $alice->id,
            'receiver_id' => $bob->id,
            'text' => 'hi',
        ]);
    }
}
```

## Error envelope (any `ApiFormRequest` or `ApiException` path)

```php
$response = $this->actingAs($alice, 'api')
    ->postJson("/api/auth/chat/send/{$bob->id}", ['message_type' => 'bogus']);

$response->assertUnprocessable()
    ->assertJsonPath('success', false)
    ->assertJsonPath('code', 422)
    ->assertJsonPath('message', 'The selected message type is invalid.');
$this->assertDatabaseCount('chats', 0);
```

Assert the exact message: the app shows it to the user.

## Not your record: 404, nothing changed

```php
[$alice, $bob, $mallory] = User::factory()->count(3)->create();
$room = Room::factory()->between($alice, $bob)->create();
$chat = Chat::factory()->blurredMedia()->create([
    'sender_id' => $alice->id, 'receiver_id' => $bob->id, 'room_id' => $room->id,
]);

$this->actingAs($mallory, 'api')->postJson("/api/auth/chat/mark-viewed/{$chat->id}");

$this->assertSame(1, (int) $chat->fresh()->is_blurred);
```

Note that the legacy `mark-viewed` answers HTTP 200 with a 404 body; assert what the endpoint
really does today, and do not "fix" its status without the Contract/BackwardsCompat process.

## Deferred broadcast (`ChatControllerTest::send_tells_the_friend_only_after_it_has_answered`)

```php
use function Illuminate\Support\defer;

Event::fake([MessageSendEvent::class]);
$alice = User::factory()->create();
$bob = User::factory()->create();
$this->actingAs($alice, 'api');

$chat = app(ChatService::class)->send(new Request(['text' => 'hi']), $bob->id, $alice->id);

Event::assertNotDispatched(MessageSendEvent::class);
defer()->invoke();
Event::assertDispatched(MessageSendEvent::class);
```

Assert the payload when it matters:
`Event::assertDispatched(MessageReadEvent::class, fn (MessageReadEvent $e): bool => (int) $e->messageId === $chat->id);`

## Push (`tests/Feature/Chat/EmojiTest.php`)

```php
protected function setUp(): void
{
    parent::setUp();
    Storage::fake('public');
    $this->push = new RecordingPush;
    $this->app->instance(PushNotificationService::class, $this->push);
}

// in the test, after the action (and defer()->invoke() if the push is deferred):
$this->assertCount(1, $this->push->to($friend));
$this->assertSame('...', $this->push->to($friend)[0]['body'] ?? null);
```

Read `RecordingPush::to()` and the service to see the real keys before asserting them.

## Uploads (`tests/Feature/Patent/ReactionFlowTest.php`)

```php
Storage::fake('public');
$file = UploadedFile::fake()->image('photo.jpg', 800, 600);   // needs -d extension=gd

$this->actingAs($alice, 'api')->post("/api/auth/chat/send/{$bob->id}", ['file' => $file]);
```

Also test a rejected upload: `UploadedFile::fake()->create('shell.php', 10, 'application/x-php')`
must answer 422 and store nothing.

## Contract test (`tests/Contract/ChatContractTest.php`)

```php
class ExampleContractTest extends ContractTestCase
{
    use RefreshDatabase;

    /** GET /api/auth/... matches the <name> contract. */
    #[Test]
    public function example_matches_contract(): void
    {
        $user = User::factory()->create();

        $response = $this->actingAs($user, 'api')->getJson('/api/auth/...');

        $response->assertOk();
        $this->assertMatchesContract($response->json(), 'example-name');
    }
}
```

Schema `tests/Contract/schemas/example-name.json`, grammar in `tests/Contract/README.md`:

```json
{
  "success": "boolean",
  "message": "string|null",
  "code": "integer",
  "data": { "items": { "__list__": { "id": "integer", "name": "string" } } }
}
```

## Policy matrix with a data provider

```php
public static function viewers(): array
{
    return [
        'sender may view' => ['sender', true],
        'receiver may view' => ['receiver', true],
        'stranger may not' => ['stranger', false],
    ];
}

#[Test]
#[DataProvider('viewers')]
public function chat_policy_view_matrix(string $who, bool $allowed): void
{
    // build sender, receiver, stranger and the chat, pick $actor by $who
    $this->assertSame($allowed, $actor->can('view', $chat));
}
```

Then one HTTP test per endpoint for one refused user.

## Query count

```php
[$alice, $bob, $carol] = User::factory()->count(3)->create();
$this->makeFriends($alice, $bob, $carol);
// ...several chats in each room...

$this->expectsDatabaseQueryCount(9);   // auth + list + eager loads; derived once, see comment

$this->actingAs($alice, 'api')->getJson('/api/auth/chat/list')->assertOk();
```

The count is checked at teardown and includes every query after the call, so put it just before
the request and do no database assertions after it in the same test. Add rows and re-run: if the
count changes, there is an N+1.

## A column prod may lack (`tests/Feature/Privacy/MediaDeletionTest.php`)

```php
Schema::table('chats', fn (Blueprint $table) => $table->dropColumn('thumbnail'));
DB::listen(fn ($query) => $this->queries[] = $query->sql);

$this->actingAs($a, 'api')->deleteJson("/api/auth/chat/delete/{$b->id}")->assertOk();

$this->assertSame([], array_values(array_filter($this->queries, fn ($sql) => str_contains($sql, 'thumbnail'))));
```

## Outbound HTTP

```php
Http::preventStrayRequests();
Http::fake(['eu.i.posthog.com/*' => Http::response([], 200)]);

// act

Http::assertSent(fn ($request) => str_contains($request->url(), '/capture/'));
```

Also fake the failure (`Http::response([], 500)`) and assert the request still succeeds: analytics
and push must never break a user's request.

## Review checklist

- Every changed decision (branch, rule, authorization, calculation) has a test that fails without it.
- Each test would catch a distinct bug; it is named after the result and the condition.
- Writes assert response, database, files and side effects; failure paths assert nothing changed.
- Fakes name their classes; no mocked Eloquent; time is frozen where dates matter.
- Each test passes alone and in the full run.
- Response shape touched: Contract schema and BackwardsCompat checked.
- Patent path touched: patent tests updated and green.

Source: Adapted from laravel/boost .ai/laravel/skill/testing-best-practices/rules (assertions, endpoint-tests, isolation, naming, test-data, security, review, performance) @ 1caa4f2 (MIT); changes: tailored to Reacti.

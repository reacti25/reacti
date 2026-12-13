# Eloquent and queries in Reacti

Read with the main `laravel-backend` skill. Examples use Reacti's models (`App\Models\Chat`,
`GroupMessage`, `User`, `Room`, `Friend`, `Group`, `GroupMember`).

## N+1: eager load what you iterate

A chat list that touches `$chat->sender->first_name` for 50 rows runs 51 queries unless the
relation is eager loaded. Eager load with a column list, and keep every key Eloquent needs to
match the relation (the related `id` plus the foreign key on the parent query):

```php
Chat::query()
    ->where('room_id', $room->id)
    ->with([
        'sender:id,first_name,last_name,avatar',
        'replyTo.sender:id,first_name,last_name,avatar',
    ])
    ->orderByDesc('id')
    ->limit(50)
    ->get();
```

`ChatService::send()` already loads `'room:id,user_one_id,user_two_id'` and `'replyTo.sender:...'`
this way; match it.

- Counts: `->withCount('emojis')` or a conditional count
  (`'deletions as hidden_count' => fn ($q) => $q->where('user_id', $userId)`), not `->emojis->count()`.
- Laravel 11 can limit eager-loaded rows natively: `->with(['messages' => fn ($q) => $q->latest()->limit(1)])`.
- One value from a has-many (latest message per chat): a correlated `addSelect` subquery is often
  cheaper than loading the relation.
- When children were loaded through the parent, `$parent->children->each->setRelation('parent', $parent)`
  avoids one lazy query per child.
- API Resources are where hidden N+1 lives: a Resource that reads `$this->sender` on every row needs
  the controller or service to have eager loaded it. Check the Resource when you add a field.
- The app does not enable `Model::preventLazyLoading()`. Prove the query count in a test instead
  (`$this->expectsDatabaseQueryCount(n)`, see the `laravel-testing` skill). Build the scenario with
  several rows so an N+1 shows up as a count that grows.

## Deterministic order and pagination

Without `ORDER BY` the row order is undefined and differs between SQLite and MariaDB. Every list
gets an explicit order with a unique tie-breaker:

```php
->orderByDesc('created_at')->orderByDesc('id')
```

Reacti's thread pagination is a cursor on message id (`limit` + `before`), see
`ChatService::conversation()` and `tests/Feature/Chat/ChatThreadPaginationTest.php`. Reuse it rather
than adding offset pagination to a chat thread.

## Big data sets

Commands and cleanups that walk many rows use `chunkById(500, ...)` (safe while deleting or
updating) or `lazyById()`, never `->get()` on a whole table. `cursor()` holds one query open and
cannot eager load.

## Transactions

Wrap writes that must land together:

```php
DB::transaction(function () use ($user) {
    FirebaseTokens::where('user_id', $user->id)->delete();
    $user->delete();
});

Helper::deleteFiles($media);   // after the commit, never inside it
```

- Keep the transaction short: no HTTP calls, no push, no broadcast, no file deletes inside it.
  If the transaction rolls back after a broadcast, clients were told about a message that does not
  exist.
- Read-then-write races (accept a friend request twice, join a group twice): lock the row with
  `->lockForUpdate()` inside the transaction, or rely on a unique index and catch the duplicate.
  Validation against current state does not prevent the race.
- Bulk `update()` / `delete()` on a query skip model events. That is fine unless an observer or
  event depends on them; check before switching from per-model saves.

## Mass assignment and casts

- Models declare `$fillable`. `Setting` still has `$guarded = []`; never feed request data to a
  model like that. `FirebaseTokens` was tightened for exactly this reason (see its docblock).
- Use `protected function casts(): array` (the style in `Chat.php`). A cast changes the JSON type the
  app receives (`'is_viewed' => 'boolean'` turns `1` into `true`), which is a response-shape
  change for the live app. Do not add or change a cast on a field an endpoint returns without the
  Contract and BackwardsCompat tests.

## Query-builder vs Eloquent

Prefer Eloquent and relations for app queries (casts, scopes, `$hidden` apply). `DB::table()` is
fine for pivot-like tables without a model (the `friends` inserts in `tests/TestCase.php`) and in
migrations. In migrations always use table names, never models: models change after the migration
ships.

## Strings

User names and messages are UTF-8 (Hebrew, emoji). Use `mb_strlen` / `Str::length`, `Str::lower`,
`Str::limit`, not byte-based `strlen` / `substr`, when measuring or cutting user text.

Source: Adapted from laravel/boost .ai/laravel/skill/laravel-best-practices/rules (db-performance.md, advanced-queries.md, eloquent.md, collections.md, architecture.md, security.blade.php) @ 1caa4f2 (MIT); changes: tailored to Reacti.

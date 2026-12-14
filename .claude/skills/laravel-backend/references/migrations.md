# Migrations that are safe on Reacti's live database

Read with the main `laravel-backend` skill. Prod and staging run a MySQL-family database (MariaDB 11
on CloudPanel, per `.github/workflows/migration-tests.yml`); tests run SQLite in memory. The deploy
workflow runs `php artisan migrate --force` on the server, and the **old App Store app keeps
calling the new server** for weeks. Every schema change must work with the code before it and the
code after it.

## Expand, then contract

Never change the schema and the code that depends on the change in a way that requires both to
land at the same instant.

| Goal | Deploy 1 (expand) | Later deploy (contract) |
|---|---|---|
| New required column | add it **nullable** (or with a default); code writes it, reads tolerate null; backfill in chunks | make it required once every row has it |
| Rename a column | add the new column; write both, read new with fallback; backfill | drop the old column after no code (and no live app path) reads it |
| Drop a column | stop reading and writing it, ship, confirm on staging | drop it in a later release |
| New unique index | clean duplicates first (command, report-only by default) | add the index |

A drop or rename in the same deploy as the code change is not allowed: if the deploy half-fails or
is rolled back, the old code meets the new schema.

## Do not assume prod has the column

Prod's schema has drifted from the migrations before. On 2026-10-15 a delete failed on prod with
MySQL "Unknown column 'thumbnail'" while every SQLite test passed (SQLite reads an unknown
double-quoted column as a string). Therefore:

- New migrations are idempotent and guard with `Schema::hasColumn` / `Schema::hasTable`, the house
  pattern (`2026_12_10_000000_add_media_offset_ms_to_messages.php`):

  ```php
  public function up(): void
  {
      foreach (['chats', 'group_messages'] as $table) {
          if (! Schema::hasColumn($table, 'media_offset_ms')) {
              Schema::table($table, fn (Blueprint $t) => $t->integer('media_offset_ms')->nullable());
          }
      }
  }
  ```

  "A half-run deploy must not break the next one."
- Code that reads a column added recently, or one prod might lack, either guards the read or is
  tested the way `tests/Feature/Privacy/MediaDeletionTest.php` does: drop the column in the test,
  record every query with `DB::listen`, and assert none names it.
- If you are unsure what prod has, say so and ask; do not connect to the prod server to look.

## Writing the migration

- Generate with `php artisan make:migration add_x_to_chats_table` so the timestamp is right.
- A docblock on the anonymous class says what the column means, which values are valid, and why
  it is nullable (copy the `media_offset_ms` migration's docblock style).
- Use table names, never Eloquent models, inside migrations.
- When modifying a column with `->change()`, restate every attribute it had (nullable, default,
  length); Laravel 11 drops attributes you leave out.
- Foreign keys: `foreignId('user_id')->constrained()->cascadeOnDelete()` only when the cascade is
  the real product rule. Deleting a user must also remove media files, which a DB cascade cannot do;
  that belongs in the service (`ProfileService`).
- Indexes for real query patterns (`where room_id = ? order by id desc` wants `(room_id, id)`),
  not one per column. Check what a foreign key already indexed.
- `down()` must really reverse `up()` and also be guarded (`if (Schema::hasColumn(...))`).
  `migration-tests.yml` rolls back the migrations new to your PR on MariaDB and re-applies them;
  a missing `down()` fails it. If a reversal would destroy data, say so in the docblock.
- Large backfills go in an artisan command (chunked with `chunkById`, restartable, report-only by
  default), not inside the migration, so the deploy does not hold a table lock.
- A shipped migration is immutable. Fix forward with a new migration.

## Testing a migration

- The normal suite (`RefreshDatabase`) proves it applies on SQLite.
- `migration-tests.yml` proves up, down and up again on MariaDB on the PR.
- For a column the code depends on, add a Feature test for the endpoint that uses it, and for a
  column prod may lack, the `DB::listen` pattern above.
- Seeders (`database/seeders`) must still run; `migration-tests.yml` runs them all.

## Rollout

Migrations run on staging first (the staging deploy from develop). Achia confirms on a named
staging build before the prod deploy. Never run `migrate`, `migrate:rollback`, `db:wipe` or a
seeder against prod yourself.

Source: Adapted from laravel/boost .ai/laravel/skill/laravel-best-practices/rules/migrations.blade.php and .ai/laravel/11/core.blade.php @ 1caa4f2 (MIT); changes: tailored to Reacti.

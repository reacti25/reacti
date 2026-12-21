<?php

/*
|--------------------------------------------------------------------------
| Scheduled commands
|--------------------------------------------------------------------------
|
| Run by the server's scheduler process (`php artisan schedule:work` under
| supervisor, or a `schedule:run` cron). Without one, nothing here runs and
| the app still works: one-time media is also swept whenever someone opens
| their chat list.
|
| Deliberately NOT scheduled:
| - media:prune-orphans: deletes only with --force; that switch is Achia's call.
| - chat:prune-stale-staging: staging only, run by .github/workflows/staging-prune.yml.
|
*/

use App\Services\FirebaseTokenService;
use Illuminate\Support\Facades\Schedule;

// Erase one-time photos and videos whose window or time limit has passed,
// including in chats nobody opens again. Safe to repeat: it only touches
// exchanges that are already past their time.
Schedule::command('chat:prune-one-time')->hourly()->withoutOverlapping();

// Forget push tokens of phones that have not opened Reacti for 60 days.
Schedule::call(fn () => FirebaseTokenService::pruneStale())->daily()->name('push:prune-stale-tokens');

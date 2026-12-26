<?php

namespace Tests\Unit;

use Illuminate\Console\Scheduling\Schedule;
use PHPUnit\Framework\Attributes\Test;
use Tests\TestCase;

/**
 * Pins what the scheduler and the deploy workflows must and must not do.
 *
 * 1. One-time media is erased hourly by the scheduler, not only when someone
 *    happens to open their chat list.
 * 2. The deploy workflows never run `cache:clear`: the cache holds the JWT
 *    logout blacklist and the wrong-code counters, so clearing it made
 *    logged-out tokens valid again.
 * 3. The staging deploy writes every Google / Apple sign-in setting: the
 *    server answers 404 for a provider whose app ids are missing.
 */
class ScheduleAndDeployCacheTest extends TestCase
{
    #[Test]
    public function one_time_media_cleanup_is_scheduled_hourly(): void
    {
        $events = collect(app(Schedule::class)->events())
            ->filter(fn ($e) => str_contains($e->command ?? '', 'chat:prune-one-time'));

        $this->assertCount(1, $events);
        $this->assertSame('0 * * * *', $events->first()->expression);
    }

    #[Test]
    public function staging_only_prune_is_never_scheduled(): void
    {
        $commands = collect(app(Schedule::class)->events())->map(fn ($e) => $e->command ?? '');

        $this->assertFalse($commands->contains(fn ($c) => str_contains($c, 'chat:prune-stale-staging')));
        $this->assertFalse($commands->contains(fn ($c) => str_contains($c, 'media:prune-orphans')));
    }

    #[Test]
    public function deploy_workflows_do_not_clear_the_cache(): void
    {
        foreach (['backend-deploy.yml', 'staging-deploy.yml'] as $workflow) {
            $lines = file(base_path("../.github/workflows/$workflow"));
            $runs = array_filter($lines, fn ($l) => preg_match('/^\s*php artisan cache:clear\b/', $l));

            $this->assertSame([], array_values($runs), "$workflow must not run cache:clear");
        }
    }

    #[Test]
    public function staging_deploy_writes_every_social_sign_in_setting(): void
    {
        $workflow = file_get_contents(base_path('../.github/workflows/staging-deploy.yml'));

        foreach (['GOOGLE_CLIENT_IDS', 'APPLE_CLIENT_IDS', 'APPLE_TEAM_ID', 'APPLE_KEY_ID', 'APPLE_PRIVATE_KEY'] as $key) {
            $this->assertStringContainsString("\"$key=\${{$key}}\"", $workflow);
        }
    }
}

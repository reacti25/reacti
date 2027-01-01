<?php

namespace Tests\Feature\Ops;

use PHPUnit\Framework\Attributes\Test;
use PHPUnit\Framework\TestCase;

/**
 * The AWS env contract (`.env.aws.example`, AWS move step 1: server only)
 * must not drift from the code or from the compose stack that stands in for
 * the AWS hosts. Pure file checks, no application boot.
 */
class EnvContractTest extends TestCase
{
    private const CONTRACT = __DIR__.'/../../../.env.aws.example';

    private const COMPOSE = __DIR__.'/../../../../infra/compose.aws.yaml';

    /** Names that hold credentials; the contract must mark each one `# secret`. */
    private const SECRET_SUFFIX = '/(_KEY|_SECRET|PASSWORD|_TOKEN|_DSN|_CREDENTIALS|_SALT)$/';

    /** Names that are public even though the suffix says otherwise. */
    private const PUBLIC_DESPITE_SUFFIX = ['REVERB_APP_KEY'];

    /** A name nothing reads is a setting that silently does nothing on the servers. */
    #[Test]
    public function every_contract_variable_is_read_by_the_code(): void
    {
        $unread = array_diff(array_keys($this->contract()), $this->namesReadByCode());

        $this->assertSame([], array_values($unread), 'In .env.aws.example but no env() reads it: drop it or wire it.');
    }

    /** The stack CI tests must run on the contract's variables only, or it proves a different setup. */
    #[Test]
    public function the_compose_stack_sets_nothing_outside_the_contract(): void
    {
        $unknown = array_diff($this->composeNames(), array_keys($this->contract()));

        $this->assertSame([], array_values($unknown), 'infra/compose.aws.yaml sets a variable the contract does not list.');
    }

    /** The `# secret` marker decides what is stored encrypted in Parameter Store. */
    #[Test]
    public function credentials_are_marked_secret_and_only_credentials_are(): void
    {
        foreach ($this->contract() as $name => $secret) {
            $looksSecret = preg_match(self::SECRET_SUFFIX, $name) === 1
                && ! in_array($name, self::PUBLIC_DESPITE_SUFFIX, true);

            $this->assertSame($looksSecret, $secret, "$name: `# secret` marker does not match the name.");
        }
    }

    /**
     * Step 1 keeps the database and the media on Hostinger: the switches a
     * server behind a load balancer needs are there, and nothing that would
     * point media at a bucket (a later step) or bring a static key is.
     */
    #[Test]
    public function the_server_switches_are_present_and_bucket_and_static_keys_are_not(): void
    {
        $names = array_keys($this->contract());

        foreach (['TRUSTED_PROXIES', 'SERVED_BY', 'APP_MAINTENANCE_DRIVER', 'BROADCAST_CONNECTION',
            'QUEUE_CONNECTION', 'SESSION_DRIVER', 'CACHE_STORE'] as $required) {
            $this->assertContains($required, $names);
        }
        foreach (['MEDIA_DISK', 'AWS_BUCKET', 'AWS_URL', 'AWS_ACCESS_KEY_ID', 'AWS_SECRET_ACCESS_KEY',
            'MYSQL_ATTR_SSL_CA', 'REDIS_HOST', 'CACHE_DRIVER', 'BROADCAST_DRIVER'] as $banned) {
            $this->assertNotContains($banned, $names,
                "$banned has no place in step 1 (media and database stay on Hostinger / instance role / no Redis / dead Laravel 10 key).");
        }
    }

    /**
     * The contract file as a map.
     *
     * @return array<string, bool> name => marked secret
     */
    private function contract(): array
    {
        $out = [];
        foreach (file(self::CONTRACT, FILE_IGNORE_NEW_LINES) as $line) {
            if (preg_match('/^([A-Z0-9_]+)=(.*)$/', $line, $m)) {
                $out[$m[1]] = str_contains($m[2], '# secret');
            }
        }
        $this->assertNotEmpty($out);

        return $out;
    }

    /**
     * Every name an `env()` call reads at runtime, plus the `${NAME}` values
     * the image's shell scripts under `docker/` read before PHP starts.
     *
     * Laravel 11 merges the framework's own config files under the ones this
     * repo publishes, and the Firebase package config is not published at
     * all, so both are read from vendor: the database, cache, queue, log and
     * Firebase names exist only there.
     *
     * @return list<string>
     */
    private function namesReadByCode(): array
    {
        $root = realpath(__DIR__.'/../../..');
        $files = array_merge(
            glob("$root/config/*.php"),
            glob("$root/vendor/laravel/framework/config/*.php"),
            ["$root/vendor/kreait/laravel-firebase/config/firebase.php"],
            glob("$root/routes/*.php"),
            ["$root/bootstrap/app.php"],
            iterator_to_array($this->phpFilesUnder("$root/app"), false),
        );
        $names = [];
        foreach ($files as $file) {
            preg_match_all('/env\(\s*[\'"]([A-Z0-9_]+)[\'"]/', file_get_contents($file), $m);
            array_push($names, ...$m[1]);
        }
        // The image's own shell scripts read settings too (the start check).
        foreach (array_merge(glob("$root/docker/bin/*"), glob("$root/docker/entrypoint.d/*")) as $script) {
            preg_match_all('/\$\{([A-Z][A-Z0-9_]*)/', file_get_contents($script), $m);
            array_push($names, ...$m[1]);
        }

        return array_values(array_unique($names));
    }

    /**
     * The variable names in the compose file's shared `x-app-env` block.
     *
     * @return list<string>
     */
    private function composeNames(): array
    {
        $lines = file(self::COMPOSE, FILE_IGNORE_NEW_LINES);
        $names = [];
        $inBlock = false;
        foreach ($lines as $line) {
            if (str_starts_with($line, 'x-app-env:')) {
                $inBlock = true;

                continue;
            }
            if ($inBlock && ! str_starts_with($line, '  ')) {
                break;
            }
            if ($inBlock && preg_match('/^  ([A-Z0-9_]+):/', $line, $m)) {
                $names[] = $m[1];
            }
        }
        $this->assertNotEmpty($names, 'x-app-env block not found in compose.aws.yaml');

        return $names;
    }

    /**
     * Every PHP file below a directory, at any depth.
     *
     * @return \Generator<string>
     */
    private function phpFilesUnder(string $dir): \Generator
    {
        $it = new \RecursiveIteratorIterator(new \RecursiveDirectoryIterator($dir, \FilesystemIterator::SKIP_DOTS));
        foreach ($it as $file) {
            if ($file->getExtension() === 'php') {
                yield $file->getPathname();
            }
        }
    }
}

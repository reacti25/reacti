<?php

namespace Tests\Unit;

use PDO;
use PHPUnit\Framework\Attributes\Test;
use Tests\TestCase;

/**
 * Pins config/database.php: the two database speed switches for a server far
 * from its database (AWS) are off unless set, so every other server keeps the
 * framework's MySQL settings, and each switch turns on its own PDO option.
 */
class DatabaseConfigTest extends TestCase
{
    /** The two switches, and the PDO option each one turns on. */
    private const SWITCHES = [
        'DB_EMULATE_PREPARES' => PDO::ATTR_EMULATE_PREPARES,
        'DB_PERSISTENT' => PDO::ATTR_PERSISTENT,
    ];

    /** The environment as it was before the test, to put back afterwards. */
    private array $environmentBefore = [];

    /** Remember the environment, which these tests change. */
    protected function setUp(): void
    {
        parent::setUp();

        $this->environmentBefore = [$_SERVER, $_ENV];
    }

    /** Put the environment back. */
    protected function tearDown(): void
    {
        [$_SERVER, $_ENV] = $this->environmentBefore;

        parent::tearDown();
    }

    /** Hostinger sets neither switch: its MySQL settings must stay exactly the framework's. */
    #[Test]
    public function mysql_is_the_framework_default_when_no_switch_is_set(): void
    {
        $framework = require base_path('vendor/laravel/framework/config/database.php');

        $this->assertSame($framework['connections']['mysql'], config('database.connections.mysql'));
        $this->assertSame([], $this->mysqlOptionsWith([]));
    }

    /** Each switch turns on its own PDO option, as a real true, and nothing else. */
    #[Test]
    public function each_switch_turns_on_its_own_pdo_option(): void
    {
        foreach (self::SWITCHES as $name => $option) {
            $this->assertSame([$option => true], $this->mysqlOptionsWith([$name => 'true']), $name);
        }
    }

    /** PDO would read the text "false" as on for a persistent connection: an off value must leave the option out. */
    #[Test]
    public function an_off_value_leaves_the_option_out(): void
    {
        foreach (['false', '"false"', '0', 'off', ''] as $off) {
            $this->assertSame([], $this->mysqlOptionsWith(array_fill_keys(array_keys(self::SWITCHES), $off)), "value [$off]");
        }
    }

    /**
     * Read the config file the way a server boot does and return the MySQL
     * PDO options (the TLS option is unset in tests, so it is never in them).
     *
     * @param  array<string, string>  $environment  Values for the switches; a name left out is unset.
     * @return array<int, mixed>
     */
    private function mysqlOptionsWith(array $environment): array
    {
        foreach (array_keys(self::SWITCHES) as $name) {
            unset($_SERVER[$name], $_ENV[$name]);
        }
        // env() looks in $_SERVER first, so one source is enough.
        $_SERVER = $environment + $_SERVER;

        return (require config_path('database.php'))['connections']['mysql']['options'];
    }
}

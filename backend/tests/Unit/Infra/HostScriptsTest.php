<?php

/**
 * Static checks for the scripts an AWS server runs: the host boot script,
 * the start check and the image's role launcher.
 *
 * Their behaviour is tested by infra/scripts/test_host_boot.sh; this file
 * pins the safety rules a later edit could quietly drop, and the wiring
 * between the image, the scripts and the CloudFormation template.
 */

namespace Tests\Unit\Infra;

use PHPUnit\Framework\Attributes\Test;
use PHPUnit\Framework\TestCase;

/**
 * Pins the safety rules and the wiring of the AWS host scripts.
 */
class HostScriptsTest extends TestCase
{
    private const BACKEND = __DIR__.'/../../../';

    private const BOOT = 'docker/host/boot.sh';

    private const START_CHECK = 'docker/entrypoint.d/5-reacti-require-file.sh';

    private const LAUNCHER = 'docker/bin/reacti';

    /** A failed step must stop the boot, and no file it writes may be readable by others. */
    #[Test]
    public function the_boot_script_stops_on_the_first_error_and_writes_private_files(): void
    {
        $lines = self::codeLines(self::BOOT);

        $this->assertContains('set -euo pipefail', $lines);
        $this->assertContains('umask 077', $lines);
    }

    /** Command tracing would print every setting the boot script reads into the server log. */
    #[Test]
    public function no_script_traces_its_commands(): void
    {
        foreach ([self::BOOT, self::START_CHECK, self::LAUNCHER] as $script) {
            $this->assertSame(0, preg_match('/^\s*set\s+(-[a-wyz]*x|-o\s+xtrace)/mi', self::read($script)), $script);
        }
    }

    /** The links to Hostinger trust only the pinned host key: no scan, no trust on first use, no switch-off. */
    #[Test]
    public function no_script_weakens_the_host_key_check(): void
    {
        foreach ([self::BOOT, self::START_CHECK, self::LAUNCHER] as $script) {
            foreach (['StrictHostKeyChecking=no', 'accept-new', 'ssh-keyscan'] as $forbidden) {
                $this->assertStringNotContainsStringIgnoringCase($forbidden, self::read($script), "$script: $forbidden");
            }
        }
        // Once for the database link and once for the files link.
        $this->assertSame(2, substr_count(implode("\n", self::codeLines(self::BOOT)), 'StrictHostKeyChecking=yes'));
    }

    /** The server copies the host scripts out of the image, and every role runs the start check. */
    #[Test]
    public function the_image_ships_the_host_scripts_and_every_role_runs_the_start_check(): void
    {
        $dockerfile = self::codeLines('Dockerfile');

        $this->assertContains('COPY --chmod=755 docker/host /opt/reacti-host', $dockerfile);
        $this->assertContains('COPY docker/entrypoint.d/ /etc/entrypoint.d/', $dockerfile);
        $this->assertContains('sh /etc/entrypoint.d/'.basename(self::START_CHECK), self::codeLines(self::LAUNCHER));
        $this->assertFileExists(self::BACKEND.self::START_CHECK);
    }

    /** Host values become parts of a command line, so each is checked for a plain shape before any unit is written. */
    #[Test]
    public function the_boot_script_checks_every_host_value_before_it_uses_one(): void
    {
        $boot = self::codeLines(self::BOOT);
        $checked = preg_filter('/^check_host_value (\S+) .*$/', '$1', $boot);

        $this->assertSame(
            ['hostinger-host', 'hostinger-port', 'hostinger-user', 'uploads-path', 'one-time-path'],
            array_values($checked),
        );
        $this->assertLessThan(array_search('start_db_link', $boot, true), array_search('write_host_files', $boot, true));
    }

    /** The server role is for the host alone: the container user is refused the metadata address before a container starts. */
    #[Test]
    public function the_boot_script_keeps_the_container_user_away_from_the_server_metadata(): void
    {
        $boot = self::codeLines(self::BOOT);

        $this->assertContains(
            'ExecStart=/usr/sbin/iptables -w -A OUTPUT -d 169.254.169.254 -m owner --uid-owner 33 -j REJECT',
            $boot,
        );
        $this->assertLessThan(array_search('start_db_link', $boot, true), array_search('guard_metadata', $boot, true));
    }

    /** The template and the script are edited apart, so the call and the arguments it expects are pinned together. */
    #[Test]
    public function the_template_calls_the_boot_script_with_the_arguments_it_expects(): void
    {
        $boot = self::codeLines(self::BOOT);
        $template = file_get_contents(self::BACKEND.'../infra/aws/step1-server.template.json');
        preg_match_all('/"(exec \/opt\/reacti-host\/boot\.sh [^\n]*)",\n/', $template, $calls);

        $this->assertContains('[ "$#" -eq 4 ] || { echo "usage: boot.sh <api|live> <env> <image> <region>" >&2; exit 64; }', $boot);
        $this->assertContains('ROLE="$1" ENV_NAME="$2" IMAGE="$3" REGION="$4"', $boot);
        $this->assertSame([
            'exec /opt/reacti-host/boot.sh api \"$ENV_NAME\" \"$IMAGE\" \"$REGION\"',
            'exec /opt/reacti-host/boot.sh live \"$ENV_NAME\" \"$IMAGE\" \"$REGION\"',
        ], $calls[1]);
    }

    /**
     * The file's lines with comments left out, each trimmed.
     *
     * @param  string  $path  Path under backend/.
     * @return list<string>
     */
    private static function codeLines(string $path): array
    {
        $lines = array_map('trim', explode("\n", self::read($path)));

        return array_values(array_filter($lines, fn (string $line): bool => $line !== '' && $line[0] !== '#'));
    }

    /**
     * The file's text with Windows line endings removed.
     *
     * @param  string  $path  Path under backend/.
     */
    private static function read(string $path): string
    {
        return str_replace("\r", '', file_get_contents(self::BACKEND.$path));
    }
}

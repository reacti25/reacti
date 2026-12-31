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

    private const MEDIA_LINKS = 'docker/entrypoint.d/4-reacti-media-links.sh';

    private const START_CHECK = 'docker/entrypoint.d/5-reacti-require-file.sh';

    private const APP_LINKS = 'docker/entrypoint.d/6-reacti-app-links.sh';

    private const LAUNCHER = 'docker/bin/reacti';

    private const SCRIPTS = [self::BOOT, self::MEDIA_LINKS, self::START_CHECK, self::LAUNCHER];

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
        foreach (self::SCRIPTS as $script) {
            $this->assertSame(0, preg_match('/^\s*set\s+(-[a-wyz]*x|-o\s+xtrace)/mi', self::read($script)), $script);
        }
    }

    /** The links to Hostinger trust only the pinned host key: no scan, no trust on first use, no switch-off. */
    #[Test]
    public function no_script_weakens_the_host_key_check(): void
    {
        foreach (self::SCRIPTS as $script) {
            foreach (['StrictHostKeyChecking=no', 'accept-new', 'ssh-keyscan'] as $forbidden) {
                $this->assertStringNotContainsStringIgnoringCase($forbidden, self::read($script), "$script: $forbidden");
            }
        }
        // Once for the database link and once for the files link.
        $this->assertSame(2, substr_count(implode("\n", self::codeLines(self::BOOT)), 'StrictHostKeyChecking=yes'));
    }

    /** Amazon Linux 2023 has no sshfs package, so the files link runs sshfs in a container from the app image. */
    #[Test]
    public function the_files_link_runs_sshfs_in_a_container_that_may_mount_and_shares_the_mount_with_the_host(): void
    {
        $boot = self::codeLines(self::BOOT);
        $starts = array_values(preg_grep('/^ExecStart=\/usr\/bin\/docker run /', $boot));

        $this->assertCount(1, $starts);
        $this->assertStringStartsWith('ExecStart=/usr/bin/docker run --rm --name reacti-files-$name ', $starts[0]);
        foreach ([
            ' --cap-add SYS_ADMIN ',
            ' --device /dev/fuse ',
            ' --entrypoint sshfs ',
            ' -v $MOUNTS:$MOUNTS:rshared ',
            ' -v $CONF/files-link.key:/run/reacti/files-link.key:ro ',
            ' -v $CONF/known_hosts:/run/reacti/known_hosts:ro ',
            ' $IMAGE -f $LINK_USER@$LINK_HOST:$remote $MOUNTS/$name -o ',
            'StrictHostKeyChecking=yes,UserKnownHostsFile=/run/reacti/known_hosts,',
            'allow_other,uid=33,gid=33',
        ] as $part) {
            $this->assertStringContainsString($part, $starts[0]);
        }
        foreach (['--privileged', 'db-link.key', 'app.env'] as $forbidden) {
            $this->assertStringNotContainsString($forbidden, $starts[0]);
        }
        // The host has no sshfs of its own and the boot script installs nothing.
        $this->assertSame([], preg_grep('/\/usr\/bin\/sshfs|fuse-sshfs|\b(dnf|yum|apt-get) /', $boot));
    }

    /** A link container that died leaves a dead mount, which only a lazy unmount clears. */
    #[Test]
    public function the_files_link_clears_the_old_container_and_the_dead_mount_around_every_start(): void
    {
        $boot = self::codeLines(self::BOOT);
        $unit = array_slice($boot, array_search('start_unit "reacti-files-$name" <<UNIT', $boot, true));
        $unit = array_slice($unit, 0, array_search('UNIT', $unit, true));

        $this->assertSame([
            'ExecStartPre=-/usr/bin/docker rm -f reacti-files-$name',
            'ExecStartPre=-/usr/bin/umount -l $MOUNTS/$name',
            'ExecStart=/usr/bin/docker run',
            'ExecStopPost=-/usr/bin/umount -l $MOUNTS/$name',
            'Restart=always',
            'RestartSec=10',
        ], array_values(preg_filter(
            ['/^(ExecStart=\/usr\/bin\/docker run) .*$/', '/^((Exec|Restart).*)$/'],
            ['$1', '$1'],
            $unit,
        )));
    }

    /** While a link is down the app must get "permission denied" on the bare folder, so the folders stay root's. */
    #[Test]
    public function the_boot_script_never_hands_the_mount_folders_to_the_container_user(): void
    {
        $boot = self::codeLines(self::BOOT);

        $this->assertSame([], preg_grep('/\bchown\b/', $boot));
        $this->assertSame(
            ['chmod 755 "$MOUNTS"', 'chmod 755 "$MOUNTS/$name"'],
            array_values(preg_grep('/\bchmod\b.*\$MOUNTS/', $boot)),
        );
    }

    /** A container given a mounted folder directly keeps the dead mount after the link restarts; the folder above does not. */
    #[Test]
    public function app_containers_get_the_folder_above_the_mounts_as_rslave_and_never_a_mount_itself(): void
    {
        $boot = self::codeLines(self::BOOT);

        $this->assertContains('-e REACTI_MEDIA_ROOT=/srv/reacti -v "$MOUNTS:/srv/reacti:rslave" \\', $boot);
        $this->assertSame([], preg_grep('/-v\s+"?\$MOUNTS\/|:\/var\/www\/html/', $boot));
    }

    /** The image carries sshfs for the files link, and links the two media paths before the start check looks for them. */
    #[Test]
    public function the_image_carries_sshfs_and_links_the_media_paths_before_the_start_check(): void
    {
        $links = self::codeLines(self::MEDIA_LINKS);
        $hooks = array_map('basename', glob(self::BACKEND.'docker/entrypoint.d/*.sh'));
        natsort($hooks);

        $this->assertContains('&& apt-get install -y --no-install-recommends sshfs \\', self::codeLines('Dockerfile'));
        $this->assertSame([basename(self::MEDIA_LINKS), basename(self::START_CHECK), basename(self::APP_LINKS)], array_values($hooks));
        // Unset, as on Hostinger and in CI, the whole script is skipped.
        $this->assertSame('if [ -n "${REACTI_MEDIA_ROOT:-}" ]; then', $links[0]);
        $this->assertSame('fi', end($links));
        $this->assertContains('for reacti_link in public/uploads:uploads storage/app/private/one-time:one-time; do', $links);
        // Nothing but an empty folder may give way to a link.
        $this->assertSame([], preg_grep('/\brm\b/', $links));
    }

    /** A staging server serves the staging app's link files; any other server keeps the live app's. */
    #[Test]
    public function a_staging_container_serves_the_staging_app_link_files(): void
    {
        $links = self::codeLines(self::APP_LINKS);

        // Anything but staging, as in production, skips the whole script.
        $this->assertSame('if [ "${APP_ENV:-}" = staging ]; then', $links[0]);
        $this->assertSame('fi', end($links));
        $this->assertContains('for reacti_file in apple-app-site-association assetlinks.json; do', $links);
        $this->assertContains('cp "$reacti_file.staging" "$reacti_file" || {', $links);
        foreach (['apple-app-site-association', 'assetlinks.json'] as $file) {
            $this->assertStringContainsString('com.reacti.app.staging"', file_get_contents(self::BACKEND."public/.well-known/$file.staging"));
            $this->assertStringNotContainsString('.staging', file_get_contents(self::BACKEND."public/.well-known/$file"));
        }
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

    /** Two servers on one database must not both run the schedule: the standby switch sits in front of schedule:work. */
    #[Test]
    public function the_scheduler_role_idles_instead_of_running_the_schedule_when_switched_off(): void
    {
        $launcher = self::codeLines(self::LAUNCHER);
        $role = array_slice($launcher, array_search('scheduler)', $launcher, true) + 1, 5);

        $this->assertSame([
            'if [ "${REACTI_SCHEDULER:-on}" = off ]; then',
            'echo "scheduler off (REACTI_SCHEDULER=off): another server runs the schedule"',
            'exec sleep infinity',
            'fi',
            'exec php artisan schedule:work ;;',
        ], $role);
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

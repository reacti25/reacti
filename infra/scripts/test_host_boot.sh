#!/usr/bin/env bash
# Test of the AWS host start-up script, the media links and the start check,
# with no AWS and no Docker: stand-in `aws`, `docker`, `systemctl` and `dnf`
# programs on PATH write down how they were called, and boot.sh writes under a
# temp folder (REACTI_HOST_ROOT) instead of the real /etc and /srv. There is
# no stand-in `sshfs` on purpose: the host must never call one of its own.
#
#   bash infra/scripts/test_host_boot.sh      exit 0 = every check passed
#
# Run by .github/workflows/aws-stack-ci.yml and by hand (Git Bash works).
# Every value below is a made-up marker word, never a real key or host.

set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
BOOT="$HERE/../../backend/docker/host/boot.sh"
CHECK="$HERE/../../backend/docker/entrypoint.d/5-reacti-require-file.sh"
LINKS="$HERE/../../backend/docker/entrypoint.d/4-reacti-media-links.sh"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
R="$TMP/root"
export STUB_LOG="$TMP/calls.log" STUB_APP_ROWS="$TMP/app-rows.txt"

# Stop with a message: fail <what went wrong>.
fail() {
    echo "FAIL: $*" >&2
    exit 1
}
# has <file> <text>: the file holds that exact text somewhere.
has() { grep -qF -- "$2" "$1" || fail "$1 should contain: $2"; }
# hasnt <file> <text>: the file does not hold that text anywhere.
hasnt() { ! grep -qF -- "$2" "$1" || fail "$1 should not contain: $2"; }
# has_line <file> <text>: the file holds that text as one whole line.
has_line() { grep -qxF -- "$2" "$1" || fail "$1 should have the line: $2"; }

# Stand-in programs. Each one appends "<program> <arguments>" to the call log.
mkdir "$TMP/bin"
for tool in docker systemctl dnf; do
    printf '#!/bin/sh\necho "%s $*" >>"$STUB_LOG"\n' "$tool" >"$TMP/bin/$tool"
done
# aws also answers like Parameter Store would (text output). A STUB_LINK_*
# variable replaces one host value, for the bad-value checks below.
cat >"$TMP/bin/aws" <<'STUB'
#!/bin/sh
echo "aws $*" >>"$STUB_LOG"
case "$*" in
  *get-parameters-by-path*) cat "$STUB_APP_ROWS" ;;
  *host/db-link-key*) printf 'marker-db-link\nmarker-db-link-line-two\n' ;;
  *host/files-link-key*) echo marker-files-link ;;
  *host/hostinger-host-key*) echo 'files.example.test ssh-ed25519 marker-pinned-host' ;;
  *host/hostinger-host*) echo "${STUB_LINK_HOST:-files.example.test}" ;;
  *host/hostinger-port*) echo "${STUB_LINK_PORT:-2222}" ;;
  *host/hostinger-user*) echo "${STUB_LINK_USER:-siteuser}" ;;
  *host/uploads-path*) echo "${STUB_UPLOADS_PATH:-/home/siteuser/uploads}" ;;
  *host/one-time-path*) echo "${STUB_ONE_TIME_PATH:-/home/siteuser/one-time}" ;;
  *) exit 1 ;;
esac
STUB
chmod +x "$TMP/bin/"*

# app_rows <line>...: what Parameter Store returns for the app folder.
app_rows() { printf '%s\n' "$@" >"$STUB_APP_ROWS"; }
GOOD_ROWS=(
    $'/reacti/test/app/APP_ENV\tstaging'
    $'/reacti/test/app/REACTI_REQUIRE_FILE\t/var/www/html/public/uploads/.reacti-connected'
    $'/reacti/test/app/SAMPLE_VALUE\tmarker app value = with spaces'
)

# boot <role>: run boot.sh against a fresh temp root and an empty call log.
boot() {
    rm -rf "$R"
    : >"$STUB_LOG"
    REACTI_HOST_ROOT="$R" PATH="$TMP/bin:$PATH" bash "$BOOT" "$1" test example.test/reacti:1 eu-west-2
}

# App containers get the folder above the two mountpoints as "rslave", never a
# mountpoint itself, so they see the files again after the files link restarts.
MEDIA="-e REACTI_MEDIA_ROOT=/srv/reacti -v $R/srv/reacti:/srv/reacti:rslave"
RUN="--network host --restart unless-stopped --env-file $R/etc/reacti/app.env $MEDIA"

# ---- api role: one web container, logs left to docker -------------------------
app_rows "${GOOD_ROWS[@]}"
(unset REACTI_LOG_GROUP && boot api)

# The settings file holds the app values and nothing else.
printf '%s\n' 'APP_ENV=staging' \
    'REACTI_REQUIRE_FILE=/var/www/html/public/uploads/.reacti-connected' \
    'SAMPLE_VALUE=marker app value = with spaces' >"$TMP/expected.env"
diff "$TMP/expected.env" "$R/etc/reacti/app.env" || fail "app.env is not exactly the app settings"

# Root-only files. Windows filesystems keep no modes, so only a real one is judged.
: >"$TMP/probe" && chmod 600 "$TMP/probe"
if [ "$(stat -c %a "$TMP/probe")" = 600 ]; then
    for f in app.env db-link.key files-link.key; do
        [ "$(stat -c %a "$R/etc/reacti/$f")" = 600 ] || fail "$f must be mode 600"
    done
    # The media folders stay root's, mode 755: the container user can pass
    # through but cannot save onto this server's disk while a link is down.
    for d in "" /uploads /one-time; do
        [ "$(stat -c %a "$R/srv/reacti$d")" = 755 ] || fail "srv/reacti$d must be mode 755"
    done
else
    echo "note: this filesystem keeps no file modes; the mode 600 and 755 checks run on Linux only"
fi

# Host material lands in host files and never in an app container's arguments.
has_line "$R/etc/reacti/known_hosts" 'files.example.test ssh-ed25519 marker-pinned-host'
has_line "$R/etc/reacti/db-link.key" 'marker-db-link-line-two'
has_line "$R/etc/reacti/files-link.key" 'marker-files-link'
grep '^docker ' "$STUB_LOG" >"$TMP/docker.log"
for secret in marker-db-link marker-files-link marker-pinned-host siteuser db-link.key files-link.key; do
    hasnt "$TMP/docker.log" "$secret"
done
# App values reach docker only through the file, never on a command line.
hasnt "$STUB_LOG" 'marker app value'

has_line "$STUB_LOG" "docker run -d --name reacti-web $RUN example.test/reacti:1"
hasnt "$TMP/docker.log" 'srv/reacti/'
[ "$(grep -c '^docker run ' "$STUB_LOG")" = 1 ] || fail "api must start exactly one container"
hasnt "$STUB_LOG" 'awslogs'
hasnt "$STUB_LOG" 'dnf '

# Settings are read decrypted, from this environment's two folders only.
has "$STUB_LOG" 'get-parameters-by-path --region eu-west-2 --path /reacti/test/app --with-decryption'
[ "$(grep -c '^aws ' "$STUB_LOG")" = "$(grep -c '^aws .*--region eu-west-2 .*/reacti/test/\(app\|host/\).*--with-decryption' "$STUB_LOG")" ] ||
    fail "an aws call left the two settings folders or skipped decryption"

# Database link unit: a pinned-host-key forward that restarts for ever.
UNIT="$R/etc/systemd/system/reacti-db-link.service"
for text in '/usr/bin/ssh -N -L 127.0.0.1:3306:127.0.0.1:3306' "-i $R/etc/reacti/db-link.key" '-p 2222' \
    'ExitOnForwardFailure=yes' 'ConnectTimeout=10' 'ServerAliveInterval=5' 'StrictHostKeyChecking=yes' \
    "UserKnownHostsFile=$R/etc/reacti/known_hosts" 'siteuser@files.example.test' 'Restart=always'; do
    has "$UNIT" "$text"
done
has_line "$STUB_LOG" 'systemctl enable --now reacti-db-link.service'

# Files link units: one per media folder, second key, same pinned host key.
# Amazon Linux has no sshfs package, so sshfs runs in a container from the app
# image. It may mount (SYS_ADMIN, /dev/fuse), its mount reaches the host
# ("rshared" on the folder above), and it sees the files-link key and the
# pinned host key read-only, nothing else of the host material.
for name in uploads one-time; do
    UNIT="$R/etc/systemd/system/reacti-files-$name.service"
    for text in "ExecStart=/usr/bin/docker run --rm --name reacti-files-$name " \
        '--network host' '--user root' '--cap-add SYS_ADMIN' '--device /dev/fuse' '--entrypoint sshfs' \
        "-v $R/srv/reacti:$R/srv/reacti:rshared" \
        "-v $R/etc/reacti/files-link.key:/run/reacti/files-link.key:ro" \
        "-v $R/etc/reacti/known_hosts:/run/reacti/known_hosts:ro" \
        " example.test/reacti:1 -f siteuser@files.example.test:/home/siteuser/$name $R/srv/reacti/$name -o " \
        'IdentityFile=/run/reacti/files-link.key' 'port=2222' 'BatchMode=yes' 'reconnect' \
        'ConnectTimeout=10' 'ServerAliveInterval=5' 'StrictHostKeyChecking=yes' \
        'UserKnownHostsFile=/run/reacti/known_hosts' 'allow_other,uid=33,gid=33'; do
        has "$UNIT" "$text"
    done
    for text in /usr/bin/sshfs db-link.key app.env privileged; do
        hasnt "$UNIT" "$text"
    done
    # A dead link container leaves a dead mount: clear both before each start
    # (container first), unmount again after each stop, retry every 10 seconds.
    has_line "$UNIT" "ExecStartPre=-/usr/bin/docker rm -f reacti-files-$name"
    has_line "$UNIT" "ExecStartPre=-/usr/bin/umount -l $R/srv/reacti/$name"
    has_line "$UNIT" "ExecStopPost=-/usr/bin/umount -l $R/srv/reacti/$name"
    [ "$(grep -o '^Exec[A-Za-z]*=-\?/usr/bin/[a-z]*' "$UNIT" | tr '\n' ' ')" = \
        'ExecStartPre=-/usr/bin/docker ExecStartPre=-/usr/bin/umount ExecStart=/usr/bin/docker ExecStopPost=-/usr/bin/umount ' ] ||
        fail "the $name link unit must clear the old container, then the old mount, then start"
    has_line "$UNIT" 'Restart=always'
    has_line "$UNIT" 'RestartSec=10'
    has_line "$STUB_LOG" "systemctl enable --now reacti-files-$name.service"
    [ -d "$R/srv/reacti/$name" ] || fail "mount folder for $name is missing"
done

# Metadata guard unit: the container user (33) and nobody else is refused the
# server metadata address, and the rule is in place before any container starts.
UNIT="$R/etc/systemd/system/reacti-metadata-guard.service"
has_line "$UNIT" 'ExecStart=/usr/sbin/iptables -w -A OUTPUT -d 169.254.169.254 -m owner --uid-owner 33 -j REJECT'
has_line "$UNIT" 'Before=docker.service'
GUARD_AT=$(grep -n '^systemctl enable --now reacti-metadata-guard.service$' "$STUB_LOG" | cut -d: -f1)
RUN_AT=$(grep -n '^docker run ' "$STUB_LOG" | head -n 1 | cut -d: -f1)
[ -n "$GUARD_AT" ] && [ "$GUARD_AT" -lt "$RUN_AT" ] || fail "the metadata guard must start before the first container"

# ---- live role: Reverb, worker and scheduler, logs to CloudWatch --------------
REACTI_LOG_GROUP=marker-log-group boot live
LOGS="--log-driver awslogs --log-opt awslogs-region=eu-west-2 --log-opt awslogs-group=marker-log-group --log-opt awslogs-stream"
for role in reverb worker scheduler; do
    has_line "$STUB_LOG" "docker run -d --name reacti-$role $RUN $LOGS=reacti-$role/$(hostname) example.test/reacti:1 reacti $role"
done
[ "$(grep -c '^docker run ' "$STUB_LOG")" = 3 ] || fail "live must start exactly three containers"
hasnt "$STUB_LOG" 'reacti-web'

# ---- boot.sh refuses bad input ------------------------------------------------
: >"$STUB_LOG"
if boot nonsense 2>/dev/null; then fail "an unknown role must fail"; fi
[ ! -s "$STUB_LOG" ] || fail "an unknown role must stop before any call"

app_rows "${GOOD_ROWS[0]}" "${GOOD_ROWS[2]}"
if boot api 2>/dev/null; then fail "missing REACTI_REQUIRE_FILE must fail"; fi
hasnt "$STUB_LOG" 'docker run'

app_rows "${GOOD_ROWS[@]}" 'marker-second-line-of-a-value'
if boot api >"$TMP/out.txt" 2>&1; then fail "a value of more than one line must fail"; fi
hasnt "$TMP/out.txt" 'marker-second-line-of-a-value'
hasnt "$STUB_LOG" 'docker run'

# A host value that is not in its plain shape stops the boot before any unit or
# container exists. The message names the setting and never prints the value.
# Each line: <setting> <stub variable> <bad value>.
app_rows "${GOOD_ROWS[@]}"
while read -r setting variable bad; do
    if (export "$variable=$bad" && boot api >"$TMP/out.txt" 2>&1); then fail "a bad $setting must fail"; fi
    has "$TMP/out.txt" "/reacti/test/host/$setting"
    hasnt "$TMP/out.txt" "$bad"
    hasnt "$STUB_LOG" 'docker run'
    hasnt "$STUB_LOG" 'systemctl'
    [ -z "$(ls "$R/etc/systemd/system")" ] || fail "a bad $setting must leave no unit file"
done <<'BAD'
hostinger-host STUB_LINK_HOST files.example.test marker-second-word
hostinger-host STUB_LINK_HOST -files.example.test
hostinger-port STUB_LINK_PORT 70000
hostinger-port STUB_LINK_PORT 2222 marker-second-word
hostinger-user STUB_LINK_USER Site;User
uploads-path STUB_UPLOADS_PATH home/siteuser/uploads
uploads-path STUB_UPLOADS_PATH /home/siteuser/up loads
one-time-path STUB_ONE_TIME_PATH /home/siteuser/../one-time
BAD

# ---- the start check ----------------------------------------------------------
: >"$TMP/present"
(unset REACTI_REQUIRE_FILE && sh "$CHECK") || fail "unset must pass"
REACTI_REQUIRE_FILE='' sh "$CHECK" || fail "empty must pass"
REACTI_REQUIRE_FILE="$TMP/present" sh "$CHECK" || fail "an existing file must pass"
REACTI_REQUIRE_FILE="$TMP/present:$TMP/present" sh "$CHECK" || fail "a list of existing files must pass"
if REACTI_REQUIRE_FILE="$TMP/absent" sh "$CHECK" 2>"$TMP/err.txt"; then fail "a missing file must fail"; fi
has "$TMP/err.txt" "refusing to start: $TMP/absent is missing"
if REACTI_REQUIRE_FILE="$TMP/present:$TMP/absent" sh "$CHECK" 2>/dev/null; then fail "one missing file in a list must fail"; fi
# The base image sources the script; a failure must end that shell too.
OUT=$(REACTI_REQUIRE_FILE="$TMP/absent" sh -c '. "$1"; echo went-on' _ "$CHECK" 2>/dev/null || true)
[ -z "$OUT" ] || fail "a sourcing shell must stop on a missing file"

# ---- the media links ----------------------------------------------------------
APP="$TMP/app"
SHARE="$TMP/share"
mkdir -p "$APP/public" "$APP/storage/app/private" "$SHARE/uploads" "$SHARE/one-time"
(unset REACTI_MEDIA_ROOT && APP_BASE_DIR="$APP" sh "$LINKS") || fail "unset must pass"
REACTI_MEDIA_ROOT='' APP_BASE_DIR="$APP" sh "$LINKS" || fail "empty must pass"
[ ! -e "$APP/public/uploads" ] || fail "unset or empty must make no link"

# link_media: run the script the way boot.sh's containers do.
link_media() { REACTI_MEDIA_ROOT="$SHARE" APP_BASE_DIR="$APP" sh "$LINKS"; }
# Git Bash on Windows copies instead of linking, so only a real link is judged.
if ln -s "$TMP/present" "$TMP/probe-link" 2>/dev/null && [ -L "$TMP/probe-link" ]; then
    : >"$SHARE/uploads/marker-in-uploads"
    # An empty folder at the app's path gives way to the link.
    mkdir "$APP/storage/app/private/one-time"
    link_media || fail "linking must pass"
    [ "$(readlink "$APP/public/uploads")" = "$SHARE/uploads" ] || fail "public/uploads must link to the uploads folder"
    [ "$(readlink "$APP/storage/app/private/one-time")" = "$SHARE/one-time" ] || fail "one-time must link to the one-time folder"
    # The start check finds a marker by the app's own path, through the link.
    REACTI_REQUIRE_FILE="$APP/public/uploads/marker-in-uploads" sh "$CHECK" || fail "the marker must show through the link"
    # A container that restarts runs the script again over its own links.
    link_media || fail "a second start must pass"
    [ ! -e "$SHARE/uploads/uploads" ] || fail "a second start must not put a link inside the media folder"
    # A folder that holds files is left alone and the start is refused.
    rm "$APP/public/uploads"
    mkdir "$APP/public/uploads"
    : >"$APP/public/uploads/kept"
    if link_media 2>"$TMP/err.txt"; then fail "a folder that holds files must fail"; fi
    has "$TMP/err.txt" "refusing to start: cannot link $APP/public/uploads to $SHARE/uploads"
    [ -e "$APP/public/uploads/kept" ] || fail "a folder that holds files must be left alone"
    [ ! -e "$APP/public/uploads/uploads" ] || fail "no link may land inside a folder that holds files"
    # The base image sources the script; a failure must end that shell too.
    OUT=$(REACTI_MEDIA_ROOT="$SHARE" APP_BASE_DIR="$APP" sh -c '. "$1"; echo went-on' _ "$LINKS" 2>/dev/null || true)
    [ -z "$OUT" ] || fail "a sourcing shell must stop when a link cannot be made"
else
    echo "note: this filesystem makes no real links; the media link checks run on Linux only"
fi

echo "PASS: host boot script, media links and start check"

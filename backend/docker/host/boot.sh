#!/bin/bash
# Start-up script for one Reacti server on AWS (step 1: only the server moves;
# the database and the media files stay on Hostinger).
#
# It lives in the image at /opt/reacti-host. The server's first-boot script
# (UserData in infra/aws/step1-server.template.json) installs Docker and fuse3
# (all the files link needs on the host, see mount_files), pulls the image,
# copies this folder out of it and runs:
#
#   boot.sh <role> <env> <image> <region>
#     role    api  = the web container (image default command)
#             live = Reverb, the queue worker and the scheduler
#     env     picks the Parameter Store folder /reacti/<env>/
#     image   the image to run (already pulled)
#     region  AWS region of Parameter Store and the logs
#
# Both roles answer GET /up on port 8080 (containers share the host network).
# Safe to run again: it rewrites its files and replaces its containers.
#
# Environment:
#   REACTI_LOG_GROUP  when set, container logs go to that CloudWatch group.
#   REACTI_HOST_ROOT  test only: a folder put in front of every path written
#                     here (infra/scripts/test_host_boot.sh). Empty on a server.
#
# Parameter Store layout (read with the server's own role, no key on disk):
#
#   /reacti/<env>/app/<NAME>     One container setting each; the names are the
#                                ones in backend/.env.aws.example. They become
#                                NAME=value lines in a root-only file given to
#                                docker with --env-file. One line per value.
#                                REACTI_REQUIRE_FILE must be among them (below).
#   /reacti/<env>/host/<name>    Host-only material. Containers never see it:
#       db-link-key              private key 1 (SecureString), database link
#       files-link-key           private key 2 (SecureString), files link
#       hostinger-host-key       the pinned known_hosts line of the Hostinger
#                                server, written as "[host]:port keytype key"
#                                when the port is not 22
#       hostinger-host           host name or address of the Hostinger server
#       hostinger-port           its SSH port
#       hostinger-user           SSH user: the site user, so files written from
#                                AWS have the same owner as files PHP writes there
#       uploads-path             absolute path of public/uploads on Hostinger
#       one-time-path            absolute path of storage/app/private/one-time
#     (host, port, user and paths are checked for a plain shape before use:
#     letters, digits and . _ / - only, see write_host_files)
#
# The host key is only ever trusted from that pinned parameter. Nothing here
# scans the network for it or accepts an unknown key.
#
# What Hostinger needs at cutover (nothing is done there by this script):
#   * key 1 in the site user's authorized_keys, able to do one thing only:
#       restrict,port-forwarding,permitopen="127.0.0.1:3306" ssh-ed25519 ...
#   * key 2 limited to file transfer:
#       restrict,command="internal-sftp" ssh-ed25519 ...
#     Limiting it to the two folders as well needs a ChrootDirectory block in
#     sshd_config; decide that at cutover.
#   * an empty marker file in each of the two folders (for example
#     .reacti-connected), and REACTI_REQUIRE_FILE naming both markers as the
#     containers see them, joined with ":". A container whose folder is not
#     connected then refuses to start (docker/entrypoint.d/5-reacti-require-file.sh).
#   * the links retry every 10 seconds while Hostinger is unreachable, so the AWS
#     address must be allowed in Hostinger's firewall and login-failure blocking.

set -euo pipefail
# Everything written here (settings, keys) is for root only.
umask 077

[ "$#" -eq 4 ] || { echo "usage: boot.sh <api|live> <env> <image> <region>" >&2; exit 64; }
ROLE="$1" ENV_NAME="$2" IMAGE="$3" REGION="$4"
case "$ROLE" in api | live) ;; *) echo "boot.sh: unknown role '$ROLE' (api or live)" >&2; exit 64 ;; esac

ROOT="${REACTI_HOST_ROOT:-}"
CONF="$ROOT/etc/reacti"
UNITS="$ROOT/etc/systemd/system"
MOUNTS="$ROOT/srv/reacti"
SETTINGS="/reacti/$ENV_NAME"

# Print one line on stderr and stop.
die() {
    echo "boot.sh: $*" >&2
    exit 1
}

# Print one host-only value: host_value <name>. Read one at a time because a
# private key has many lines, which the list form below cannot carry.
host_value() {
    aws ssm get-parameter --region "$REGION" --name "$SETTINGS/host/$1" \
        --with-decryption --query Parameter.Value --output text
}

# Write the container settings to $CONF/app.env as NAME=value lines.
# Never prints a name or a value: a broken line may be part of a secret.
write_app_env() {
    local rows line name key
    rows=$(aws ssm get-parameters-by-path --region "$REGION" --path "$SETTINGS/app" \
        --with-decryption --query 'Parameters[].[Name,Value]' --output text)
    [ -n "$rows" ] || die "no settings found under $SETTINGS/app"
    while IFS= read -r line; do
        name="${line%%$'\t'*}"
        key="${name#"$SETTINGS/app/"}"
        # A line that is not "<path><tab><value>" is the second line of a value.
        [[ "$name" == "$SETTINGS/app/"* && "$key" =~ ^[A-Z][A-Z0-9_]*$ ]] ||
            die "a setting under $SETTINGS/app has a bad name or a value of more than one line"
        printf '%s=%s\n' "$key" "${line#*$'\t'}"
    done <<<"$rows" >"$CONF/app.env"
    # Without this a forgotten setting would silently switch the start check off.
    grep -q '^REACTI_REQUIRE_FILE=.' "$CONF/app.env" ||
        die "$SETTINGS/app/REACTI_REQUIRE_FILE is not set, so nothing would check the files folder"
}

# Write the two private keys and the pinned host key, and load where Hostinger is.
write_host_files() {
    local value name
    for name in db-link-key files-link-key hostinger-host-key; do
        value=$(host_value "$name")
        printf '%s\n' "$value" >"$CONF/$name"
    done
    mv "$CONF/db-link-key" "$CONF/db-link.key"
    mv "$CONF/files-link-key" "$CONF/files-link.key"
    mv "$CONF/hostinger-host-key" "$CONF/known_hosts"
    LINK_HOST=$(host_value hostinger-host)
    LINK_PORT=$(host_value hostinger-port)
    LINK_USER=$(host_value hostinger-user)
    UPLOADS_PATH=$(host_value uploads-path)
    ONE_TIME_PATH=$(host_value one-time-path)
    check_host_value hostinger-host "$LINK_HOST" '^[A-Za-z0-9][A-Za-z0-9.-]*$' 'a host name or an address'
    check_host_value hostinger-port "$LINK_PORT" '^[1-9][0-9]{0,4}$' 'a port number'
    [ "$LINK_PORT" -le 65535 ] || die "$SETTINGS/host/hostinger-port must be a port number (1 to 65535)"
    check_host_value hostinger-user "$LINK_USER" '^[a-z_][a-z0-9_-]*$' 'a plain user name'
    check_host_value uploads-path "$UPLOADS_PATH" '^/[A-Za-z0-9._/-]*$' 'an absolute path'
    check_host_value one-time-path "$ONE_TIME_PATH" '^/[A-Za-z0-9._/-]*$' 'an absolute path'
    [[ "$UPLOADS_PATH" != *..* ]] || die "$SETTINGS/host/uploads-path must not contain '..'"
    [[ "$ONE_TIME_PATH" != *..* ]] || die "$SETTINGS/host/one-time-path must not contain '..'"
}

# Stop unless a host value has the plain shape it must have:
# check_host_value <name> <value> <pattern> <what it must be>.
# These values are written into the unit files below as parts of a command
# line, so only the characters such a value needs are let through.
# Never prints the value.
check_host_value() {
    [[ "$2" =~ $3 ]] || die "$SETTINGS/host/$1 must be $4 (letters, digits and a few plain marks only)"
}

# Write a unit file and start it now and on every boot: start_unit <name> <<text.
start_unit() {
    cat >"$UNITS/$1.service"
    chmod 644 "$UNITS/$1.service"
    systemctl daemon-reload
    systemctl enable --now "$1.service"
}

# Host-only material stays host-only: the container user may not use the
# server's role. Containers share the host network, so the metadata address is
# closed to that user here. Nothing in a container needs the role in step 1.
# Root is not matched, so docker (image pulls, logs) and Session Manager keep
# working. A unit and not a bare command, so the rule is back after a reboot,
# before docker starts the containers again.
#
# Installing docker on Amazon Linux 2023 brings iptables (checked on a real
# server). UNVERIFIED: that it sits at /usr/sbin/iptables with the owner
# match, and that www-data in the image is user 33 (the files link below
# assumes the same).
#
# ponytail: covers the container's own user only. A process running as root
# inside a container is not matched (the app containers run as www-data; the
# files link containers do run as root, and run sshfs and nothing else), and
# the IPv6 metadata address is not covered (the launch templates leave it
# switched off). If the app ever gets AWS access of its own, give it a narrower
# role another way instead of removing this.
guard_metadata() {
    start_unit reacti-metadata-guard <<UNIT
[Unit]
Description=Reacti: the container user may not read the server metadata
Before=docker.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/sbin/iptables -w -A OUTPUT -d 169.254.169.254 -m owner --uid-owner 33 -j REJECT

[Install]
WantedBy=multi-user.target
UNIT
}

# Database link: MySQL on Hostinger appears on this server's 127.0.0.1:3306.
# ExitOnForwardFailure and the keepalives make a dead link exit, so systemd
# starts a fresh one instead of leaving a silent, broken forward.
# Keepalive 5 s x 3 notices a dead link in about 15 s (was 45 s of hanging
# requests in the 2027-01-01 link-cut test); ConnectTimeout stops a reconnect
# attempt from waiting two minutes on an unreachable host.
start_db_link() {
    start_unit reacti-db-link <<UNIT
[Unit]
Description=Reacti link to the Hostinger database (127.0.0.1:3306)
After=network-online.target
Wants=network-online.target

[Service]
ExecStart=/usr/bin/ssh -N -L 127.0.0.1:3306:127.0.0.1:3306 -i $CONF/db-link.key -p $LINK_PORT -o BatchMode=yes -o IdentitiesOnly=yes -o ExitOnForwardFailure=yes -o ConnectTimeout=10 -o ServerAliveInterval=5 -o ServerAliveCountMax=3 -o StrictHostKeyChecking=yes -o UserKnownHostsFile=$CONF/known_hosts $LINK_USER@$LINK_HOST
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
UNIT
}

# Files link: mount the two Hostinger media folders under $MOUNTS. The whole
# mount method is in this one function so it can be swapped.
#
# Amazon Linux 2023 has no sshfs package (checked on a real ARM server), so
# sshfs runs in a container from the app image, which carries it. The host
# needs only docker and fuse3, which the first-boot script installs. The
# container needs SYS_ADMIN and /dev/fuse to mount at all, and it gets $MOUNTS
# as "rshared" so the mount it makes inside shows up on the host as well. Of
# the host-only material it sees the files-link key and the pinned host key,
# read-only, and nothing else.
#
# A link container that died leaves a dead mount behind. So before every start
# a leftover container of that name is removed and the mountpoint is lazily
# unmounted, and it is unmounted again after every stop.
#
# The mountpoints belong to root with mode 755 and are never handed to the
# container user: while a link is down the app (user 33) gets "permission
# denied" on the bare folder instead of saving uploads on this server's disk.
# The mode is given only when the folder is made, because on a later run the
# folder may be the live mount and a chmod would then reach Hostinger.
#
# UNVERIFIED: the method was proven on a real server with a plain Debian 13
# image, not yet with the app image itself, and www-data being user 33 in the
# app image is still assumed.
#
# ponytail: the marker is checked at container start only. While a link is
# down, running containers get errors on media (never silent loss) and see the
# files again when it is back, with no restart (see run_container). Add a
# watcher only if that ever proves not enough.
mount_files() {
    local name remote
    mkdir -p "$MOUNTS"
    # The container user must be able to pass through the folder it is given.
    chmod 755 "$MOUNTS"
    for name in uploads one-time; do
        remote="$UPLOADS_PATH"
        [ "$name" = uploads ] || remote="$ONE_TIME_PATH"
        if [ ! -d "$MOUNTS/$name" ]; then
            mkdir "$MOUNTS/$name"
            chmod 755 "$MOUNTS/$name"
        fi
        start_unit "reacti-files-$name" <<UNIT
[Unit]
Description=Reacti link to the Hostinger media folder ($name)
After=network-online.target docker.service
Wants=network-online.target docker.service

[Service]
ExecStartPre=-/usr/bin/docker rm -f reacti-files-$name
ExecStartPre=-/usr/bin/umount -l $MOUNTS/$name
ExecStart=/usr/bin/docker run --rm --name reacti-files-$name --network host --user root --cap-add SYS_ADMIN --device /dev/fuse --entrypoint sshfs -v $MOUNTS:$MOUNTS:rshared -v $CONF/files-link.key:/run/reacti/files-link.key:ro -v $CONF/known_hosts:/run/reacti/known_hosts:ro $IMAGE -f $LINK_USER@$LINK_HOST:$remote $MOUNTS/$name -o IdentityFile=/run/reacti/files-link.key,port=$LINK_PORT,BatchMode=yes,IdentitiesOnly=yes,reconnect,ConnectTimeout=10,ServerAliveInterval=5,ServerAliveCountMax=3,StrictHostKeyChecking=yes,UserKnownHostsFile=/run/reacti/known_hosts,allow_other,uid=33,gid=33
ExecStopPost=-/usr/bin/umount -l $MOUNTS/$name
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
UNIT
    done
}

# Start one container: run_container <name> [command...]. No command means the
# image default (the web server). A container that starts before its media
# folder is mounted fails the start check and docker starts it again.
#
# The container gets $MOUNTS, the folder above the two mountpoints, as
# "rslave", and not the mountpoints themselves: a container given a mounted
# folder directly keeps the dead mount for good once the files link restarts,
# while one given the folder above sees the new mount at once (checked on a
# real server). REACTI_MEDIA_ROOT tells the image where that folder is, and
# docker/entrypoint.d/4-reacti-media-links.sh links the app's two media paths
# into it, so paths, URLs and REACTI_REQUIRE_FILE stay as they are.
run_container() {
    local name="$1" logs=()
    shift
    if [ -n "${REACTI_LOG_GROUP:-}" ]; then
        logs=(--log-driver awslogs --log-opt "awslogs-region=$REGION"
            --log-opt "awslogs-group=$REACTI_LOG_GROUP"
            --log-opt "awslogs-stream=$name/$(hostname)")
    fi
    docker rm -f "$name" >/dev/null 2>&1 || true
    docker run -d --name "$name" --network host --restart unless-stopped \
        --env-file "$CONF/app.env" \
        -e REACTI_MEDIA_ROOT=/srv/reacti -v "$MOUNTS:/srv/reacti:rslave" \
        "${logs[@]}" "$IMAGE" "$@"
}

mkdir -p "$CONF" "$UNITS"
write_app_env
write_host_files
guard_metadata
start_db_link
mount_files
if [ "$ROLE" = api ]; then
    run_container reacti-web
else
    run_container reacti-reverb reacti reverb
    run_container reacti-worker reacti worker
    run_container reacti-scheduler reacti scheduler
fi

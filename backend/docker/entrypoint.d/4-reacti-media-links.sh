# Point the app's two media paths at the Hostinger folders an AWS server mounts
# (AWS step 1).
#
# An AWS server mounts both Hostinger media folders under one folder and gives
# the container that one folder (docker/host/boot.sh). It cannot give the two
# mounted folders themselves: a container that holds a mounted folder directly
# keeps the dead mount for good once the files link restarts, while one that
# holds the folder above it sees the new mount at once. The app's two media
# paths share no folder of their own, so each becomes a link into that folder.
#
#   REACTI_MEDIA_ROOT   Folder that holds "uploads" and "one-time". boot.sh
#                       sets it. Unset or empty: this script does nothing,
#                       which is the case on Hostinger, in CI and in the
#                       compose practice stack.
#   APP_BASE_DIR        Where the app lives (the base image sets it).
#
# The base image's entrypoint sources every /etc/entrypoint.d/*.sh with
# /bin/sh in name order, so this runs before the start check
# (5-reacti-require-file.sh) and REACTI_REQUIRE_FILE keeps naming the markers
# by the app's own paths. That is why this file is POSIX sh, has no shebang
# and changes no shell option. docker/bin/reacti does not run it: a container
# whose entrypoint was replaced has no links, finds no marker and refuses to
# start, which is the safe side.
#
# Removes nothing but an empty folder. A path that holds files is left alone
# and the container refuses to start.
#
# Exit: 0 when unset or both links are in place, 1 (one line on stderr) otherwise.

if [ -n "${REACTI_MEDIA_ROOT:-}" ]; then
    for reacti_link in public/uploads:uploads storage/app/private/one-time:one-time; do
        reacti_path="${APP_BASE_DIR:-/var/www/html}/${reacti_link%%:*}"
        reacti_target="$REACTI_MEDIA_ROOT/${reacti_link##*:}"
        # An empty folder gives way to the link. -T keeps ln from quietly
        # putting the link inside a folder that holds files.
        if [ -d "$reacti_path" ] && [ ! -L "$reacti_path" ]; then
            rmdir "$reacti_path" 2>/dev/null || :
        fi
        ln -sfT "$reacti_target" "$reacti_path" 2>/dev/null || :
        [ "$(readlink "$reacti_path" 2>/dev/null)" = "$reacti_target" ] || {
            echo "reacti: refusing to start: cannot link $reacti_path to $reacti_target" >&2
            exit 1
        }
    done
fi

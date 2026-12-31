# Serve the staging app's link files on a staging server (AWS step 1).
#
# public/.well-known/ holds two files that tell a phone which app may open an
# invite link: apple-app-site-association (iPhone) and assetlinks.json
# (Android). The image carries the live app's versions under those names and
# the staging app's versions beside them as *.staging. One image serves both
# environments, so the choice is made here, at container start. On Hostinger
# the deploy workflows do the same swap (staging-deploy.yml).
#
# Without this a staging server names the live app: the phone hands a staging
# invite link to the live app, which looks the code up on the live server and
# shows "Invite not found" (seen on AWS staging, 2026-12-31).
#
#   APP_ENV   "staging": the *.staging versions are copied over the served
#             names. Anything else: this script does nothing.
#
# Sourced by the base image's entrypoint with /bin/sh before any command, like
# its neighbours: POSIX sh, no shebang, changes no shell option.
#
# Exit: 0 when not staging or both files are in place, 1 (one line on stderr)
# when a copy fails, so a staging server never starts with the live app's files.

if [ "${APP_ENV:-}" = staging ]; then
    for reacti_file in apple-app-site-association assetlinks.json; do
        reacti_file="${APP_BASE_DIR:-/var/www/html}/public/.well-known/$reacti_file"
        # cp, not mv: a restarted container runs this again and must find the source.
        cp "$reacti_file.staging" "$reacti_file" || {
            echo "reacti: refusing to start: cannot put $reacti_file.staging in place" >&2
            exit 1
        }
    done
fi

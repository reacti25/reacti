# Refuse to start when the Hostinger files folder is not connected (AWS step 1).
#
# On AWS the media folders are a network mount from Hostinger. If the mount is
# missing, the container would see an empty local folder, show broken media and
# save new uploads onto a disk that is thrown away. So the operator puts a marker
# file inside each Hostinger folder and names it here; no marker, no start.
#
#   REACTI_REQUIRE_FILE   Path of a file that must exist, or several paths
#                         separated by ":" (like PATH). Unset or empty: this
#                         script does nothing, which is the case on Hostinger.
#
# Runs for every role from two places, so no path can skip it:
#   * the base image's entrypoint sources every /etc/entrypoint.d/*.sh with
#     /bin/sh before any command, and stops the container on a non-zero exit;
#   * docker/bin/reacti runs it too, for a container whose entrypoint was replaced.
# That is why this file is POSIX sh, has no shebang and changes no shell option.
#
# Exit: 0 when unset or every file exists, 1 (one line on stderr) otherwise.

# The loop runs in a pipeline subshell, hence the "|| exit 1" to pass its verdict on.
printf '%s\n' "${REACTI_REQUIRE_FILE:-}" | tr ':' '\n' | while IFS= read -r reacti_required; do
    [ -z "$reacti_required" ] || [ -e "$reacti_required" ] || {
        echo "reacti: refusing to start: $reacti_required is missing, so the Hostinger files folder is not connected" >&2
        exit 1
    }
done || exit 1

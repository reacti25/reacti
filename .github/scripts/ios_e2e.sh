#!/usr/bin/env bash
# Testing lab, iPhone: runs the device journeys on a booted iOS simulator,
# against the test server from e2e_backend.sh, each on a fresh install.
# Plan: docs/PLAN-device-testing-2026-10-29.md.
#
# The simulator shares the Mac's localhost, so the server's own URLs work
# as they are. The host:
#   * grants camera, microphone, photos and contacts before each install
#     (system prompts cannot be tapped from Dart, and changing a running
#     app's permissions makes iOS kill it, losing the test);
#   * carries out each "E2E_HOST: <action>" a journey prints
#     (app/integration_test/support/host.dart) with simctl.
#
# Not run here, because a simulator cannot do it: phone calls (call_guard)
# and invite links (debug builds carry no associated domains).
#
# Usage, from the repo root: ios_e2e.sh <simulator udid> JOURNEY...
# (as in android_e2e.sh: one shard of the journeys).
set -uo pipefail
source "$(dirname "$0")/e2e_env.sh"

sim=$1
shift
app=com.reacti.app

# Grants the privacy permissions by bundle id, ready for the next install.
# simctl cannot grant notifications, its photos grant still left iOS 26
# asking for full library access, and its camera grant once did not stick
# (the camera prompt covered first_run); applesimutils (installed by the
# workflow) grants them all again, or iOS's own prompt covers the app.
# camera_refused plays someone who refused the camera: it is set to "no"
# instead, so iOS answers "no" at once and shows no prompt.
grant_permissions() {
  local camera=YES
  for service in camera microphone photos contacts; do
    xcrun simctl privacy "$sim" grant "$service" "$app"
  done
  if [ "$journey" = camera_refused ]; then
    xcrun simctl privacy "$sim" revoke camera "$app"
    camera=NO
  fi
  applesimutils --byId "$sim" --bundle "$app"     --setPermissions camera=$camera,microphone=YES,contacts=YES,notifications=YES,photos=YES
}

# Carries out one host action (see host.dart for the list).
host_action() {
  set -- $1
  case $1 in
    open) xcrun simctl openurl "$sim" "$2" ;;
    offline) stop_api ;;
    online) start_api ;;
    lock-setup) xcrun simctl spawn "$sim" notifyutil -s com.apple.BiometricKit.enrollmentChanged 1
      xcrun simctl spawn "$sim" notifyutil -p com.apple.BiometricKit.enrollmentChanged ;;
    # Keep showing a matching face for 12s, as a person keeps looking at the
    # phone: a single match sent before the Face ID sheet is ready is lost and
    # leaves the prompt hanging. In the background, so output keeps flowing.
    unlock) (for _ in 1 2 3 4 5 6; do sleep 2
      xcrun simctl spawn "$sim" notifyutil -p com.apple.BiometricKit_Sim.pearl.match; done) & ;;
    # Opening another app sends ours to the background.
    home) xcrun simctl launch "$sim" com.apple.Preferences ;;
    launch) xcrun simctl launch "$sim" "$app" ;;
    # The code the server just mailed (signup or password reset): see
    # publish_otp in e2e_env.sh.
    otp) publish_otp "$2" ;;
    screenshot) xcrun simctl io "$sim" screenshot "lab-shots/$journey-${2:-$(date +%s)}.png" ;;
    *) echo "unknown host action: $*" >&2 ;;
  esac < /dev/null
}

# Echoes the journey's output and carries out each host request it prints.
serve_host_requests() {
  while IFS= read -r line; do
    printf '%s\n' "$line"
    printf '%s\n' "$line" >> lab-run.log
    case $line in
      *'E2E_HOST: '*) host_action "${line#*E2E_HOST: }" ;;
    esac
  done
}

# Saves what the phone itself logged about the app during a failed journey.
# A journey that "did not complete" leaves no crash report when iOS ends the
# app or the test tool loses it (signup, labs of 2026-12-31 and 2027-01-01):
# the phone's log is then the only place that says which of the two it was.
# 25 minutes back covers a whole journey. Capped, and a failed capture never
# changes the lab's result.
save_phone_log() {
  perl -e 'alarm shift; exec @ARGV' 120 xcrun simctl spawn "$sim" log show --last 25m --style compact \
    --predicate "process == \"Runner\" OR eventMessage CONTAINS \"$app\"" \
    >> "lab-phone-logs/$journey.log" 2>&1 || true
}

# Runs one journey file on a fresh install; returns its exit status.
run_journey() {
  local rc
  # The workflow boots the phone, but it can be shut down by the time a
  # journey starts (after the long Xcode build, lab of 2026-12-07: "No
  # supported devices found", every journey failed). -b boots it if needed
  # and waits until it is ready.
  # Capped: a wedged simulator once held this for an hour, past the job's
  # limit (lab of 2026-12-08, notification_tap never started, twice).
  perl -e 'alarm shift; exec @ARGV' 300 xcrun simctl bootstatus "$sim" -b > /dev/null
  xcrun simctl uninstall "$sim" "$app" > /dev/null 2>&1 || true
  # ponytail: iOS seems to clear an uninstalled app's permissions a moment later,
  # taking fresh grants with it (the camera prompt covered first_run, nightly
  # 2026-11-06). A pause, not proof: if it returns, install before granting.
  sleep 3
  grant_permissions
  # 20 minutes each (the first includes the Xcode build); a journey that
  # hangs fails instead of holding the lab. macOS has no `timeout`.
  (cd app && perl -e 'alarm shift; exec @ARGV' 1200 flutter test "$1" -d "$sim" --reporter expanded \
    "${E2E_DEFINES[@]}") | serve_host_requests
  rc=${PIPESTATUS[0]}
  [ "$rc" -eq 0 ] || save_phone_log
  return "$rc"
}

mkdir -p lab-shots lab-phone-logs
# A photo and a video in the library, for media_send to pick.
xcrun simctl addmedia "$sim" app/assets/images/on_board_image1.png app/assets/demo/friend_moment.mp4
# The first Xcode build can take over 20 minutes on a slow runner: do it
# once, unlimited, so each journey's 20-minute cap only covers the journey.
(cd app && flutter build ios --simulator --debug   -t "integration_test/${1}_test.dart" "${E2E_DEFINES[@]}")
failed=0
for journey in "$@"; do
  file="integration_test/${journey}_test.dart"
  # A launch that hangs before the test starts (the simulator never attaches)
  # is retried once; a test that ran and failed is not. So is an app the
  # tooling could not start: flutter then prints "Some tests failed" although
  # no test ran ("Xcode build is missing expected TARGET_BUILD_DIR build
  # setting", after a finished build, lab of 2026-12-01).
  # Not piped: the API that "online" restarts would hold a pipe open forever.
  : > lab-run.log
  # Three real photos for the group batch, newest in the library, so it picks them.
  [ "$journey" != group_media_send ] || xcrun simctl addmedia "$sim" \n    app/assets/images/on_board_image1.png app/assets/images/on_board_image2.png \n    app/assets/images/on_board_image3.png
  run_journey "$file"
  status=$?
  # ponytail: app_lock also gets one rerun: the simulator's fake Face ID
  # sometimes swallows its match and then never shows again (a real iPhone
  # brings Face ID back on Unlock: Achia, 2026-11-01). Drop when it stops.
  if [ "$status" -ne 0 ] && { [ "$journey" = app_lock ] ||
    ! grep -q 'Some tests failed' lab-run.log ||
    grep -q 'Unable to start the app on the device' lab-run.log; }; then
    echo "::warning::$journey failed or never started; retrying once"
    # On a fresh boot: a launch that never attached means the simulator is
    # stuck, and the retry would hang on it the same way.
    xcrun simctl shutdown "$sim" > /dev/null 2>&1 || true
    run_journey "$file"
    status=$?
  fi
  [ "$status" -eq 0 ] || failed=1
done

exit "$failed"

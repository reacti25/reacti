#!/usr/bin/env bash
# Testing lab, Android: runs the device journeys on the running emulator,
# against the test server from e2e_backend.sh, each on a fresh install.
# Plan: docs/PLAN-device-testing-2026-10-29.md.
#
# The host does what nobody is at the emulator to do:
#   * maps the emulator's 127.0.0.1:8000/8080 to the test server before each
#     journey, so the server's own URLs (APP_URL=http://127.0.0.1:8000) work
#     on the device;
#   * grants camera, microphone and notifications the moment the test build is
#     installed (system prompts cannot be tapped from Dart);
#   * carries out each "E2E_HOST: <action>" a journey prints
#     (app/integration_test/support/host.dart) with adb.
#
# Usage, from the repo root: android_e2e.sh JOURNEY...
# (a JOURNEY is integration_test/JOURNEY_test.dart; the workflow splits
# them into shards that run side by side, each on its own emulator).
set -uo pipefail
source "$(dirname "$0")/e2e_env.sh"

pkg=com.reacti.app
caller=5551234
pin=1111

# Grants the runtime permissions as soon as `flutter test` has installed the app.
# camera_refused plays someone who refused the camera for good: not granted,
# and marked as the user's final answer, so Android shows no prompt (nobody
# could tap it) and the app gets "no" at once.
grant_after_install() {
  for _ in $(seq 1 900); do
    if adb shell pm list packages "$pkg" | tr -d '\r' | grep -qx "package:$pkg"; then
      for permission in CAMERA RECORD_AUDIO POST_NOTIFICATIONS READ_CONTACTS; do
        if [ "$journey" = camera_refused ] && [ "$permission" = CAMERA ]; then
          adb shell pm set-permission-flags "$pkg" android.permission.CAMERA user-set user-fixed
          continue
        fi
        adb shell pm grant "$pkg" "android.permission.$permission"
      done
      return 0
    fi
    sleep 1
  done
}

# Puts a contact named $1 with phone $2 in the emulator's contacts (it stays
# there across the app's reinstalls): a raw contact, then its name and number.
add_contact() {
  local uri=content://com.android.contacts id
  adb shell content insert --uri "$uri/raw_contacts" --bind account_type:n: --bind account_name:n:
  id=$(adb shell content query --uri "$uri/raw_contacts" --projection _id |
    tr -d '\r' | sed -n 's/.*_id=\([0-9]*\).*/\1/p' | tail -1)
  # The name goes through the device's shell: quoted again for it.
  adb shell content insert --uri "$uri/data" --bind "raw_contact_id:i:$id" \
    --bind mimetype:s:vnd.android.cursor.item/name --bind "data1:s:'$1'"
  adb shell content insert --uri "$uri/data" --bind "raw_contact_id:i:$id" \
    --bind mimetype:s:vnd.android.cursor.item/phone_v2 --bind "data1:s:$2" --bind data2:i:2
}

# Carries out one host action (see host.dart for the list).
host_action() {
  set -- $1
  case $1 in
    # Answered, so Android's audio is in call mode, which the app checks.
    call) adb emu gsm call "$caller"; sleep 2; adb emu gsm accept "$caller" ;;
    hangup) adb emu gsm cancel "$caller" ;;
    open) adb shell am start -a android.intent.action.VIEW -d "$2" "$pkg" ;;
    # To the app, a server it cannot reach looks exactly like no internet.
    # The API is stopped, as on the iPhone. Removing the adb port mapping
    # instead crashed adb itself now and then ("protocol fault"), which lost
    # the device mid-journey and failed the lab on code that was fine.
    offline) stop_api ;;
    online) start_api ;;
    lock-setup) adb shell locksettings set-pin "$pin" ;;
    # Give the system unlock screen time to appear, then type the PIN.
    unlock) sleep 3; adb shell input text "$pin"; adb shell input keyevent KEYCODE_ENTER ;;
    home) adb shell input keyevent KEYCODE_HOME ;;
    launch) adb shell monkey -p "$pkg" -c android.intent.category.LAUNCHER 1 ;;
    # The code the server just mailed (signup or password reset): see
    # publish_otp in e2e_env.sh.
    otp) publish_otp "$2" ;;
    screenshot) adb exec-out screencap -p > "lab-shots/$journey-${2:-$(date +%s)}.png" ;;
    *) echo "unknown host action: $*" >&2 ;;
  esac < /dev/null
}

# Echoes the journey's output and carries out each host request it prints.
serve_host_requests() {
  while IFS= read -r line; do
    printf '%s\n' "$line"
    case $line in
      *'E2E_HOST: '*) host_action "${line#*E2E_HOST: }" ;;
    esac
  done
}

# Runs one journey file on a fresh install; returns its exit status.
run_journey() {
  # Map the ports for every journey, not once at the start: when adb restarts
  # on the runner (it does, now and then) the mapping is gone, and every later
  # journey would fail to reach the server through no fault of its own.
  adb wait-for-device
  adb reverse tcp:8000 tcp:8000
  adb reverse tcp:8080 tcp:8080
  # Fresh install: no login or grants left over from the previous journey.
  adb uninstall "$pkg" > /dev/null 2>&1 || true
  grant_after_install &
  local granter=$!
  # Start the phone's own log empty, so a failed journey's copy holds only it.
  adb logcat -c > /dev/null 2>&1 || true
  (cd app && flutter test "$1" -d emulator-5554 --reporter expanded \
    "${E2E_DEFINES[@]}") | serve_host_requests
  local status=${PIPESTATUS[0]}
  kill "$granter" 2> /dev/null || true
  # Why a video would not play or the camera would not start is only in the
  # phone's log: keep it beside the screenshots when a journey fails.
  if [ "$status" -ne 0 ]; then
    adb logcat -d -t 6000 > "lab-shots/$(basename "$1" _test.dart)-logcat.txt" 2> /dev/null || true
  fi
  return "$status"
}

mkdir -p lab-shots
add_contact "Smoke Echo" +15550005 # smoke-e's number, for the contacts journey
failed=0
for journey in "$@"; do
  run_journey "integration_test/${journey}_test.dart" || failed=1
done

exit "$failed"

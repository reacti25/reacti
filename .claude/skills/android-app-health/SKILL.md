---
name: android-app-health
description: Android health checks for the Reacti Flutter app. Covers merged permissions (app/android/permissions.allowlist), exported components and invite App Links, ANR audits of native code (MainActivity.kt, ClipMaker.kt, FrontVideoMirror.java), R8 keep rules for plugins, edge-to-edge on Android 15+, CameraX front-camera notes, an AGP 9 upgrade checklist and a Google Play policy check before submitting (camera and mic disclosure for the reaction recording, Data safety). Load it when touching app/android/, a permission, a plugin upgrade, a release-only crash, an ANR or Play Console paperwork.
---

# Android app health (Reacti)

Checks and fixes for the Android half of the Flutter app in `app/`. This is a
checklist skill: it tells you what to look at and how to judge it. How to write
the code, branch, test and merge is in the `clean-code-standards` skill; load
that first (CLAUDE.md non-negotiable 1). Talk to Achia in plain words.

## The Android side at a glance

| What | Where |
|---|---|
| Source manifest (not the whole truth: plugins merge in more) | `app/android/app/src/main/AndroidManifest.xml` |
| The permissions the built app really asks for, pinned | `app/android/permissions.allowlist` (diffed by CI) |
| Build config: compileSdk/targetSdk 36, minSdk 24, signing, staging switch | `app/android/app/build.gradle.kts` |
| AGP 8.9.1, Kotlin 2.1.0, google-services 4.3.15 | `app/android/settings.gradle.kts` |
| Gradle 8.12 | `app/android/gradle/wrapper/gradle-wrapper.properties` |
| Native code: MethodChannels `reacti/call_status`, `reacti/secure_screen`, `reacti/test_lab` | `app/android/app/src/main/kotlin/com/reacti/app/MainActivity.kt` |
| Shared clip maker (Media3 Transformer, face finder, gallery save) | `.../kotlin/com/reacti/app/ClipMaker.kt` (`reacti/clip_maker`) |
| Front-camera video mirroring, inside the camera plugin's package | `app/android/app/src/main/java/io/flutter/plugins/camerax/FrontVideoMirror.java` |
| Play release notes (uploaded by the release workflow) | `app/android/whatsnew/whatsnew-en-US` |
| App Links host files | `backend/public/.well-known/assetlinks.json` (+ `.staging`) |
| CI release build + permission diff + bundle checks | `.github/workflows/flutter-ci.yml`, job "Build Android (release)" |
| Real-phone device checks (5 free runs a day) | `.github/workflows/android-real-phones.yml` |
| Play bundle build and closed-test upload (main only) | `.github/workflows/android-release.yml` |
| Plans and paperwork | `docs/PLAN-android-quality-2026-11-12.md`, `docs/PLAN-android-and-play-store-2026-09-28.md`, `docs/CHECKLIST-android-device.md`, `docs/android/PLAY-STORE-PAPERWORK-DRAFT.md` |

Verify the numbers above before relying on them; they drift with upgrades.

## 1. Permissions and the merged manifest

The source manifest is not what ships. Plugins merge their own permissions and
components at build time, so judge the **built APK**:

1. CI's "Build Android (release)" job dumps the release APK's permissions with
   `aapt2 dump permissions` and diffs them against
   `app/android/permissions.allowlist`. Any added or dropped permission fails
   the job. Accepting a change means copying the `+` lines into the allowlist
   **in the same PR, with a sentence in the PR on why the app needs it.**
2. For each permission, ask: which feature needs it, is it the narrowest one,
   and does Play policy restrict it (see section 8)? Today's deliberate choices:
   - `CAMERA` and `RECORD_AUDIO` come from the camera plugin: the reaction is a
     video with sound. Camera hardware is `required="false"` (CI checks this) so
     Play does not hide the app from camera-less devices.
   - No media-library permission: the gallery uses the system Photo Picker.
     `READ_EXTERNAL_STORAGE` is stripped with `tools:node="remove"` because
     `photo_manager` would merge it back. Keep it that way.
   - `WRITE_EXTERNAL_STORAGE` only up to SDK 28 (gallery save in ClipMaker.kt).
   - `READ_CONTACTS` for finding friends (social friend matching).
   - The launcher badge permissions come from a badge plugin; harmless, pinned.
3. Runtime requests: never ask at launch (the lab checks "no permission prompt
   at launch"); explain first (the `CamMicPrimer` dialog in
   `app/lib/helpers/cam_mic_primer.dart` before the first reaction, the Find
   Friends screen before contacts); after a permanent denial, offer Open
   Settings instead of asking in a loop; re-check the grant each time instead of
   caching it.

## 2. Exported components, intents and invite links

- Only `MainActivity` is exported by the app itself (launcher + App Links).
  Plugins add services and receivers; inspect the built manifest with
  `aapt2 dump xmltree --file AndroidManifest.xml <apk>` (CI already does this
  for the invite hosts) and confirm every extra `exported="true"` belongs to a
  known plugin and is protected (a permission, or a system-only action).
- Anything new you add: `android:exported="false"` unless another app must
  reach it; `PendingIntent.FLAG_IMMUTABLE` by default; dynamic receivers
  registered as not exported (the `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` in
  the allowlist is androidx's mechanism for that on older SDKs).
- Invite links: `https://<inviteHost>/i/{code}` with `autoVerify`. Each build
  claims only its own host (`reacti.io` or `staging.reacti.io`, set by
  `inviteHost` in build.gradle.kts); when both apps claimed both hosts the
  staging app stole production links (PRs #426/#427). Flutter's own deep
  linking is off (`flutter_deeplinking_enabled=false`); `app_links` delivers
  links to `app/lib/features/invite/data/invite_deep_links.dart`.
- Treat the link as untrusted input: the code is only looked up on the server,
  never used to build a path, open a URL or launch another intent. The
  activity is `singleTop`, so a link can arrive while the app is open (the
  `onNewIntent` path); it must get the same handling as a cold start.
- On a phone: `adb shell pm get-app-links com.reacti.app` shows whether the
  host verified; `adb shell pm verify-app-links --re-verify com.reacti.app`
  retries. Verification needs the live `assetlinks.json` to list the Play
  signing key (`app/android/play-signing-key.sha256`), not only the upload key.

## 3. ANR audit

An ANR is the Android **main (platform) thread** blocked for about 5 seconds
on input, or a receiver/service over its time limit. In a Flutter app the Dart
UI thread is separate, so slow Dart code shows up as jank, not ANRs. ANR risk
lives in native code that runs on the main thread: **every MethodChannel
handler runs on the main thread unless it hands work off.**

Audit by the method in [references/anr-audit.md](references/anr-audit.md):
list candidates, prove the thread, prove it blocks, then grade. Known state:

- `ClipMaker.trackFace` reads video frames on a worker (`thread { }`) and
  posts the answer back with `main.post`: correct.
- `ClipMaker.addToGallery` copies the clip on the main thread; a `ponytail:`
  comment records that as a known ceiling (a few MB). Latent MEDIUM: move it
  off if saves ever stutter or clips grow.
- `MainActivity` channel handlers are cheap reads (audio mode, window flag).
- Play's bad-behaviour line is about 0.47% of daily users with an ANR (Android
  vitals); the plan's targets are in `docs/PLAN-android-quality-2026-11-12.md`.

## 4. R8 and keep rules

Flutter's Gradle plugin turns on R8 shrinking for release builds by default.
There is no `app/android/app/proguard-rules.pro` today and that is correct:
plugins ship their own consumer keep rules. Release-only crashes
(`ClassNotFoundException`, `NoSuchMethodError`, a plugin that works in debug
and dies in release) are where R8 problems show. CI builds the release APK and
bundle on every PR for exactly this reason.

Rules of thumb (detail and the anti-pattern list in
[references/r8-keep-rules.md](references/r8-keep-rules.md)):

- Fix with the **narrowest** rule for the one class reached by reflection,
  never `-dontobfuscate`, `-dontoptimize`, `-dontshrink` or a package-wide
  `-keep class x.** { *; }`.
- Before writing a rule, upgrade the plugin; most fixes live in its consumer
  rules.
- `FrontVideoMirror` and `ClipMaker` are referenced directly from
  `MainActivity`, so R8 keeps them; a camera plugin upgrade that renames the
  package-private class it extends fails "Build Android" at compile time,
  which is the intended alarm.

## 5. Edge-to-edge on Android 15 and newer

Reacti targets SDK 36, so Android draws the app **edge-to-edge with no opt-out**
(Android 15 enforced it for targetSdk 35; Android 16 removed the opt-out
attribute). The app draws behind the status bar and the navigation bar on
every screen. What that means in Flutter:

- Content must stay out of system areas: `Scaffold` + `AppBar` handle the top;
  screens without an AppBar need `SafeArea` or `MediaQuery.paddingOf(context)`;
  bottom buttons and the chat input need the bottom inset too (3-button
  navigation is tall).
- Keyboard: the manifest already has `windowSoftInputMode="adjustResize"`;
  the chat input relies on `Scaffold.resizeToAvoidBottomInset` or
  `MediaQuery.viewInsetsOf(context)`. Do not add both a manual inset and a
  Scaffold that already resizes (double padding).
- Bar colours: on Android 15+ the status and navigation bar **colours are
  ignored**; only icon brightness matters. `main.dart` sets icon brightness
  per theme with an `AnnotatedRegion<SystemUiOverlayStyle>`. Check icons stay
  readable in light and dark mode, on gesture and 3-button navigation.
- Play Console may warn about deprecated edge-to-edge APIs called by the
  Flutter engine or a plugin. That is a warning, not a rejection; the fix is
  a Flutter or plugin upgrade, not a patch in the app.

## 6. Camera: the CameraX backend and FrontVideoMirror

The `camera` plugin runs on CameraX on Android (`camera_android_camerax`).
Reacti does not talk to CameraX directly except in `FrontVideoMirror.java`,
which replaces the plugin's video-recorder builder to set
`MirrorMode.MIRROR_MODE_ON_FRONT_ONLY`. Notes:

- The patented silent reaction recorder builds its camera while the mirror
  switch is **off**, so it records exactly as before. Any change here is a
  change near the north-star flow: run the patent harness
  (`app/test/features/chat/widget/patent_flow_interactive_test.dart`) and the
  lab's `patent_loop_test`, and ask for a staging build when approved.
- CameraX builders are immutable: a builder or recording call that returns a
  new instance must be chained or reassigned, or the setting (audio,
  mirroring) is silently dropped.
- Keep `androidx.camera:*` in build.gradle.kts at or below the plugin's
  version, and Media3 equal to `video_player_android`'s (comments in the file
  say why). Check both after every `flutter pub upgrade`.
- The camera only works while the app is in the foreground (Android blocks
  background camera use). The recorder must stay tied to the opened media on
  screen: no foreground service, no capture after the app is backgrounded.
- Front-lens flash is a screen flash (no lamp exists); heat matters on cheap
  phones: one stream at a time, modest resolution, stop the camera promptly.
- Real-phone proof: `android_device_test.dart` on `android-real-phones.yml`
  (release candidates only; ask before using the daily quota).

## 7. AGP 9 upgrade (for when the repo moves off AGP 8.9.1)

Do not start this as a side task: it is a multi-step change on its own branch
with Achia's yes. The checklist (compatibility table, Flutter-specific traps,
verification) is in [references/agp-9-upgrade.md](references/agp-9-upgrade.md).
The gate is Flutter itself: the Flutter version pinned in the workflows
(`FLUTTER_VERSION`) and every plugin must support AGP 9 first.

## 8. Google Play check before submitting

Before a Play upload, walk
[references/play-policy-precheck.md](references/play-policy-precheck.md). It
covers the reaction recording disclosure (the highest-risk item), permissions
hygiene, Data safety, account deletion, reviewer access and target SDK. The
Play Console forms themselves are Achia's; draft answers live in
`docs/android/PLAY-STORE-PAPERWORK-DRAFT.md`.

## Commands that work here

```sh
cd app && flutter build apk --release          # what R8 and the permission diff see
cd app && flutter build appbundle --release    # what Play takes
cd app && flutter analyze && dart format --set-exit-if-changed .
cd app && flutter test test/features/chat/widget/patent_flow_interactive_test.dart
gh workflow run testing-lab.yml --ref <branch>  # the lab, on your branch
```

Release mapping files (for reading an obfuscated stack) land in
`app/build/app/outputs/mapping/release/` after a release build.

## Reacti rules that override this skill

- **Patent flow first.** Anything that touches the camera, recording trigger,
  blur/unblur, reaction upload or `mark-viewed` needs the end-to-end
  regression test (CLAUDE.md "North-star feature").
- **Branches and the lab.** Work on a branch, prove it in the testing lab,
  ask Achia before merging into develop and again before a staging build
  (docs/RULES.md rules 1 to 3).
- **Never run `android-release.yml` or anything that uploads to Play.** From
  main it uploads to the closed test and sends it for review; store releases
  are Achia's steps, after staging confirmation (rule 6).
- **Hand-written fakes** in Dart tests, never mockito/mocktail.
- **No long dashes** in user-facing text: Dart strings (enforced by
  `app/test/no_em_dashes_test.dart`, which scans `lib/` only) and also
  `app/android/whatsnew/*` and store copy, which no test scans; grep them.
- **Decision gates:** the recording consent/disclosure UX (DG1 in
  `NEEDS-ACHIA.md`), adding ML Kit, or a new permission are Achia's calls.
  Record, ask, do not decide.

Source: Adapted from android/skills performance/r8-analyzer, performance/anr-audit-and-fix, security/android-permissions-security, security/android-intent-security, play/play-policy-insights, camera/camerax, system/edge-to-edge, build-system/agp/agp-9-upgrade @ 3b5552a (Apache-2.0); changes: tailored to Reacti.

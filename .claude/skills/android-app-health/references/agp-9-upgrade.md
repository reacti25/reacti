# AGP 9 upgrade checklist (Reacti)

Today: AGP 8.9.1 and Kotlin Gradle plugin 2.1.0 in
`app/android/settings.gradle.kts`, Gradle 8.12 in
`app/android/gradle/wrapper/gradle-wrapper.properties`, JDK 17 in the CI
workflows, Kotlin DSL build files, `kotlin-android` applied in
`app/android/app/build.gradle.kts`.

This is a multi-step change. It lives on its own branch until everything
works (docs/RULES.md rule 5), proves itself in the testing lab and on real
phones, and merges into develop only with Achia's yes ("this ships with the
next release. OK?").

## 0. The gate: does Flutter support it yet?

A Flutter app does not choose its AGP freely. The Flutter Gradle plugin
(`dev.flutter.flutter-gradle-plugin`) and every plugin's own `build.gradle`
must work with AGP 9's new DSL and built-in Kotlin. Before touching a file:

- Read the release notes of the Flutter version pinned in the workflows
  (`FLUTTER_VERSION` in `flutter-ci.yml`, `testing-lab.yml`,
  `android-release.yml`) for AGP 9 support. If it is not supported, stop and
  tell Achia it waits for a Flutter upgrade.
- List the plugins with Android code (`app/pubspec.yaml`; camera, Firebase,
  local_auth, video_player, app_links, sentry_flutter, posthog and the rest) and
  check each one's support. One plugin that still uses the legacy variant API
  or applies `kotlin-android` itself can block the whole build.
- `flutter analyze --suggestions` reports Java/Gradle/AGP compatibility for
  the installed Flutter; run it as a first signal, not as proof.

## 1. Compatibility minimums for AGP 9.0

| Tool | Minimum | Today |
|---|---|---|
| Gradle | 9.1.0 | 8.12 |
| Kotlin Gradle plugin | 2.2.10 | 2.1.0 |
| JDK | 17 | 17 (CI) |
| SDK Build Tools | 36.0.0 | check the runner |
| Highest compileSdk | 36.1 | 36 |

AGP 9 uses NDK r28c by default; `build.gradle.kts` pins `ndkVersion`
explicitly, so keep that pin and re-check the 16 KB page check in CI
(`.github/scripts/android_bundle_checks.sh`).

## 2. Changes AGP 9 makes by default, and what each means here

| Default that flips | Reacti impact |
|---|---|
| `android.builtInKotlin=true` | Remove `id("kotlin-android")` from `app/build.gradle.kts` and the `org.jetbrains.kotlin.android` line from `settings.gradle.kts`; move `kotlinOptions { jvmTarget }` to the `kotlin { compilerOptions { } }` form. No kapt in the app module today. |
| `android.newDsl=true` (legacy `applicationVariants` gone) | The app module does not use variant APIs; the Flutter Gradle plugin and plugins might. Opt-out `android.newDsl=false` exists as a temporary bridge only. |
| `android.sdk.defaultTargetSdkToCompileSdkIfUnset=true` | No effect: `targetSdk = 36` is pinned on purpose. |
| `android.proguard.failOnMissingFiles=true` | A keep file named but missing fails the build (see `r8-keep-rules.md`). |
| `android.r8.strictFullModeForKeepRules=true` | `-keep class A` no longer keeps A's constructor. We have no app rules today. |
| `android.r8.optimizedResourceShrinking=true` | Re-check that `drawable/ic_notification` survives (CI checks it). |
| `android.enableAppCompileTimeRClass=true` | R fields are no longer constants: Kotlin `when` on `R.id.x` breaks. None in our code today. |
| `android.useAndroidX=true` | Already true. `android.enableJetifier=true` is still set: check whether any plugin still needs it; removing it speeds builds. |
| `android.uniquePackageNames=true` | Every library must have a distinct namespace; a clash is a plugin bug to report. |

Never add `android.disallowKotlinSourceSets=false`. Remove temporary opt-out
flags (`android.builtInKotlin`, `android.newDsl`, `android.uniquePackageNames`,
`android.enableAppCompileTimeRClass`) once the build passes without them.

## 3. Custom build logic

- `build.gradle.kts` uses `manifestPlaceholders`, `signingConfigs` and a
  `release` build type: all still in the new DSL.
- If a `BuildConfig` field is ever added, AGP 9 needs
  `buildFeatures { buildConfig = true }`, and String values must carry their
  own quotes (`"\"value\""`).
- Renaming outputs or other variant hooks move to `androidComponents { onVariants { } }`.

## 4. Verify (no `clean` needed)

1. `cd app && flutter build apk --release` and `flutter build appbundle --release`.
2. CI "Build Android (release)" green: permission diff unchanged, camera
   optional, notification icon present, bundle signature and 16 KB pages,
   staging build is a separate app, each app claims only its own invite host.
3. Testing lab green on the branch; `android-real-phones.yml` on a release
   candidate (camera clip with audio, selfie mirror), because
   `FrontVideoMirror.java` compiles against the camera plugin's internals.
4. The staging build on a real Android phone, confirmed by Achia, before any
   Play upload.

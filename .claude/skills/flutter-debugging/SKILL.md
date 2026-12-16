---
name: flutter-debugging
description: Diagnose and fix Reacti Flutter app (app/) failures. Covers layout errors (RenderFlex overflowed, unbounded height or width, ParentData misuse), runtime exceptions (TypeError from JSON or force-unwraps, LateInitializationError, setState after dispose, MissingPluginException, pending timers in tests), flutter analyze and dart fix, pub version conflicts, and native build breaks (a plugin needing a newer iOS SDK than CI's Xcode, merged Android permissions, 16 KB pages). Load when the app or a test throws, CI "Analyze & Test" or a build job is red, or flutter pub get fails.
---

# Flutter debugging for Reacti

Load `clean-code-standards` first. Audit before you act: reproduce the failure and
read the actual error before changing code. Every fix comes with a test that failed
before it (see `flutter-testing`).

## 1. Find the real error

* Read the FIRST exception, not the cascade. "RenderBox was not laid out" and
  "Null check operator used on a null value" in `RenderBox.size` are usually side
  effects of an earlier layout error above them in the log.
* Where to get logs:
  * a local test: `cd app && flutter test <file> --reporter expanded`;
  * CI: `gh run view <run-id> --log-failed`;
  * the testing lab: `gh run download <run-id> -n lab-android-logs-<shard>` (logcat,
    screenshots) or `-n lab-ios-logs-<shard>` (simulator screenshot, crash reports);
  * a real phone: ask Achia only for what she can see (a screenshot of the screen,
    the build number). Never ask her to paste logs that may contain tokens.

## 2. Layout errors

Flutter's rule: constraints go down, sizes go up, the parent sets position.

| Error text | Cause | Fix |
|---|---|---|
| `Vertical viewport was given unbounded height` | `ListView`/`GridView` inside a `Column` (or another unbounded parent) | wrap it in `Expanded`, or give it a height; `shrinkWrap` only for short lists |
| `An InputDecorator ... cannot have an unbounded width` | `TextField` directly in a `Row` | wrap the field in `Expanded` or `Flexible` |
| `A RenderFlex overflowed by N pixels` | a `Row`/`Column` child wants more room than exists | `Expanded`/`Flexible` on the child, `maxLines` + `overflow: TextOverflow.ellipsis` on text, or let it scroll |
| `Incorrect use of ParentDataWidget` | `Expanded`/`Flexible` not a direct child of a `Flex`; `Positioned` not a direct child of a `Stack` | move it to be the direct child |

Reacti specifics:

* Sizes use `flutter_screenutil` (`248.w`, `16.sp`). A fixed `.h` height around text
  overflows at large system text sizes; prefer `minHeight` constraints (see
  `flutter-accessibility`).
* `pumpInApp` (`test/support/widget_harness.dart`) wraps the widget in a
  `SingleChildScrollView`, so a vertical overflow can be hidden in a widget test. To
  catch one, pump the widget at phone size without the scroll view, or with a large
  `TextScaler`. Overflow in a test is reported as a test failure, so a test that
  pins the fix is easy once the overflow is reachable.
* RTL text: `lib/helpers/text_direction.dart` exists; check direction-sensitive
  padding (`EdgeInsetsDirectional`) when a layout breaks only for Hebrew text.

## 3. Runtime exceptions

| Symptom | Usual Reacti cause | Fix |
|---|---|---|
| `type 'Null' is not a subtype of type 'String'` / `'int'` | JSON field missing or null; a non-nullable read of `appData.read(...)` | parse with nullable types and a guard; reuse the model's `fromJson`; route a broken session to login instead of crashing |
| `Null check operator used on a null value` | a `!` on an id that can be null (optimistic or realtime messages) | guard and disable the action when the id is missing; do not add more `!` |
| `LateInitializationError` | a `late` field read before assignment, or `ScreenUtil` used without `ScreenUtilInit` | make it nullable and check, or initialise it earlier; never add `late` just to silence the analyzer |
| `setState() called after dispose()` / `Looking up a deactivated widget's ancestor` | an `await` finished after the screen closed | check `if (!mounted) return;` (or `context.mounted`) after every await that precedes `setState` or `context` use |
| `MissingPluginException` in a test | a plugin with no test implementation | install a platform fake or mocked channel (`test/support/`) |
| `A Timer is still pending even after the widget tree was disposed` | a video controller, debounce or retry timer in a test | install `FakeVideoPlayerPlatform`; inject the delay; pump past it |
| `PumpAndSettle timed out` | an endless animation (spinner, shimmer, video) | use `pump(Duration)` loops instead |

Dart rules to keep while fixing:

* Catch `Exception` types for recoverable failures (`DioException`, the app's
  `Failure`); never catch `Error` (`TypeError`, `StateError`): those are bugs to fix.
  Use `rethrow` to keep the stack trace.
* Give collection literals explicit types (`<int>[]`, `<String, dynamic>{}`) when the
  analyzer infers `dynamic`.
* Overriding with a narrower parameter type needs `covariant`; otherwise widen it.
* Analytics and other side channels must never break the main path: they already
  wrap themselves in `try { ... } catch (_) {}`; keep it that way when you touch them.

## 4. Static analysis

```sh
cd app
flutter analyze --no-pub            # what CI runs; must be clean
dart fix --dry-run                  # preview mechanical fixes
dart fix --apply                    # then review the diff: keep only files you meant to touch
dart format .
```

* Rules come from `app/analysis_options.yaml` (`package:flutter_lints/flutter.yaml`).
  Do not relax a rule or add an `exclude:` to get green.
* A line-level `// ignore: <code>` is a last resort and needs a why comment next to it.
* `dart fix --apply` can rewrite many files: a repo-wide sweep is its own PR, not a
  rider on a feature branch (ponytail pass, §6 of the standards).
* Keep your local SDK in step with CI. Compare `flutter --version` with
  `FLUTTER_VERSION` in `.github/workflows/flutter-ci.yml`; the local SDK has lagged
  CI before, and then format or analyze results differ from CI.

## 5. `flutter pub get` fails or a package will not resolve

* Read the solver output: it names the two constraints that cannot both hold.
* Inspect with `flutter pub deps --style=tree` and `flutter pub outdated`.
* Never delete the whole `pubspec.lock`: that silently upgrades everything. If one
  package is stuck or retracted, `flutter pub upgrade <that-package>` or remove only
  its block from the lock, then `flutter pub get`.
* Adding, upgrading or replacing a package downloads code: ask Achia first (RULES.md
  rule 21), and say in plain words why it is needed. Prefer what is already in
  `pubspec.lock` (several direct deps were promoted from transitive ones for that
  reason; see the comments in `app/pubspec.yaml`).
* Every pin gets a comment saying why and when to revisit it, as the existing pins
  of `connectivity_plus`, `device_info_plus`, `share_plus` and `pro_image_editor` do.

## 6. Native build breaks that local tests cannot see

`flutter analyze` and `flutter test` never compile iOS or Android native code. These
CI jobs do, so check them when a dependency or native file changes:

* **"Build iOS (no-codesign)"** in `flutter-ci.yml`, on the same Xcode runner as the
  TestFlight build (`runs-on: xcode-27` today). Known trap: a plugin whose iOS code
  calls an API from a newer SDK than CI's Xcode fails to compile, even behind
  `#available`. It happened with `connectivity_plus` 7.x, fixed by pinning 6.x. Fix by
  pinning the plugin to the last major that compiles, with a comment; do not try to
  change the runner yourself.
* **Raising the iOS deployment target** (Podfile `platform :ios, '16.0'`) or Android
  `minSdk` (24) drops users on older phones: that is Achia's decision, not a fix.
* **"Check merged permissions"** (Android release job): plugins merge permissions into
  the built APK. If a dependency change adds one, the job fails against
  `app/android/permissions.allowlist`. Find which package added it
  (`flutter pub deps`), and either remove it in the manifest with
  `tools:node="remove"` (as `READ_EXTERNAL_STORAGE` is) or get Achia's yes and update
  the allowlist.
* **"Check the app bundle (signature, 16 KB pages)"**: a plugin shipping native
  libraries not aligned for 16 KB pages fails here; upgrade or replace that plugin.
* Android toolchain lives in `app/android/settings.gradle.kts` (AGP 8.9.1, Kotlin
  2.1.0) and `app/android/app/build.gradle.kts` (compileSdk/targetSdk 36). Bumping
  these is its own change with its own lab run.
* The opposite trap: a package needing a newer Dart or Flutter than CI pins (see the
  `pro_image_editor` comment). Check a package's SDK constraint before adding it.
* Deeper Android issues (release-only crashes, R8, ANRs, native Kotlin/Java) are in
  `android-app-health`; TestFlight crashes and App Store checks in `ios-release-health`.

## 7. Reacti rules that override general advice

* Debug on a branch; the lab must pass there before any merge (rule 2).
* Never weaken TLS to "get past" a network error (`test/no_tls_override_test.dart`).
* Do not touch production servers or ask Achia for secrets while debugging.
* If the failure is in the patent flow (blur, recording, reaction upload,
  mark-viewed), the fix ships with the end-to-end tests listed in `flutter-testing`.
* No hot-reload-only verification: a fix is proven by a test and, for anything a
  person sees, by Achia on a staging build.

Source: Adapted from flutter/agent-plugins skills/flutter-fix-layout-issues, skills/dart-fix-runtime-errors, skills/dart-run-static-analysis, skills/dart-resolve-package-conflicts @ ff6d472 (BSD-3-Clause); changes: tailored to Reacti.

---
name: flutter-testing
description: Write and run tests for the Reacti Flutter app (app/). Covers pure Dart unit tests, widget tests with pumpInApp, hand-written fakes swapped in through global seams (api_access rx globals, reactionRecorder, chatRealtimeServiceFactory, FeatureFlags.debugInstance), the patent-flow harness, device journeys in app/integration_test run by the testing lab, and the coverage floor. Load when adding or fixing anything in app/test or app/integration_test, when a test hangs in pumpAndSettle, or before touching the reaction recording flow.
---

# Flutter testing, the Reacti way

Load `clean-code-standards` first. Its Part 1 §4 is the testing bar: tests for every
change, happy path plus edges plus errors, one behaviour per test, names that read
as sentences, deterministic. This skill is the "how" for `app/`.

## Pick the right kind of test

| What changed | Test kind | Where |
|---|---|---|
| Pure logic (parsing, reconciling, timing maths) | unit test, `package:flutter_test` `test()` | `app/test/<mirror of lib>/..._test.dart` |
| A data source (`rx.dart` / `api.dart` pair) | unit test with a fake api injected through the constructor | `app/test/features/<f>/data/rx_<name>/rx_test.dart` |
| A widget or bubble | widget test via `pumpInApp` | `app/test/features/<f>/presentation/widget/` |
| A whole screen (InboxScreen, GroupInboxScreen) | widget test with the global seams swapped | `app/test/features/<f>/presentation/` |
| A user journey on a real phone against a real server | device journey | `app/integration_test/<journey>_test.dart` |

Pure logic belongs in `lib/features/<f>/logic/` precisely so it can be unit tested
without widgets: see `lib/features/chat/logic/message_reconciler.dart` and its test
in `test/features/chat/logic/message_reconciler_test.dart`. If logic you need to test
sits inside a `StatefulWidget`, extracting it to `logic/` is usually the right first move.

## Commands (run from `app/`)

```sh
cd app
flutter test test/features/chat/logic/message_reconciler_test.dart      # one file
flutter test test/features/chat/widget/patent_flow_interactive_test.dart --name "tapping the blur"  # one case
flutter test --reporter expanded --coverage                             # everything, as CI runs it
dart format --set-exit-if-changed --output=none .                       # CI format gate
flutter analyze --no-pub                                                # CI analyze gate
```

CI ("Analyze & Test" in `.github/workflows/flutter-ci.yml`) also enforces a line
coverage floor (currently 35%, read from `coverage/lcov.info`). To check it locally in
Git Bash after a `--coverage` run:

```sh
awk -F: '/^LF:/{f+=$2} /^LH:/{h+=$2} END{printf "%.1f%%\n", (h/f)*100}' coverage/lcov.info
```

`flutter test --coverage` already writes `coverage/lcov.info`; do not add the
`coverage` package. Never lower the floor to pass; raise it when you can.

## Fakes, never a mocking package

The app has no mockito or mocktail and must not get one without Achia's yes. Write
a small fake class per test file (private, `_FakeX`) in one of three shapes:

1. **`implements` the real API class** and inject it through the constructor. Every
   rx data source accepts its api: `ViewInboxImageRx({ViewInboxImageApi? api, ...})`.
   Example: `_ThrowingViewInboxImageApi implements ViewInboxImageApi` in
   `test/features/chat/data/rx_view_inbox_image/rx_test.dart`.
2. **`extends` the real class** and override only the method under test, recording
   what it was called with. Example: `_FakeSendMessageRx extends SendMessageRx` in
   `test/features/chat/widget/patent_flow_interactive_test.dart`.
3. **Platform fakes** for plugins with no implementation under `flutter test`:
   `FakeVideoPlayerPlatform extends VideoPlayerPlatform with MockPlatformInterfaceMixin`
   (`test/support/fake_video_player_platform.dart`), or a mocked `MethodChannel`
   handler as `initTestSecureStorage()` does in `test/support/test_storage.dart`.

A good fake records `callCount`, the last arguments, and optionally appends to a
shared `List<String> log` so a test can assert ORDER (mark-viewed before record).
Give it a switch like `bool succeeds = true` to act out the failure path.

## The global-seam swap

Much of the app reads top-level mutable globals. Tests swap them for fakes and MUST
restore them. The pattern, from the patent harness:

```dart
late SendMessageRx originalSend;
late ReactionRecorder originalRecorder;

setUp(() async {
  await initTestGetStorage();          // GetStorage + locator, see test/support
  originalSend = api_access.sendMessageRx;
  originalRecorder = reactionRecorder;
  api_access.sendMessageRx = _FakeSendMessageRx();
  reactionRecorder = _FakeReactionRecorder();
});

tearDown(() {
  api_access.sendMessageRx = originalSend;
  reactionRecorder = originalRecorder;
});
```

Seams that exist today (verify before relying on one; new ones appear):

* `networks/api_access.dart`: every `*Rx` global (import it `as api_access`).
* `reactionRecorder`, `pendingReactions` (chat data), `videoSendCompressor`,
  `imageSendCompressor` (chat logic).
* `callStatus`, `clipMaker`, `faceFramings`, `secureScreen` (helpers).
* `chatRealtimeServiceFactory` with `test/support/fake_chat_realtime_service.dart`,
  whose `emit()` delivers a synthetic Pusher event to the screen.
* `FeatureFlags.debugInstance = FeatureFlags.withSource(_FlagSource(true))`, undone
  with `FeatureFlags.debugResetInstance()` (`lib/helpers/feature_flags.dart`).
* `AuthTokenStore.instance`, reset by `initTestSecureStorage()`.
* Analytics: register `FakeAnalyticsService` (`test/support/fake_analytics_service.dart`)
  in `locator`, unregistering first and again in `tearDown`.

When new code needs a seam, follow the existing shape: a documented top-level
variable or a `@visibleForTesting` setter, plus a doc line saying tests must restore it.
Do not add new global rx singletons just to make something testable (see
`flutter-architecture`); constructor injection is better where you control the class.

## Widget tests

* Pump through `pumpInApp(tester, widget, theme: AppTheme.light)` from
  `test/support/widget_harness.dart`. It supplies `ScreenUtilInit` (without it every
  `.w/.h/.sp` throws), `MaterialApp`, `Scaffold` and a scroll view. Pass the real
  theme when the widget reads `Theme.of` or `context.reacti`.
* Anything that calls `Get.snackbar` or the loading dialog needs `GetMaterialApp`
  with `navigatorKey: NavigationService.navigatorKey` (see `_wrap` in the patent
  harness).
* Find by `Key` or semantics before raw text; put a `Key` on test-critical widgets
  (`Key('sealed-media-card')`). User text is fine to find when it IS the behaviour
  (`find.text('Tap to open')`).
* **Prefer `pump()` and `pump(Duration)` over `pumpAndSettle()`.** Spinners, video
  players, the loading dialog and shimmer animate forever and make `pumpAndSettle`
  time out. Drain async chains with a short loop:
  `for (var i = 0; i < 10; i++) { await tester.pump(const Duration(milliseconds: 50)); }`.
  Never `pumpAndSettle` on the friend list.
* Real async work (image decoding, `controller.initialize`) runs outside fake time:
  wrap it in `await tester.runAsync(...)`.
* Phone-sized screens: set `tester.view.physicalSize` and `devicePixelRatio`, and
  `addTearDown(tester.view.resetPhysicalSize)` (as in `test/features/app_lock/app_lock_gate_test.dart`).
* Timers in pure logic: `fake_async` is a dev dependency; inject a delay function
  where possible (as `withSendRetry(..., delay:)` in `lib/features/chat/data/send_retry.dart`).
* A pending-timer failure on teardown usually means a video controller or plugin
  started a timer; install the platform fake.

## The patent flow (north star)

Any change to the blur/unblur transition, the recording trigger, reaction upload,
`mark-viewed`, or their broadcast events needs the end-to-end loop proven:

* `test/features/chat/widget/patent_flow_interactive_test.dart`: tap on the sealed
  card fires mark-viewed, then `reactionRecorder.record()`, then
  `sendMessageRx.sendMessage(type: 'reaction', replyToId: <original id>)`.
* `test/features/chat/presentation/inbox_screen_patent_flow_test.dart` and
  `group_inbox_screen_patent_flow_test.dart`: the same loop inside the full screens.
* `integration_test/patent_loop_test.dart`: the real app on a device, against a
  real test server, with the real front camera.

Keep all of them green; extend them when behaviour changes. A behaviour-preserving
change here still gets a staging build for Achia to confirm on her phone (rule 6).

## Device journeys (`app/integration_test/`)

Journeys log in seeded users (`smoke-a@reacti.test` and friends, `support/e2e_api.dart`),
script the other side through `E2eUser` over HTTP, and drive the real app with
`startLoggedIn`, `pumpUntilFound`, `waitFor`, `letPopupsFinish` (`support/`). What Dart
cannot do on the device (calls, links, offline, unlock) goes through
`askHost('<action>')`, which the lab scripts carry out with adb or simctl.

They need an emulator or simulator plus the throwaway server
(`.github/scripts/e2e_backend.sh`), so on Achia's Windows PC run them in the lab:

```sh
gh workflow run testing-lab.yml --ref <your-branch>
gh run list --workflow testing-lab.yml --branch <your-branch> --limit 1
gh run watch <run-id>        # foreground; background waiters get killed on low RAM
```

A new journey file must also be added to a shard's `journeys:` list in
`.github/workflows/testing-lab.yml` (Android and iPhone matrices), or it never runs.
The lab passing on the branch is required before any merge (RULES.md rule 2). A lab
job that ran and failed is a real failure: fix it, do not just rerun (rule 26).

Patterns for journeys: poll with `pumpUntilFound` instead of fixed sleeps; prove
outcomes on the server (`sender.conversation(...)`) rather than only on screen; end
with `letPopupsFinish` so a snackbar mid-animation does not fail the test. There is
no `test_driver/` and no `flutter drive`: journeys run with `flutter test
integration_test/<name>_test.dart` from the lab scripts.

## Reacti rules that override general Flutter advice

* No mockito/mocktail; no `enableFlutterDriverExtension()` in `lib/main.dart`.
* No user-facing string with a long dash (U+2014/U+2013), including semantics labels
  and test-visible copy: `test/no_em_dashes_test.dart` scans `lib/`.
* `test/no_tls_override_test.dart` must stay green.
* Never `skip:` a failing test, lower the coverage floor, or `continue-on-error` a
  required check to get a PR through.
* Work on a branch; prove it in the lab; ask Achia before merging into develop.

## Checklist before calling tests done

* The test fails without the change and passes with it.
* Every global you swapped is restored in `tearDown`.
* No `pumpAndSettle` on screens with endless animations.
* `dart format`, `flutter analyze --no-pub` and the full `flutter test --coverage` pass.
* Patent-path change: the three patent tests above are green, and the PR says so.

Source: Adapted from flutter/agent-plugins skills/flutter-add-widget-test, skills/flutter-add-integration-test, skills/dart-add-unit-test, skills/dart-collect-coverage @ ff6d472 (BSD-3-Clause), and VeryGoodOpenSource/vgv-ai-flutter-plugin plugin/skills/testing @ bebd978 (MIT); changes: tailored to Reacti.

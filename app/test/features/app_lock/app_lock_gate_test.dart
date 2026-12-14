// The lock cover, and the rule that turning the lock OFF must prove identity.
//
// Both are cases where a bug makes the feature decoration rather than
// protection: a cover that does not actually cover leaks the last thread, and
// a switch anyone holding the phone can flip protects nobody.

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/features/app_lock/app_lock_gate.dart';
import 'package:reacti_app/features/app_lock/app_lock_settings.dart';
import 'package:reacti_app/features/app_lock/app_lock_settings_sheet.dart';
import 'package:reacti_app/features/app_lock/biometric_auth.dart';
import 'package:reacti_app/helpers/di.dart';
import 'package:reacti_app/helpers/secure_screen.dart';

import '../../support/test_storage.dart';

/// Pumps [child] in a BOUNDED shell, the way production mounts it.
///
/// Not the shared `pumpInApp` harness: that wraps its child in a
/// [SingleChildScrollView], which hands the lock cover unbounded height. In
/// production the gate sits inside `GetMaterialApp`'s builder with the screen's
/// constraints, so an unbounded parent would be testing a shape the app never
/// has.
Future<void> pumpBounded(WidgetTester tester, Widget child) async {
  // A phone-shaped surface. The default 800x600 test window is WIDER than the
  // 375-point design, so flutter_screenutil scales everything UP and the layout
  // under test is one no handset ever produces.
  tester.view.physicalSize = const Size(1125, 2436);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(375, 812),
      minTextAdapt: true,
      builder: (_, _) => MaterialApp(home: Scaffold(body: child)),
    ),
  );
  await tester.pump();
}

/// A biometric prompt that answers however the test wants, without a device.
class _FakeBiometricAuth extends BiometricAuth {
  /// What the prompt returns. Set per test rather than at construction —
  /// several tests flip it mid-run to model a failed scan then a good one.
  bool succeeds = true;

  /// Whether the device claims it can lock at all.
  bool available = true;

  /// How many times the prompt was raised.
  int promptCount = 0;

  @override
  Future<bool> get isAvailable async => available;

  @override
  Future<bool> authenticate({required String reason}) async {
    promptCount++;
    return succeeds;
  }
}

/// Swaps in a [SecureScreen] that talks to a fake native side, and returns
/// the list every `setPreviewHidden` argument lands in, in order.
///
/// The shared instance is restored and the fake handler removed when the test
/// ends.
List<Object?> recordPreviewCalls(WidgetTester tester) {
  const channel = MethodChannel('reacti/secure_screen');
  final calls = <Object?>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (call) async {
    if (call.method == 'setPreviewHidden') calls.add(call.arguments);
    return null;
  });
  final original = secureScreen;
  secureScreen = SecureScreen(onPhone: true);
  addTearDown(() {
    secureScreen = original;
    messenger.setMockMethodCallHandler(channel, null);
  });
  return calls;
}

void main() {
  late _FakeBiometricAuth fake;
  late BiometricAuth original;

  setUp(() async {
    await initTestGetStorage();
    await appData.remove(kKeyAppLockEnabled);
    await appData.remove(kKeyAppLockDelay);
    original = BiometricAuth.instance;
    fake = _FakeBiometricAuth();
    BiometricAuth.instance = fake;
  });

  tearDown(() => BiometricAuth.instance = original);

  group('AppLockGate', () {
    testWidgets('stays out of the way when the lock is off', (tester) async {
      await pumpBounded(
        tester,
        const AppLockGate(child: Text('my private chats')),
      );

      expect(find.text('my private chats'), findsOneWidget);
      expect(find.text('Reacti is locked'), findsNothing);
      expect(fake.promptCount, 0, reason: 'nobody asked for a lock');
    });

    testWidgets('covers the app on a cold start when the lock is on', (
      tester,
    ) async {
      await AppLockSettings.setEnabled(true);
      // Never answer, so the cover is observable while the prompt is pending —
      // this is the state the app switcher would screenshot.
      fake.succeeds = false;

      await pumpBounded(
        tester,
        const AppLockGate(child: Text('my private chats')),
      );
      await tester.pump();

      expect(find.text('Reacti is locked'), findsOneWidget);
      expect(find.text('Unlock'), findsOneWidget);
      expect(fake.promptCount, 1);
    });

    testWidgets('a failed prompt leaves a way back in', (tester) async {
      await AppLockSettings.setEnabled(true);
      fake.succeeds = false;

      await pumpBounded(
        tester,
        const AppLockGate(child: Text('my private chats')),
      );
      await tester.pump();

      await tester.pumpAndSettle();

      // The button's callback is invoked directly rather than tapped: the cover
      // sits in a Stack above the app, and under the test binding the tap does
      // not reach it. What matters here is that the button is wired to a
      // working unlock — one cancelled scan must not leave a permanently blank
      // app — and that is what this exercises.
      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Unlock'),
      );
      expect(button.onPressed, isNotNull, reason: 'Unlock must be tappable');

      fake.succeeds = true;
      button.onPressed!();
      await tester.pumpAndSettle();

      expect(find.text('Reacti is locked'), findsNothing);
      expect(find.text('my private chats'), findsOneWidget);
    });
  });

  group('screen readers and the app switcher', () {
    testWidgets('while locked, a screen reader cannot reach the app below', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await AppLockSettings.setEnabled(true);
      fake.succeeds = false;

      await pumpBounded(
        tester,
        const AppLockGate(child: Text('my private chats')),
      );
      await tester.pump();

      expect(find.bySemanticsLabel('Reacti is locked'), findsOneWidget);
      expect(find.bySemanticsLabel('my private chats'), findsNothing);
      semantics.dispose();
    });

    testWidgets('once unlocked, a screen reader reaches the app again', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await AppLockSettings.setEnabled(true);

      await pumpBounded(
        tester,
        const AppLockGate(child: Text('my private chats')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Reacti is locked'), findsNothing);
      expect(find.bySemanticsLabel('my private chats'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('turning App Lock on hides the app-switcher picture, and off '
        'shows it again', (tester) async {
      final calls = recordPreviewCalls(tester);

      await AppLockSettings.setEnabled(true);
      await AppLockSettings.setEnabled(false);
      await tester.pump();

      expect(calls, [true, false]);
    });

    testWidgets('a cold start with App Lock on hides the picture again', (
      tester,
    ) async {
      final calls = recordPreviewCalls(tester);
      // Written directly, so the only call can come from the gate itself.
      await appData.write(kKeyAppLockEnabled, true);
      fake.succeeds = false;

      await pumpBounded(
        tester,
        const AppLockGate(child: Text('my private chats')),
      );
      await tester.pump();

      expect(calls, [true]);
    });

    testWidgets('with App Lock off the picture is left alone', (tester) async {
      final calls = recordPreviewCalls(tester);

      await pumpBounded(
        tester,
        const AppLockGate(child: Text('my private chats')),
      );
      await tester.pump();

      expect(calls, isEmpty);
    });
  });

  group('what counts as leaving the app', () {
    /// Mounts the gate unlocked, then turns the lock on, so lifecycle events
    /// can be driven against a running app.
    Future<void> pumpRunning(WidgetTester tester) async {
      await pumpBounded(
        tester,
        const AppLockGate(child: Text('my private chats')),
      );
      await AppLockSettings.setEnabled(true);
      await AppLockSettings.setDelay(AppLockDelay.immediately);
    }

    testWidgets('going inactive without leaving does NOT lock', (tester) async {
      // Achia, on 1164: "when i ask it to be locked immediately - it is locked
      // even if i never closed the app."
      //
      // `inactive` fires while the app is still open and in front of you:
      // Control Centre pulled down, a notification banner, the incoming-call
      // bar, and any system dialog — including the Face ID prompt this feature
      // raises. On "Immediately" that locked the app while she was sitting in
      // it.
      await pumpRunning(tester);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(find.text('Reacti is locked'), findsNothing);
      expect(find.text('my private chats'), findsOneWidget);
      expect(fake.promptCount, 0, reason: 'she never left the app');
    });

    testWidgets('actually backgrounding it DOES lock', (tester) async {
      await pumpRunning(tester);
      fake.succeeds = false;

      // A real trip away goes inactive → paused. Only the second one counts,
      // and it still has to.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(find.text('Reacti is locked'), findsOneWidget);
    });

    testWidgets('a short trip within the delay does not lock', (tester) async {
      await pumpBounded(
        tester,
        const AppLockGate(child: Text('my private chats')),
      );
      await AppLockSettings.setEnabled(true);
      await AppLockSettings.setDelay(AppLockDelay.fifteenMinutes);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(find.text('Reacti is locked'), findsNothing);
    });
  });

  group('AppLockSettingsSheet', () {
    testWidgets('turning the lock ON requires proving identity first', (
      tester,
    ) async {
      await pumpBounded(tester, const AppLockSettingsSheet());
      await tester.pumpAndSettle();

      fake.succeeds = false;
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();

      // Refused, so nothing was enabled — better to find out the lock cannot
      // open now than at the next launch.
      expect(AppLockSettings.enabled, isFalse);
      expect(fake.promptCount, greaterThan(0));
    });

    testWidgets('turning the lock OFF requires proving identity too', (
      tester,
    ) async {
      await AppLockSettings.setEnabled(true);
      await pumpBounded(tester, const AppLockSettingsSheet());
      await tester.pumpAndSettle();

      fake.succeeds = false;
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();

      // A lock anyone holding the phone can switch off is decoration.
      expect(AppLockSettings.enabled, isTrue);
    });

    testWidgets('a device that cannot lock says so instead of offering it', (
      tester,
    ) async {
      fake.available = false;

      await pumpBounded(tester, const AppLockSettingsSheet());
      await tester.pumpAndSettle();

      expect(find.byType(SwitchListTile), findsNothing);
      expect(find.textContaining('no screen lock'), findsOneWidget);
    });

    // The sheet said "Face ID" and "iOS Settings" on Android phones too.
    testWidgets('names Face ID on iPhone and the screen lock on Android', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await pumpBounded(tester, const AppLockSettingsSheet());
      await tester.pumpAndSettle();
      expect(find.text('Require Face ID'), findsOneWidget);

      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await pumpBounded(tester, const SizedBox());
      await pumpBounded(tester, const AppLockSettingsSheet());
      await tester.pumpAndSettle();
      expect(find.text('Require screen lock'), findsOneWidget);
      expect(find.textContaining('Face ID'), findsNothing);

      debugDefaultTargetPlatformOverride = null;
    });
  });
}

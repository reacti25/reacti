// Widget tests for the pre-login welcome screen (T4 of
// docs/PLAN-onboarding-walkthrough-2026-08-15.md), which replaced the
// three-slide onboarding carousel.
//
// The only real logic here is the first-run flag: if a button fails to
// clear kKeyIsFirstTime the app shows this screen on every launch forever,
// and if it clears the flag when opened from login as an explainer, a user
// who has not signed up yet silently loses their first-run routing.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/features/onboard/presentation/welcome_screen.dart';
import 'package:reacti_app/helpers/all_routes.dart';
import 'package:reacti_app/helpers/di.dart';
import 'package:reacti_app/helpers/navigation_service.dart';
import 'package:reacti_app/theme/app_theme.dart';

import '../../support/test_storage.dart';

/// Pumps [child] in the minimal shell the screen needs (ScreenUtil for the
/// `.h`/`.w` extensions, MaterialApp for theme and Navigator), in [theme].
/// Sizes the test surface like an iPhone 14, so the layout is the one a phone
/// sees rather than the default 800x600 landscape box.
void _phoneSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  ThemeData? theme,
}) async {
  _phoneSize(tester);
  await tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(375, 812),
      minTextAdapt: true,
      builder: (context, _) => MaterialApp(theme: theme, home: child),
    ),
  );
  await tester.pump();
}

void main() {
  setUp(() async {
    await initTestGetStorage();
    await appData.remove(kKeyIsFirstTime);
  });

  testWidgets('shows the one-line pitch and a way in', (tester) async {
    await _pump(tester, const WelcomeScreen());

    expect(find.textContaining('real reaction'), findsOneWidget);
    expect(find.text(WelcomeScreen.explainer), findsOneWidget);
    expect(find.text('Create account'), findsOneWidget);
    expect(find.text('I already have an account'), findsOneWidget);
  });

  testWidgets('the headline reads on the light canvas, not fixed white', (
    tester,
  ) async {
    await _pump(tester, const WelcomeScreen(), theme: AppTheme.light);

    final headline = tester.widget<Text>(find.text(WelcomeScreen.headline));
    expect(headline.style?.color, ReactiColors.light.textPrimary);
    final explainer = tester.widget<Text>(find.text(WelcomeScreen.explainer));
    expect(explainer.style?.color, ReactiColors.light.textSecondary);
  });

  testWidgets('each button ends first run and opens its own screen', (
    tester,
  ) async {
    _phoneSize(tester);
    const screens = {
      'Create account': 'signup screen',
      'I already have an account': 'login screen',
    };
    for (final MapEntry(key: label, value: screen) in screens.entries) {
      await appData.write(kKeyIsFirstTime, true);
      // A fresh app per button: the navigator is still on login otherwise.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(375, 812),
          builder:
              (_, _) => MaterialApp(
                navigatorKey: NavigationService.navigatorKey,
                routes: {
                  Routes.loginScreen: (_) => const Text('login screen'),
                  Routes.signupScreen: (_) => const Text('signup screen'),
                },
                home: const WelcomeScreen(),
              ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text(label));
      await tester.pumpAndSettle();

      expect(appData.read(kKeyIsFirstTime), isFalse, reason: label);
      expect(find.text(screen), findsOneWidget, reason: label);
    }
  });

  testWidgets('Back from Create account lands on login', (tester) async {
    _phoneSize(tester);
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(375, 812),
        builder:
            (_, _) => MaterialApp(
              navigatorKey: NavigationService.navigatorKey,
              routes: {
                Routes.loginScreen: (_) => const Text('login screen'),
                Routes.signupScreen: (_) => const Text('signup screen'),
              },
              home: const WelcomeScreen(),
            ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();
    NavigationService.navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();

    expect(find.text('login screen'), findsOneWidget);
  });

  testWidgets('opened from login it reads as an explainer, not a gate', (
    tester,
  ) async {
    await _pump(tester, const WelcomeScreen(fromLogin: true));

    expect(find.text('Got it'), findsOneWidget);
    expect(find.text('Create account'), findsNothing);
    expect(find.text('I already have an account'), findsNothing);
  });

  testWidgets('from login it leaves the first-run flag alone', (tester) async {
    await appData.write(kKeyIsFirstTime, true);

    await _pump(tester, const WelcomeScreen(fromLogin: true));
    await tester.tap(find.text('Got it'));
    await tester.pump();

    // Consuming the flag here would drop a not-yet-signed-up user out of
    // first-run routing just for re-reading the pitch.
    expect(appData.read(kKeyIsFirstTime), isTrue);
  });
}

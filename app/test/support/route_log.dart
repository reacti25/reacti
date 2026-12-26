// A widget-test shell for screens that open other screens.
//
// `pumpInApp` has no named routes and no app-wide navigator key, so anything
// that navigates, shows a toast or opens the loading dialog throws there.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:reacti_app/helpers/navigation_service.dart';
import 'package:reacti_app/theme/app_theme.dart';

/// Shows [home] on a 375x812 phone and returns the list that every route it
/// opens is added to, in order.
///
/// The opened screens are blank: a test checks which one opened and with what
/// arguments, not what it looks like.
Future<List<RouteSettings>> pumpWithRouteLog(
  WidgetTester tester,
  Widget home, {
  ThemeData? theme,
}) async {
  tester.view.physicalSize = const Size(1125, 2436);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final opened = <RouteSettings>[];
  await tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(375, 812),
      minTextAdapt: true,
      child: GetMaterialApp(
        navigatorKey: NavigationService.navigatorKey,
        theme: theme ?? AppTheme.light,
        home: home,
        onGenerateRoute: (settings) {
          opened.add(settings);
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const Scaffold(),
          );
        },
      ),
    ),
  );
  await tester.pump();
  return opened;
}

/// Runs the frames an async chain with a loading dialog needs.
///
/// Not `pumpAndSettle`: the dialog's spinner never settles.
Future<void> drain(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Lets a toast leave the screen, so its timer does not outlive the test.
Future<void> letToastFinish(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 10));
  await tester.pump(const Duration(seconds: 2));
}

/// Checks tap sizes, labels and contrast of what is on screen.
///
/// [tapTarget] is Android's 48 unless given. A screen with the app's shared
/// text fields passes [iOSTapTargetGuideline]: those are 44 tall everywhere.
Future<void> expectAccessible(
  WidgetTester tester, {
  AccessibilityGuideline tapTarget = androidTapTargetGuideline,
}) async {
  final handle = tester.ensureSemantics();
  await tester.pump();
  await expectLater(tester, meetsGuideline(tapTarget));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
  handle.dispose();
}

// Verifies the Settings screen groups preferences by intent and isolates the
// destructive actions (Log Out / Delete Account) at the bottom.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/profile/presentation/settings_screen.dart';
import 'package:reacti_app/theme/app_theme.dart';

void main() {
  testWidgets('groups settings and isolates logout/delete', (tester) async {
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(375, 812),
        builder:
            (_, _) => MaterialApp(
              theme: AppTheme.light,
              home: const SettingsScreen(),
            ),
      ),
    );
    await tester.pump();

    // Grouped section headers.
    for (final group in ['ACCOUNT', 'PRIVACY', 'PREFERENCES', 'ABOUT & DATA']) {
      expect(find.text(group), findsOneWidget);
    }
    // Representative rows land in the right place.
    expect(find.text('Change Password'), findsOneWidget);
    expect(find.text('Read Receipts'), findsOneWidget);
    expect(find.text('Appearance'), findsOneWidget);
    // The in-app sounds switch now lives on the Notifications page.
    expect(find.text('Notifications'), findsOneWidget);
    expect(find.text('Last Seen and Online'), findsOneWidget);
    expect(find.text('Usage Data'), findsOneWidget);
    // Destructive actions moved off the profile page into Settings.
    expect(find.text('Log Out'), findsOneWidget);
    expect(find.text('Delete Account'), findsOneWidget);
  });

  /// Pumps the Settings screen in light mode.
  Future<void> pumpSettings(WidgetTester tester) async {
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(375, 812),
        builder:
            (_, _) => MaterialApp(
              theme: AppTheme.light,
              home: const SettingsScreen(),
            ),
      ),
    );
    await tester.pump();
  }

  // Log Out used to be the lime primary button and ran on the first tap.
  testWidgets('Log Out asks first, and Cancel leaves the screen as it was', (
    tester,
  ) async {
    await pumpSettings(tester);

    await tester.ensureVisible(find.text('Log Out'));
    await tester.tap(find.text('Log Out'));
    await tester.pumpAndSettle();
    expect(find.text('Log out of Reacti?'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Log out of Reacti?'), findsNothing);
    expect(find.byType(SettingsScreen), findsOneWidget);
  });

  testWidgets('Delete Account is drawn in the error colour and asks with a '
      'destructive confirm', (tester) async {
    await pumpSettings(tester);

    final label = tester.widget<Text>(find.text('Delete Account'));
    expect(label.style!.color, ReactiColors.light.error);

    await tester.ensureVisible(find.text('Delete Account'));
    await tester.tap(find.text('Delete Account'));
    await tester.pumpAndSettle();
    expect(find.text('Delete your account?'), findsOneWidget);
    expect(
      tester.widget<Text>(find.text('Delete account')).style!.color,
      ReactiColors.light.error,
    );
  });
}

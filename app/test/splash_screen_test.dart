// The splash screen: logo and tagline, readable in both modes.
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/splash_screen.dart';
import 'package:reacti_app/theme/app_theme.dart';

void main() {
  for (final (name, theme, colors) in [
    ('light', AppTheme.light, ReactiColors.light),
    ('dark', AppTheme.dark, ReactiColors.dark),
  ]) {
    // The tagline was always white, so it vanished on the light page.
    testWidgets('the tagline takes the $name text colour', (tester) async {
      // A whole screen: pumped as the app's home, not inside the harness's
      // scrolling body.
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(375, 812),
          builder:
              (context, _) =>
                  MaterialApp(theme: theme, home: const SplashScreen()),
        ),
      );
      await tester.pump();

      final tagline = tester.widget<Text>(find.byType(Text));
      expect(tagline.style!.color, colors.textPrimary);
    });
  }
}

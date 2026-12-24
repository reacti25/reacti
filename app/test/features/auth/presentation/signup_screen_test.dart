// Locks the "why did the sign-up form not send" signal.
//
// When someone taps "Sign Up" and a rule stops the form, the app sends one
// `signup_form_blocked` event naming the topmost rule that failed. Only the
// rule's name goes out, never what the person typed. Without this we cannot
// see where people give up on the form.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:reacti_app/analytics/analytics_service.dart';
import 'package:reacti_app/analytics/events.dart';
import 'package:reacti_app/features/auth/presentation/signup/signup_screen.dart';
import 'package:reacti_app/helpers/di.dart';
import 'package:reacti_app/provider/auth_provider.dart';
import 'package:reacti_app/theme/app_theme.dart';

import '../../../support/fake_analytics_service.dart';

/// Pumps the sign-up screen with the pieces it reads from above it: the
/// screen-size scaler, the theme and the terms-accepted state.
Future<void> _pumpSignup(WidgetTester tester) async {
  await tester.pumpWidget(
    ChangeNotifierProvider<AuthProvider>(
      create: (_) => AuthProvider(),
      child: ScreenUtilInit(
        designSize: const Size(375, 812),
        builder:
            (_, _) =>
                MaterialApp(theme: AppTheme.light, home: const SignupScreen()),
      ),
    ),
  );
  await tester.pump();
}

/// Scrolls to the "Sign Up" button and taps it.
Future<void> _tapSignUp(WidgetTester tester) async {
  final button = find.text('Sign Up').last;
  await tester.ensureVisible(button);
  await tester.pump();
  await tester.tap(button);
  await tester.pump();
}

void main() {
  late FakeAnalyticsService analytics;

  setUp(() {
    analytics = FakeAnalyticsService();
    if (locator.isRegistered<AnalyticsService>()) {
      locator.unregister<AnalyticsService>();
    }
    locator.registerSingleton<AnalyticsService>(analytics);
  });

  tearDown(() {
    if (locator.isRegistered<AnalyticsService>()) {
      locator.unregister<AnalyticsService>();
    }
  });

  /// An empty form is stopped by its first field, and that is the one rule
  /// reported, even though every field below it fails too.
  testWidgets('an empty form reports the topmost rule that stopped it', (
    tester,
  ) async {
    await _pumpSignup(tester);

    await _tapSignUp(tester);

    expect(analytics.countOf(Events.signupFormBlocked), 1);
    expect(analytics.last!.props[Props.reason], 'first_name_missing');
  });

  /// Once the fields above are fine, the next failing rule is the one
  /// reported, and the typed value never travels with it.
  testWidgets('a bad email is reported by rule name, not by what was typed', (
    tester,
  ) async {
    await _pumpSignup(tester);
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Dana');
    await tester.enterText(fields.at(1), 'Levi');
    await tester.enterText(fields.at(2), 'not-an-email');

    await _tapSignUp(tester);

    expect(analytics.countOf(Events.signupFormBlocked), 1);
    expect(analytics.last!.props[Props.reason], 'email_invalid');
    expect(analytics.last!.props.values, isNot(contains('not-an-email')));
  });
}

// The sign-up code screen: "Resend code" waits, then asks for a new code and
// says what happened. The screen had no way to get a second code.
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/auth/data/resend_signup_code_api.dart';
import 'package:reacti_app/features/auth/presentation/signup_verify_otp/signup_verify_otp_screen.dart';
import 'package:reacti_app/theme/app_theme.dart';

/// A fake [ResendSignupCodeApi] that records the emails and answers [sent].
class _FakeResendApi implements ResendSignupCodeApi {
  /// Whether the server "sent" a new code.
  bool sent = true;

  /// The email of each resend request, in order.
  final emails = <String>[];

  @override
  Future<bool> resend(String email) async {
    emails.add(email);
    return sent;
  }
}

void main() {
  late _FakeResendApi api;

  setUp(() => api = _FakeResendApi());

  Future<void> pumpScreen(WidgetTester tester) async {
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(375, 812),
        builder:
            (_, _) => MaterialApp(
              theme: AppTheme.light,
              home: SignupVerifyOtpScreen(
                email: 'dana@example.com',
                resendApi: api,
              ),
            ),
      ),
    );
    await tester.pump();
  }

  /// Lets the whole wait before a resend pass, a second at a time.
  Future<void> passTheWait(WidgetTester tester) async {
    for (var i = 0; i < SignupVerifyOtpScreen.resendWait.inSeconds; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
  }

  TextButton resendButton(WidgetTester tester) =>
      tester.widget<TextButton>(find.byKey(const Key('resend-code')));

  testWidgets('"Resend code" is off and counts down at first', (tester) async {
    await pumpScreen(tester);

    expect(resendButton(tester).onPressed, isNull);
    expect(find.text('Resend code in 30 s'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Resend code in 29 s'), findsOneWidget);
  });

  testWidgets('after the wait it asks for a new code, says so and waits '
      'again', (tester) async {
    await pumpScreen(tester);
    await passTheWait(tester);
    expect(find.text('Resend code'), findsOneWidget);

    await tester.tap(find.byKey(const Key('resend-code')));
    await tester.pump();

    expect(api.emails, ['dana@example.com']);
    expect(find.text('We sent you a new code.'), findsOneWidget);
    expect(resendButton(tester).onPressed, isNull);
  });

  testWidgets('a resend the server refuses tells the person to sign up '
      'again', (tester) async {
    api.sent = false;
    await pumpScreen(tester);
    await passTheWait(tester);

    await tester.tap(find.byKey(const Key('resend-code')));
    await tester.pump();

    expect(
      find.text("Couldn't send a new code. Go back and sign up again."),
      findsOneWidget,
    );
  });
}

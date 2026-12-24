// Tests for SocialDetailsScreen: what a new Google or Apple account must fill
// in, what is sent, and where each answer leads.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/auth/data/social_login.dart';
import 'package:reacti_app/features/auth/data/social_proof.dart';
import 'package:reacti_app/features/auth/model/login_response.dart';
import 'package:reacti_app/features/auth/presentation/social_details/social_details_screen.dart';
import 'package:reacti_app/features/auth/presentation/widget/date_of_birth_field.dart';
import 'package:reacti_app/helpers/all_routes.dart';
import 'package:reacti_app/theme/app_theme.dart';

import '../../../support/route_log.dart';
import '../../../support/test_storage.dart';

const _proof = SocialProof(provider: SocialProvider.apple, idToken: 'token');
const _firstName = Key('social-first-name');
const _lastName = Key('social-last-name');
const _continue = Key('social-details-continue');

void main() {
  late List<SocialDetails?> sent;

  setUp(() async {
    await initTestGetStorage();
    sent = [];
  });

  /// The screen, with the server giving [answer].
  Widget screen({
    SocialLoginResult? answer,
    String? firstName = 'Maya',
    String? lastName = 'Levi',
  }) => SocialDetailsScreen(
    proof: _proof,
    firstName: firstName,
    lastName: lastName,
    login: (proof, {details}) async {
      expect(proof, _proof);
      sent.add(details);
      return answer!;
    },
  );

  /// Picks the date the calendar opens on, 25 years ago.
  Future<void> pickBirthday(WidgetTester tester) async {
    await tester.tap(find.byType(DateOfBirthField));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
  }

  /// Picks a birthday, accepts the terms and continues.
  Future<void> fillAndSend(WidgetTester tester) async {
    await pickBirthday(tester);
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.byKey(_continue));
    await drain(tester);
  }

  testWidgets('sends the names and the birthday, then opens the @name screen', (
    tester,
  ) async {
    final opened = await pumpWithRouteLog(
      tester,
      screen(
        answer: SocialSignedIn(
          LoginResponse(
            data: Data.fromJson({
              'username': '@maya',
              'can_pick_username': true,
            }),
          ),
        ),
      ),
    );
    await fillAndSend(tester);

    final now = DateTime.now();
    expect(sent.single!.firstName, 'Maya');
    expect(sent.single!.lastName, 'Levi');
    expect(
      sent.single!.dateOfBirth,
      formatDob(DateTime(now.year - 25, now.month, now.day)),
    );
    expect(opened.single.name, Routes.signupUsernameRoute);
    expect(opened.single.arguments, {'suggested': 'maya'});
  });

  testWidgets('an empty last name is left out', (tester) async {
    await pumpWithRouteLog(
      tester,
      screen(answer: const SocialLoginFailed('No'), lastName: null),
    );
    await fillAndSend(tester);

    expect(sent.single!.lastName, isNull);
    await letToastFinish(tester);
  });

  testWidgets('a missing name and birthday stop the form', (tester) async {
    await pumpWithRouteLog(tester, screen(firstName: null));
    await tester.enterText(find.byKey(_lastName), 'L');
    await tester.tap(find.byKey(_continue));
    await tester.pump();

    expect(find.text('First name required'), findsOneWidget);
    expect(find.text('At least 2 letters, or leave it empty'), findsOneWidget);
    expect(find.text('Date of birth required'), findsOneWidget);
    expect(sent, isEmpty);
  });

  testWidgets('a one-letter first name is refused', (tester) async {
    await pumpWithRouteLog(tester, screen());
    await tester.enterText(find.byKey(_firstName), 'M ');
    await tester.tap(find.byKey(_continue));
    await tester.pump();

    expect(find.text('At least 2 letters'), findsOneWidget);
    expect(sent, isEmpty);
  });

  testWidgets('the terms must be accepted first', (tester) async {
    await pumpWithRouteLog(tester, screen());
    await pickBirthday(tester);
    await tester.tap(find.byKey(_continue));
    await drain(tester);

    expect(
      find.text('You must accept the terms and conditions to proceed.'),
      findsOneWidget,
    );
    expect(sent, isEmpty);
    await letToastFinish(tester);
  });

  for (final (name, answer, message) in [
    (
      'a refusal shows the reason',
      const SocialLoginFailed('Too many'),
      'Too many',
    ),
    (
      'a server that ignores the details is not a dead button',
      const SocialNeedsDetails(),
      'Something went wrong. Please try again.',
    ),
  ]) {
    testWidgets(name, (tester) async {
      final opened = await pumpWithRouteLog(tester, screen(answer: answer));
      await fillAndSend(tester);

      expect(find.text(message), findsOneWidget);
      expect(opened, isEmpty);
      await letToastFinish(tester);
    });
  }

  testWidgets('fits at double text size', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpWithRouteLog(tester, screen());

    expect(tester.takeException(), isNull);
  });

  for (final (name, theme) in [
    ('light', AppTheme.light),
    ('dark', AppTheme.dark),
  ]) {
    testWidgets('is readable and easy to tap in $name mode', (tester) async {
      await pumpWithRouteLog(tester, screen(), theme: theme);
      await expectAccessible(tester, tapTarget: iOSTapTargetGuideline);
    });
  }
}

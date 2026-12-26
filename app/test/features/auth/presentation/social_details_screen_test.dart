// Tests for SocialDetailsScreen: what a new Google or Apple account must fill
// in, what is sent, and where each answer leads.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/analytics/analytics_service.dart';
import 'package:reacti_app/analytics/events.dart';
import 'package:reacti_app/features/auth/data/social_login.dart';
import 'package:reacti_app/features/auth/data/social_proof.dart';
import 'package:reacti_app/features/auth/model/login_response.dart';
import 'package:reacti_app/features/auth/presentation/social_details/social_details_screen.dart';
import 'package:reacti_app/features/auth/presentation/widget/date_of_birth_field.dart';
import 'package:reacti_app/helpers/all_routes.dart';
import 'package:reacti_app/helpers/di.dart';
import 'package:reacti_app/theme/app_theme.dart';

import '../../../support/fake_analytics_service.dart';
import '../../../support/route_log.dart';
import '../../../support/test_storage.dart';

const _proof = SocialProof(provider: SocialProvider.apple, idToken: 'token');
const _firstName = Key('social-first-name');
const _lastName = Key('social-last-name');
const _username = Key('social-username');
const _continue = Key('social-details-continue');

void main() {
  late List<SocialDetails?> sent;
  late FakeAnalyticsService analytics;

  setUp(() async {
    await initTestGetStorage();
    sent = [];
    analytics = FakeAnalyticsService();
    if (locator.isRegistered<AnalyticsService>()) {
      locator.unregister<AnalyticsService>();
    }
    locator.registerSingleton<AnalyticsService>(analytics);
  });

  tearDown(() => locator.unregister<AnalyticsService>());

  /// A finished sign-up, as the server answers it.
  SocialSignedIn signedIn() =>
      SocialSignedIn(LoginResponse(data: Data.fromJson({'username': '@maya'})));

  /// The screen, with the server giving [answer].
  Widget screen({
    SocialLoginResult? answer,
    String? firstName = 'Maya',
    String? lastName = 'Levi',
    String? username = 'maya_levi',
  }) => SocialDetailsScreen(
    proof: _proof,
    firstName: firstName,
    lastName: lastName,
    username: username,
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

  testWidgets('one Continue sends everything and enters the app', (
    tester,
  ) async {
    final opened = await pumpWithRouteLog(tester, screen(answer: signedIn()));
    await fillAndSend(tester);

    final now = DateTime.now();
    expect(sent.single!.firstName, 'Maya');
    expect(sent.single!.lastName, 'Levi');
    expect(sent.single!.username, 'maya_levi');
    expect(
      sent.single!.dateOfBirth,
      formatDob(DateTime(now.year - 25, now.month, now.day)),
    );
    expect(opened.single.name, Routes.navigationScreen);
    expect(
      analytics.propsOf(Events.signupUsernamePicked),
      containsPair(Props.changed, false),
    );
  });

  testWidgets('a name the provider gave is not asked for again', (
    tester,
  ) async {
    await pumpWithRouteLog(tester, screen());

    expect(find.byKey(_firstName), findsNothing);
    expect(find.byKey(_lastName), findsNothing);
  });

  testWidgets('a typed @name is sent in small letters, without the @', (
    tester,
  ) async {
    await pumpWithRouteLog(tester, screen(answer: signedIn()));
    await tester.enterText(find.byKey(_username), ' @Maya.L ');
    await fillAndSend(tester);

    expect(sent.single!.username, 'maya.l');
    expect(
      analytics.propsOf(Events.signupUsernamePicked),
      containsPair(Props.changed, true),
    );
  });

  for (final name in ['', 'ab', '1maya', 'maya levi']) {
    testWidgets('the @name "$name" stops the form', (tester) async {
      await pumpWithRouteLog(tester, screen());
      await tester.enterText(find.byKey(_username), name);
      await fillAndSend(tester);

      expect(sent, isEmpty);
    });
  }

  testWidgets(
    'a taken @name is said in the server\'s words, and can be fixed',
    (tester) async {
      final opened = await pumpWithRouteLog(
        tester,
        screen(answer: const SocialLoginFailed('That @name is taken.')),
      );
      await fillAndSend(tester);

      expect(find.text('That @name is taken.'), findsOneWidget);
      expect(find.byKey(_username), findsOneWidget);
      expect(opened, isEmpty);
      expect(analytics.countOf(Events.signupUsernamePicked), 0);
      await letToastFinish(tester);
    },
  );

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
    await pumpWithRouteLog(tester, screen(firstName: null));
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
    // The longest form: the provider gave no name.
    await pumpWithRouteLog(tester, screen(firstName: null));

    expect(tester.takeException(), isNull);
  });

  for (final (name, theme) in [
    ('light', AppTheme.light),
    ('dark', AppTheme.dark),
  ]) {
    testWidgets('is readable and easy to tap in $name mode', (tester) async {
      await pumpWithRouteLog(tester, screen(firstName: null), theme: theme);
      await expectAccessible(tester, tapTarget: iOSTapTargetGuideline);
    });
  }
}

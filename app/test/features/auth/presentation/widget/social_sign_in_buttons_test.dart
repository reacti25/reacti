// Tests for SocialSignInButtons: which buttons show and where each answer leads.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/auth/data/social_login.dart';
import 'package:reacti_app/features/auth/data/social_proof.dart';
import 'package:reacti_app/features/auth/model/login_response.dart';
import 'package:reacti_app/features/auth/presentation/widget/social_sign_in_buttons.dart';
import 'package:reacti_app/helpers/all_routes.dart';
import 'package:reacti_app/helpers/feature_flags.dart';
import 'package:reacti_app/theme/app_theme.dart';

import '../../../../support/route_log.dart';
import '../../../../support/test_storage.dart';

/// Answers every flag with [on].
class _FlagSource implements FlagSource {
  _FlagSource(this.on);

  final bool on;

  @override
  bool? cached(String key) => on;

  @override
  Future<void> reload(Iterable<String> keys) async {}
}

const _proof = SocialProof(provider: SocialProvider.google, idToken: 'token');
const _google = Key('continue-with-google');
const _apple = Key('continue-with-apple');

/// A finished sign-in; [isNew] makes it an account that was just created.
SocialSignedIn _signedIn({required bool isNew}) => SocialSignedIn(
  LoginResponse(
    data: Data.fromJson({'username': '@maya', 'can_pick_username': isNew}),
  ),
);

void main() {
  setUp(() async {
    await initTestGetStorage();
    FeatureFlags.debugInstance = FeatureFlags.withSource(_FlagSource(true));
  });

  tearDown(FeatureFlags.debugResetInstance);

  /// The buttons, with the provider and the server played by the test.
  Widget buttons({
    Future<SocialProof?> Function(SocialProvider)? ask,
    SocialLoginResult? answer,
    bool googleReady = true,
  }) => Scaffold(
    body: SocialSignInButtons(
      ask: ask ?? (_) async => _proof,
      login: (_) async => answer!,
      googleReady: googleReady,
    ),
  );

  testWidgets('nothing shows while the switch is off', (tester) async {
    FeatureFlags.debugInstance = FeatureFlags.withSource(_FlagSource(false));
    await pumpWithRouteLog(tester, buttons());

    expect(find.byType(OutlinedButton), findsNothing);
    expect(find.text('or'), findsNothing);
  });

  testWidgets('nothing shows when no company can work here', (tester) async {
    await pumpWithRouteLog(tester, buttons(googleReady: false));

    expect(find.byType(OutlinedButton), findsNothing);
    expect(find.text('or'), findsNothing);
  });

  testWidgets(
    'Android offers Google only',
    (tester) async {
      await pumpWithRouteLog(tester, buttons());

      expect(find.byKey(_google), findsOneWidget);
      expect(find.byKey(_apple), findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'an iPhone offers Apple above Google',
    (tester) async {
      await pumpWithRouteLog(tester, buttons());

      expect(
        tester.getTopLeft(find.byKey(_apple)).dy,
        lessThan(tester.getTopLeft(find.byKey(_google)).dy),
      );
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets('a known account goes straight to the chats', (tester) async {
    final opened = await pumpWithRouteLog(
      tester,
      buttons(answer: _signedIn(isNew: false)),
    );
    await tester.tap(find.byKey(_google));
    await drain(tester);

    expect(opened.map((route) => route.name), [Routes.navigationScreen]);
  });

  testWidgets('an account that was just made picks its @name', (tester) async {
    final opened = await pumpWithRouteLog(
      tester,
      buttons(answer: _signedIn(isNew: true)),
    );
    await tester.tap(find.byKey(_google));
    await drain(tester);

    expect(opened.single.name, Routes.signupUsernameRoute);
    expect(opened.single.arguments, {'suggested': 'maya'});
  });

  testWidgets('a new person goes on to the birthday screen', (tester) async {
    final opened = await pumpWithRouteLog(
      tester,
      buttons(
        answer: const SocialNeedsDetails(firstName: 'Maya', lastName: 'Levi'),
      ),
    );
    await tester.tap(find.byKey(_google));
    await drain(tester);

    expect(opened.single.name, Routes.socialDetailsRoute);
    expect(opened.single.arguments, {
      'proof': _proof,
      'firstName': 'Maya',
      'lastName': 'Levi',
    });
  });

  testWidgets('a refusal shows the reason and stays here', (tester) async {
    final opened = await pumpWithRouteLog(
      tester,
      buttons(answer: const SocialLoginFailed('Log in with your password')),
    );
    await tester.tap(find.byKey(_google));
    await drain(tester);

    expect(find.text('Log in with your password'), findsOneWidget);
    expect(opened, isEmpty);
    await letToastFinish(tester);
  });

  testWidgets('a broken sign-in window says which company it was', (
    tester,
  ) async {
    await pumpWithRouteLog(
      tester,
      buttons(ask: (_) async => throw Exception('secret detail')),
    );
    await tester.tap(find.byKey(_google));
    await drain(tester);

    expect(
      find.text('Could not reach Google. Please try again.'),
      findsOneWidget,
    );
    expect(find.textContaining('secret detail'), findsNothing);
    await letToastFinish(tester);
  });

  testWidgets('the buttons are off while a window is open, then back on', (
    tester,
  ) async {
    final sheet = Completer<SocialProof?>();
    var asked = 0;
    final opened = await pumpWithRouteLog(
      tester,
      buttons(
        ask: (_) {
          asked++;
          return sheet.future;
        },
      ),
    );
    await tester.tap(find.byKey(_google));
    await tester.pump();
    await tester.tap(find.byKey(_google), warnIfMissed: false);
    expect(asked, 1);

    // The person closed the window: no error, no new screen.
    sheet.complete(null);
    await drain(tester);
    expect(
      tester.widget<OutlinedButton>(find.byKey(_google)).onPressed,
      isNotNull,
    );
    expect(opened, isEmpty);
  });

  testWidgets(
    'fits at double text size',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpWithRouteLog(tester, buttons());

      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  for (final (name, theme) in [
    ('light', AppTheme.light),
    ('dark', AppTheme.dark),
  ]) {
    testWidgets(
      'is readable and easy to tap in $name mode',
      (tester) async {
        await pumpWithRouteLog(tester, buttons(), theme: theme);
        await expectAccessible(tester);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );
  }
}

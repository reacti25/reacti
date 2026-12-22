// Notifications are asked after the first send on a fresh install, never
// at launch; "Not now" waits, asks once more, then stops. People who had the
// app before are not asked again.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/analytics/analytics_service.dart';
import 'package:reacti_app/analytics/events.dart';
import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/helpers/di.dart';
import 'package:reacti_app/helpers/navigation_service.dart';
import 'package:reacti_app/helpers/push_primer.dart';

import '../support/fake_analytics_service.dart';
import '../support/test_storage.dart';

void main() {
  late FakeAnalyticsService analytics;

  setUp(() async {
    await initTestGetStorage();
    await appData.remove(kKeyPushPrimerDue);
    await appData.remove(kKeyPushPrimerNotNowAt);
    await appData.remove(kKeyIsLoggedIn);
    analytics = FakeAnalyticsService();
    if (locator.isRegistered<AnalyticsService>()) {
      locator.unregister<AnalyticsService>();
    }
    locator.registerSingleton<AnalyticsService>(analytics);
  });

  tearDown(() => locator.unregister<AnalyticsService>());

  test('a fresh install skips the launch question', () {
    expect(PushPrimer.deferOnFreshInstall(), isTrue);
    expect(appData.read(kKeyPushPrimerDue), isTrue);
  });

  test('someone who had the app before is asked at launch as always', () async {
    await appData.write(kKeyIsLoggedIn, true);
    expect(PushPrimer.deferOnFreshInstall(), isFalse);
  });

  Future<void> pumpApp(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      navigatorKey: NavigationService.navigatorKey,
      home: const SizedBox(),
    ),
  );

  final question = find.text('Want to know when their reaction is back?');

  Future<void> send(WidgetTester tester) async {
    PushPrimer.afterSend();
    await tester.pumpAndSettle();
  }

  testWidgets('"Not now" waits, and never brings the launch question back', (
    tester,
  ) async {
    await appData.write(kKeyPushPrimerDue, true);
    await pumpApp(tester);
    await send(tester);
    expect(question, findsOneWidget);

    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    await send(tester);

    expect(question, findsNothing);
    expect(PushPrimer.deferOnFreshInstall(), isTrue);
    expect(
      analytics.propsOf(Events.pushPrimerAnswered)![Props.decision],
      'not_now',
    );
  });

  testWidgets('after the snooze it asks one last time, then never again', (
    tester,
  ) async {
    await appData.write(kKeyPushPrimerDue, true);
    final longAgo =
        DateTime.now().subtract(PushPrimer.snooze).millisecondsSinceEpoch;
    await appData.write(kKeyPushPrimerNotNowAt, longAgo);
    await pumpApp(tester);
    await send(tester);
    expect(question, findsOneWidget);

    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    await appData.write(kKeyPushPrimerNotNowAt, longAgo);
    await send(tester);

    expect(question, findsNothing);
    expect(appData.read(kKeyPushPrimerDue), isFalse);
    expect(PushPrimer.deferOnFreshInstall(), isTrue);
  });

  testWidgets('"Turn on" is the end of the question', (tester) async {
    await appData.write(kKeyPushPrimerDue, true);
    await pumpApp(tester);
    await send(tester);

    await tester.tap(find.byKey(const Key('push-primer-yes')));
    await tester.pumpAndSettle();

    expect(appData.read(kKeyPushPrimerDue), isFalse);
    expect(
      analytics.propsOf(Events.pushPrimerAnswered)![Props.decision],
      'yes',
    );
  });
}

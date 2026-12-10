// Notifications are asked after the first send on a fresh install, never
// at launch; people who had the app before are not asked again.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/helpers/di.dart';
import 'package:reacti_app/helpers/navigation_service.dart';
import 'package:reacti_app/helpers/push_primer.dart';

import '../support/test_storage.dart';

void main() {
  setUp(() async {
    await initTestGetStorage();
    await appData.remove(kKeyPushPrimerDue);
    await appData.remove(kKeyIsLoggedIn);
  });

  test('a fresh install skips the launch question', () {
    expect(PushPrimer.deferOnFreshInstall(), isTrue);
    expect(appData.read(kKeyPushPrimerDue), isTrue);
  });

  test('someone who had the app before is asked at launch as always', () async {
    await appData.write(kKeyIsLoggedIn, true);
    expect(PushPrimer.deferOnFreshInstall(), isFalse);
  });

  testWidgets('after the first send it offers once', (tester) async {
    await appData.write(kKeyPushPrimerDue, true);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: NavigationService.navigatorKey,
        home: const SizedBox(),
      ),
    );
    PushPrimer.afterSend();
    await tester.pumpAndSettle();
    expect(
      find.text('Want to know when their reaction is back?'),
      findsOneWidget,
    );

    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    PushPrimer.afterSend();
    await tester.pumpAndSettle();
    expect(
      find.text('Want to know when their reaction is back?'),
      findsNothing,
    );
    expect(PushPrimer.deferOnFreshInstall(), isFalse);
  });
}

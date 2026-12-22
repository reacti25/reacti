// WhatsApp's Notifications page: server switches load and save, the
// in-app sounds switch is this phone's own, and Reset turns all back on.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/analytics/analytics_service.dart';
import 'package:reacti_app/analytics/events.dart';
import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/features/profile/presentation/notification_settings_screen.dart';
import 'package:reacti_app/helpers/di.dart';

import '../../../support/fake_analytics_service.dart';
import '../../../support/test_storage.dart';
import '../../../support/widget_harness.dart';

void main() {
  setUp(() async {
    await initTestGetStorage();
    await appData.remove(kKeySoundHapticsEnabled);
  });

  Future<void> tapKey(WidgetTester tester, String key) async {
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  bool on(WidgetTester tester, String key) =>
      tester.widget<SwitchListTile>(find.byKey(Key(key))).value;

  Future<List<Map<String, bool>>> pump(
    WidgetTester tester, {
    bool saves = true,
    bool pushAllowed = true,
  }) async {
    final saved = <Map<String, bool>>[];
    await pumpInApp(
      tester,
      SizedBox(
        height: 600,
        child: NotificationSettingsScreen(
          load: () async => {'reactions': false},
          save: (c) async {
            saved.add(c);
            return saves;
          },
          pushAllowed: () async => pushAllowed,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return saved;
  }

  testWidgets('shows the saved switches and saves a change', (tester) async {
    final saved = await pump(tester);
    expect(on(tester, 'notify-reactions'), isFalse);
    expect(on(tester, 'notify-messages'), isTrue);

    await tapKey(tester, 'notify-preview');

    expect(saved, [
      {'preview': false},
    ]);
    expect(on(tester, 'notify-preview'), isFalse);
  });

  testWidgets('a failed save puts the switch back', (tester) async {
    await pump(tester, saves: false);
    await tapKey(tester, 'notify-messages');
    expect(on(tester, 'notify-messages'), isTrue);
  });

  testWidgets('in-app sounds stay on this phone; Reset turns all on', (
    tester,
  ) async {
    final saved = await pump(tester);
    await tapKey(tester, 'notify-in-app-sounds');
    expect(appData.read(kKeySoundHapticsEnabled), isFalse);
    expect(saved, isEmpty);

    await tapKey(tester, 'notify-reset');
    expect(appData.read(kKeySoundHapticsEnabled), isTrue);
    expect(saved.single.values.every((v) => v), isTrue);
    expect(on(tester, 'notify-reactions'), isTrue);
  });

  testWidgets('says so when the phone blocks notifications', (tester) async {
    await pump(tester, pushAllowed: false);
    expect(find.byKey(const Key('notify-off-card')), findsOneWidget);
    expect(find.byKey(const Key('notify-open-settings')), findsOneWidget);
  });

  testWidgets('no card while notifications are allowed', (tester) async {
    await pump(tester);
    expect(find.byKey(const Key('notify-off-card')), findsNothing);
  });

  testWidgets('a saved change is counted, a failed one is not', (tester) async {
    final analytics = FakeAnalyticsService();
    locator.registerSingleton<AnalyticsService>(analytics);
    addTearDown(() => locator.unregister<AnalyticsService>());

    await pump(tester);
    await tapKey(tester, 'notify-preview');
    final props = analytics.propsOf(Events.notificationSettingChanged)!;
    expect(props[Props.setting], 'preview');
    expect(props[Props.enabled], false);

    await pump(tester, saves: false);
    await tapKey(tester, 'notify-messages');
    expect(analytics.countOf(Events.notificationSettingChanged), 1);
  });
}

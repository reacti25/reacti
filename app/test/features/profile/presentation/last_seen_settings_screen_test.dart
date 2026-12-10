// WhatsApp's "Last seen and online" page: choices save and are remembered.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/features/profile/presentation/last_seen_settings_screen.dart';
import 'package:reacti_app/helpers/di.dart';

import '../../../support/test_storage.dart';
import '../../../support/widget_harness.dart';

void main() {
  setUp(() async {
    await initTestGetStorage();
    await appData.remove(kKeyLastSeenPrivacy);
    await appData.remove(kKeyOnlinePrivacy);
  });

  testWidgets('picking Nobody saves both choices and remembers them', (
    tester,
  ) async {
    final saved = <(String, String)>[];
    await pumpInApp(
      tester,
      // A full page inside the harness's scroll view needs a fixed height.
      SizedBox(
        height: 600,
        child: LastSeenSettingsScreen(
          save: (lastSeen, online) async {
            saved.add((lastSeen, online));
            return true;
          },
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('last-seen-nobody')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('online-same')));
    await tester.pumpAndSettle();

    expect(saved, [('nobody', 'friends'), ('nobody', 'same')]);
    expect(appData.read(kKeyLastSeenPrivacy), 'nobody');
    expect(appData.read(kKeyOnlinePrivacy), 'same');
  });
}

// The badge (and the tray clear at zero) is cosmetic: it must never throw,
// even where the plugins are missing, as in tests.

import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/helpers/app_badge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('setting or clearing the badge never throws', () async {
    await expectLater(AppBadge.set(3), completes);
    await expectLater(AppBadge.set(0), completes);
  });
}

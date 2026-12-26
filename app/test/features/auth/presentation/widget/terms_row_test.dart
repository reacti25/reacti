// Tests for TermsRow: ticking the box and opening the terms.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/auth/presentation/widget/terms_row.dart';
import 'package:reacti_app/helpers/all_routes.dart';
import 'package:reacti_app/theme/app_theme.dart';

import '../../../../support/route_log.dart';

void main() {
  late int toggles;

  setUp(() => toggles = 0);

  /// The row alone on a screen.
  Widget row({bool accepted = false}) =>
      Scaffold(body: TermsRow(accepted: accepted, onToggle: () => toggles++));

  testWidgets('a tap on the box toggles once', (tester) async {
    await pumpWithRouteLog(tester, row());
    await tester.tap(find.byType(Checkbox));

    expect(toggles, 1);
  });

  testWidgets('a tap on the sentence toggles too', (tester) async {
    await pumpWithRouteLog(tester, row());
    final line = find.textContaining('I agree with', findRichText: true);
    await tester.tapAt(tester.getTopLeft(line) + const Offset(5, 5));

    expect(toggles, 1);
  });

  testWidgets('the box shows what the screen says', (tester) async {
    await pumpWithRouteLog(tester, row(accepted: true));

    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
  });

  testWidgets('the link opens the terms and does not tick the box', (
    tester,
  ) async {
    final opened = await pumpWithRouteLog(tester, row());
    await tester.tapOnText(find.textRange.ofSubstring('Terms & Conditions'));
    await tester.pumpAndSettle();

    expect(opened.map((route) => route.name), [Routes.termsRoute]);
    expect(toggles, 0);
  });

  testWidgets('fits at double text size', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpWithRouteLog(tester, row());

    expect(tester.takeException(), isNull);
  });

  for (final (name, theme) in [
    ('light', AppTheme.light),
    ('dark', AppTheme.dark),
  ]) {
    testWidgets('is readable and easy to tap in $name mode', (tester) async {
      await pumpWithRouteLog(tester, row(), theme: theme);
      await expectAccessible(tester);
    });
  }
}

// The two looks of the shared row action pill, in both themes.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/common_widget/pill_button.dart';
import 'package:reacti_app/theme/app_theme.dart';

import '../support/widget_harness.dart';

/// The fill of the pill's [Material] and the colour of its [label].
({Color? fill, Color? ink}) _colours(WidgetTester tester, String label) {
  final material = tester.widget<Material>(
    find.ancestor(of: find.text(label), matching: find.byType(Material)).first,
  );
  final text = tester.widget<Text>(find.text(label));
  return (fill: material.color, ink: text.style?.color);
}

void main() {
  for (final (name, theme, tokens) in [
    ('dark', AppTheme.dark, ReactiColors.dark),
    ('light', AppTheme.light, ReactiColors.light),
  ]) {
    group('$name theme', () {
      testWidgets('primary is the lime fill with black text', (tester) async {
        await pumpInApp(
          tester,
          PillButton.primary(label: 'Accept', onPressed: () {}),
          theme: theme,
        );
        final c = _colours(tester, 'Accept');
        expect(c.fill, tokens.brandFill);
        expect(c.ink, tokens.onBrandFill);
      });

      testWidgets('quiet is a grey fill with grey text', (tester) async {
        await pumpInApp(
          tester,
          PillButton.quiet(label: 'Decline', onPressed: () {}),
          theme: theme,
        );
        final c = _colours(tester, 'Decline');
        expect(c.fill, tokens.surfaceVariant);
        expect(c.ink, tokens.textSecondary);
      });
    });
  }

  testWidgets('a tap calls onPressed', (tester) async {
    var taps = 0;
    await pumpInApp(
      tester,
      PillButton.primary(label: 'Add friend', onPressed: () => taps++),
      theme: AppTheme.dark,
    );
    await tester.tap(find.text('Add friend'));
    expect(taps, 1);
  });

  testWidgets('is 34 tall (scaled) so it stays easy to hit', (tester) async {
    await pumpInApp(
      tester,
      PillButton.quiet(label: 'Cancel', onPressed: () {}),
      theme: AppTheme.dark,
    );
    expect(tester.getSize(find.byType(PillButton)).height, closeTo(34.r, 0.01));
  });
}

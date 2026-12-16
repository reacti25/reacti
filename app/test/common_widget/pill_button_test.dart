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

  testWidgets('is drawn 34 tall (scaled), inside a tap area at least 48 '
      'high', (tester) async {
    await pumpInApp(
      tester,
      PillButton.quiet(label: 'Cancel', onPressed: () {}),
      theme: AppTheme.dark,
    );
    final drawn = find.descendant(
      of: find.byType(PillButton),
      matching: find.byType(Material),
    );
    expect(tester.getSize(drawn).height, closeTo(34.r, 0.01));
    expect(
      tester.getSize(find.byType(PillButton)).height,
      greaterThanOrEqualTo(48),
    );
  });

  testWidgets('a tap just above the drawn pill still counts, and the target '
      'is at least 48 high', (tester) async {
    tester.view.physicalSize = const Size(1125, 2436);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final semantics = tester.ensureSemantics();
    var taps = 0;
    await pumpInApp(
      tester,
      Center(
        child: PillButton.quiet(label: 'Decline', onPressed: () => taps++),
      ),
      theme: AppTheme.light,
    );

    final pill = find.descendant(
      of: find.byType(PillButton),
      matching: find.byType(Material),
    );
    expect(tester.getSize(pill).height, lessThan(40), reason: 'look unchanged');
    await tester.tapAt(tester.getTopLeft(pill) + const Offset(20, -4));
    expect(taps, 1);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    semantics.dispose();
  });
}

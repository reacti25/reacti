// The iOS Settings-style grouped card and its rows, used by Profile and
// Settings.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/common_widget/settings_group.dart';
import 'package:reacti_app/common_widget/settings_row.dart';
import 'package:reacti_app/theme/app_theme.dart';

import '../support/widget_harness.dart';

/// A group of [titles], each row recording its taps into [taps].
Widget _group(List<String> titles, List<String> taps) => SettingsGroup(
  title: 'PRIVACY',
  children: [
    for (final t in titles)
      SettingsRow(title: t, materialIcon: Icons.lock, onTap: () => taps.add(t)),
  ],
);

void main() {
  testWidgets('one card, the title above it, a hairline between rows', (
    tester,
  ) async {
    await pumpInApp(
      tester,
      _group(['App Lock', 'Settings', 'Help'], []),
      theme: AppTheme.dark,
    );

    expect(find.text('PRIVACY'), findsOneWidget);
    // Three rows share one card: two separators, none above the first.
    expect(find.byType(Divider), findsNWidgets(2));
    final card = tester.widget<Container>(
      find
          .ancestor(of: find.text('App Lock'), matching: find.byType(Container))
          .last,
    );
    expect((card.decoration! as BoxDecoration).color, ReactiColors.dark.card);
  });

  testWidgets('each row has a chevron and taps its own action', (tester) async {
    final taps = <String>[];
    await pumpInApp(
      tester,
      _group(['App Lock', 'Settings'], taps),
      theme: AppTheme.dark,
    );

    expect(find.byIcon(Icons.chevron_right_rounded), findsNWidgets(2));
    await tester.tap(find.text('Settings'));
    expect(taps, ['Settings']);
  });

  testWidgets('row text and icon read in light mode', (tester) async {
    await pumpInApp(tester, _group(['App Lock'], []), theme: AppTheme.light);

    final title = tester.widget<Text>(find.text('App Lock'));
    expect(title.style?.color, ReactiColors.light.textPrimary);
    final icon = tester.widget<Icon>(find.byIcon(Icons.lock));
    expect(icon.color, ReactiColors.light.textSecondary);
  });

  // Lime is kept for a screen's one main action (design review 2026-12-20),
  // so the icon is a plain grey glyph with no coloured tile behind it.
  for (final (name, theme, colors) in [
    ('light', AppTheme.light, ReactiColors.light),
    ('dark', AppTheme.dark, ReactiColors.dark),
  ]) {
    testWidgets('the icon is grey with no tile on $name', (tester) async {
      await pumpInApp(tester, _group(['App Lock'], []), theme: theme);

      expect(
        tester.widget<Icon>(find.byIcon(Icons.lock)).color,
        colors.textSecondary,
      );
      final boxes = tester.widgetList<Container>(
        find.ancestor(
          of: find.byIcon(Icons.lock),
          matching: find.byType(Container),
        ),
      );
      for (final box in boxes) {
        final color = (box.decoration as BoxDecoration?)?.color;
        expect(color, isNot(colors.brandFill));
        expect(color, isNot(colors.surfaceVariant));
      }
    });
  }

  testWidgets('a value shows before the chevron, and none without one', (
    tester,
  ) async {
    await pumpInApp(
      tester,
      SettingsGroup(
        title: 'PRIVACY',
        children: [
          SettingsRow(
            title: 'Read Receipts',
            materialIcon: Icons.done_all,
            value: 'On',
            onTap: () {},
          ),
          SettingsRow(title: 'Help', materialIcon: Icons.help, onTap: () {}),
        ],
      ),
    );

    final value = find.byKey(const Key('settings-row-value'));
    expect(value, findsOneWidget);
    expect(tester.widget<Text>(value).data, 'On');
    expect(
      tester.getTopRight(value).dx,
      lessThanOrEqualTo(
        tester.getTopLeft(find.byIcon(Icons.chevron_right_rounded).first).dx +
            0.01,
      ),
    );
  });
}

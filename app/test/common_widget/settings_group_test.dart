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

  testWidgets('row text reads in light mode', (tester) async {
    await pumpInApp(tester, _group(['App Lock'], []), theme: AppTheme.light);

    final title = tester.widget<Text>(find.text('App Lock'));
    expect(title.style?.color, ReactiColors.light.textPrimary);
    final icon = tester.widget<Icon>(find.byIcon(Icons.lock));
    expect(icon.color, ReactiColors.light.onBrandFill);
  });

  /// The colour of the rounded tile behind the lock icon.
  Color tileOf(WidgetTester tester) =>
      (tester
                  .widget<Container>(
                    find
                        .ancestor(
                          of: find.byIcon(Icons.lock),
                          matching: find.byType(Container),
                        )
                        .first,
                  )
                  .decoration!
              as BoxDecoration)
          .color!;

  testWidgets('icon tile is lime on light, so the brand shows on white', (
    tester,
  ) async {
    await pumpInApp(tester, _group(['App Lock'], []), theme: AppTheme.light);

    expect(tileOf(tester), ReactiColors.light.brandFill);
  });

  testWidgets('icon tile stays grey with a lime glyph on dark', (tester) async {
    await pumpInApp(tester, _group(['App Lock'], []), theme: AppTheme.dark);

    expect(tileOf(tester), ReactiColors.dark.surfaceVariant);
    expect(
      tester.widget<Icon>(find.byIcon(Icons.lock)).color,
      ReactiColors.dark.brandAccent,
    );
  });
}

// The iOS-style segmented control used by the Friends and Requests screens.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/common_widget/segmented_tab_bar.dart';
import 'package:reacti_app/theme/app_theme.dart';

/// Pumps the control over a two-page [TabBarView] in [theme].
Future<void> _pump(WidgetTester tester, ThemeData theme) async {
  await tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(375, 812),
      builder:
          (_, _) => MaterialApp(
            theme: theme,
            home: const DefaultTabController(
              length: 2,
              child: Scaffold(
                body: Column(
                  children: [
                    SegmentedTabBar(labels: ['Friends', 'Contacts']),
                    Expanded(
                      child: TabBarView(
                        children: [Text('friends page'), Text('contacts page')],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('shows one segment per label', (tester) async {
    await _pump(tester, AppTheme.dark);
    expect(find.text('Friends'), findsOneWidget);
    expect(find.text('Contacts'), findsOneWidget);
  });

  testWidgets('tapping a segment switches the page', (tester) async {
    await _pump(tester, AppTheme.dark);
    expect(find.text('friends page'), findsOneWidget);

    await tester.tap(find.text('Contacts'));
    await tester.pumpAndSettle();

    expect(find.text('contacts page'), findsOneWidget);
  });

  for (final (name, theme, tokens, track, thumb) in [
    (
      'dark',
      AppTheme.dark,
      ReactiColors.dark,
      ReactiColors.dark.card,
      ReactiColors.dark.outline,
    ),
    (
      'light',
      AppTheme.light,
      ReactiColors.light,
      ReactiColors.light.surfaceVariant,
      ReactiColors.light.card,
    ),
  ]) {
    testWidgets('$name: a grey track, a raised thumb, no lime', (tester) async {
      await _pump(tester, theme);

      final box = tester.widget<Container>(
        find
            .ancestor(of: find.byType(TabBar), matching: find.byType(Container))
            .first,
      );
      expect((box.decoration! as BoxDecoration).color, track);
      final bar = tester.widget<TabBar>(find.byType(TabBar));
      expect((bar.indicator! as BoxDecoration).color, thumb);
      expect(bar.labelColor, tokens.textPrimary);
      expect(bar.unselectedLabelColor, tokens.textSecondary);
    });
  }
}

// Widget tests for CountBadge: the lime count pill used by the chat-list
// unread badge and the Requests tab badge.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/common_widget/count_badge.dart';
import 'package:reacti_app/theme/app_theme.dart';

import '../support/widget_harness.dart';

void main() {
  /// The badge's pill container.
  Finder pillFinder() => find.descendant(
    of: find.byType(CountBadge),
    matching: find.byType(Container),
  );

  /// The badge's pill decoration.
  BoxDecoration pill(WidgetTester tester) =>
      tester.widget<Container>(pillFinder()).decoration as BoxDecoration;

  testWidgets('shows the count on a lime pill with black text', (tester) async {
    await pumpInApp(tester, const CountBadge(count: 3), theme: AppTheme.dark);

    expect(find.text('3'), findsOneWidget);
    expect(pill(tester).color, ReactiColors.dark.brandFill);
    expect(
      tester.widget<Text>(find.text('3')).style?.color,
      ReactiColors.dark.onBrandFill,
    );
  });

  testWidgets('renders nothing for zero', (tester) async {
    await pumpInApp(tester, const CountBadge(count: 0));
    expect(find.text('0'), findsNothing);
    expect(pillFinder(), findsNothing);
  });

  testWidgets('renders nothing for a negative count', (tester) async {
    await pumpInApp(tester, const CountBadge(count: -2));
    expect(pillFinder(), findsNothing);
  });

  testWidgets('caps large counts at 99+', (tester) async {
    await pumpInApp(tester, const CountBadge(count: 140));
    expect(find.text('99+'), findsOneWidget);
  });

  testWidgets('draws a ring only when a border colour is given', (
    tester,
  ) async {
    await pumpInApp(tester, const CountBadge(count: 1));
    expect(pill(tester).border, isNull);

    await pumpInApp(
      tester,
      const CountBadge(count: 1, borderColor: Color(0xFF1C1C1E)),
    );
    expect((pill(tester).border as Border).top.color, const Color(0xFF1C1C1E));
  });

  test('label is the number up to 99, then 99+', () {
    expect(CountBadge.label(1), '1');
    expect(CountBadge.label(99), '99');
    expect(CountBadge.label(100), '99+');
  });
}

// WhatsApp's "N unread messages" line: which message it sits above, and
// its words.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/presentation/widget/unread_divider.dart';

import '../../../../support/widget_harness.dart';

void main() {
  // Newest first; `true` = from the other person.
  final thread = [(1, true), (2, false), (3, true), (4, true), (5, false)];

  int? first(int count) => firstUnreadId<(int, bool)>(
    thread,
    count,
    fromOthers: (m) => m.$2,
    idOf: (m) => m.$1,
  );

  test('sits above the oldest unread message, skipping my own', () {
    expect(first(1), 1);
    expect(first(2), 3);
    expect(first(3), 4);
  });

  test('none when nothing is unread or it is not loaded', () {
    expect(first(0), isNull);
    expect(first(9), isNull);
  });

  testWidgets('says how many, one or many', (tester) async {
    await pumpInApp(tester, const UnreadDivider(count: 1));
    expect(find.text('1 unread message'), findsOneWidget);
    await pumpInApp(tester, const UnreadDivider(count: 4));
    expect(find.text('4 unread messages'), findsOneWidget);
  });

  testWidgets('is a small pill in the middle, not a band across the screen', (
    tester,
  ) async {
    await pumpInApp(tester, const UnreadDivider(count: 2));
    final pill = tester.getRect(
      find.ancestor(
        of: find.text('2 unread messages'),
        matching: find.byType(Container),
      ),
    );
    final screen = tester.getRect(find.byKey(const Key('unread-divider')));
    expect(pill.width, lessThan(screen.width * 0.8));
    expect(pill.center.dx, closeTo(screen.center.dx, 1));
  });
}

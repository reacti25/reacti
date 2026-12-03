// Tests for the day pills between messages: how a day is named, when a
// message opens a new day, and that the pill is drawn only then.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/presentation/widget/day_pill.dart';

import '../../../../support/widget_harness.dart';

void main() {
  final now = DateTime(2026, 12, 3, 16, 58);

  group('dayLabel', () {
    test('the same calendar day is "Today", even hours apart', () {
      expect(dayLabel(DateTime(2026, 12, 3, 0, 5), now: now), 'Today');
    });

    test('the day before is "Yesterday", even minutes before midnight', () {
      expect(dayLabel(DateTime(2026, 12, 2, 23, 59), now: now), 'Yesterday');
    });

    test('earlier this year is day and month', () {
      expect(dayLabel(DateTime(2026, 11, 12), now: now), '12 Nov');
    });

    test('another year adds the year', () {
      expect(dayLabel(DateTime(2025, 11, 12), now: now), '12 Nov 2025');
    });
  });

  group('dayPillLabel', () {
    test('no pill between two messages of the same day', () {
      expect(
        dayPillLabel(
          current: DateTime(2026, 12, 3, 12),
          older: DateTime(2026, 12, 3, 9),
          now: now,
        ),
        isNull,
      );
    });

    test('a pill when the message before was on another day', () {
      expect(
        dayPillLabel(
          current: DateTime(2026, 12, 3, 0, 1),
          older: DateTime(2026, 12, 2, 23, 59),
          now: now,
        ),
        'Today',
      );
    });

    test('a pill above the oldest loaded message', () {
      expect(
        dayPillLabel(current: DateTime(2026, 12, 2), older: null, now: now),
        'Yesterday',
      );
    });

    test('no pill for a message without a send time', () {
      expect(dayPillLabel(current: null, older: null, now: now), isNull);
    });
  });

  group('withDayPill', () {
    const bubble = Text('hello');

    testWidgets('draws the pill above the first message of a day', (
      tester,
    ) async {
      await pumpInApp(
        tester,
        withDayPill(bubble, current: DateTime.now(), older: null),
      );

      expect(find.byKey(const Key('day-pill')), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('hello'), findsOneWidget);
    });

    testWidgets('leaves a later message of the same day untouched', (
      tester,
    ) async {
      final sent = DateTime.now();
      await pumpInApp(tester, withDayPill(bubble, current: sent, older: sent));

      expect(find.byKey(const Key('day-pill')), findsNothing);
      expect(find.text('hello'), findsOneWidget);
    });
  });
}

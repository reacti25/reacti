// Tests for the day pills between messages: how a day is named, when a
// message opens a new day, and that the pill is drawn only then.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/presentation/widget/day_pill.dart';
import 'package:reacti_app/features/chat/presentation/widget/unread_divider.dart';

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

    test('two to six days back is the weekday name', () {
      // 3 Dec 2026 is a Thursday.
      expect(dayLabel(DateTime(2026, 12, 1), now: now), 'Tuesday');
      expect(dayLabel(DateTime(2026, 11, 27), now: now), 'Friday');
      // A full week back is a date again, so "Thursday" never means today's
      // weekday a week ago.
      expect(dayLabel(DateTime(2026, 11, 26), now: now), '26 Nov');
    });

    test('earlier this year is day and month', () {
      expect(dayLabel(DateTime(2026, 11, 12), now: now), '12 Nov');
    });

    test('another year adds the year', () {
      expect(dayLabel(DateTime(2025, 11, 12), now: now), '12 Nov 2025');
    });
  });

  group('clockTime', () {
    /// What [clockTime] returns for 13:05, on a phone set to 24 hours or not.
    Future<String> at(WidgetTester tester, {required bool use24}) async {
      late String shown;
      await pumpInApp(
        tester,
        MediaQuery(
          data: MediaQueryData(alwaysUse24HourFormat: use24),
          child: Builder(
            builder: (context) {
              shown = clockTime(context, DateTime(2026, 12, 3, 13, 5));
              return const SizedBox();
            },
          ),
        ),
      );
      return shown;
    }

    testWidgets('follows the phone: 24 hour', (tester) async {
      expect(await at(tester, use24: true), '13:05');
    });

    testWidgets('follows the phone: 12 hour', (tester) async {
      expect(await at(tester, use24: false), '1:05 PM');
    });

    testWidgets('a message with no send time shows the fallback', (
      tester,
    ) async {
      late String shown;
      await pumpInApp(
        tester,
        Builder(
          builder: (context) {
            shown = clockTime(context, null, fallback: 'Just now');
            return const SizedBox();
          },
        ),
      );
      expect(shown, 'Just now');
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

  group('chatListTime', () {
    final now = DateTime(2026, 12, 20, 23);

    /// What the Chats list shows for a last message at [at], on a 12 hour
    /// phone.
    Future<String> shown(WidgetTester tester, DateTime at) async {
      late String text;
      await pumpInApp(
        tester,
        MediaQuery(
          data: const MediaQueryData(alwaysUse24HourFormat: false),
          child: Builder(
            builder: (context) {
              text = chatListTime(context, at, now: now);
              return const SizedBox();
            },
          ),
        ),
      );
      return text;
    }

    testWidgets('today shows the clock time', (tester) async {
      expect(await shown(tester, DateTime(2026, 12, 20, 22, 4)), '10:04 PM');
    });

    testWidgets('earlier days show the day as the pills name it', (
      tester,
    ) async {
      expect(await shown(tester, DateTime(2026, 12, 19, 9)), 'Yesterday');
      expect(await shown(tester, DateTime(2026, 12, 18, 9)), 'Friday');
      expect(await shown(tester, DateTime(2026, 11, 2, 9)), '2 Nov');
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

    testWidgets('puts the unread line under the day pill, above the message', (
      tester,
    ) async {
      await pumpInApp(
        tester,
        withDayPill(
          bubble,
          current: DateTime.now(),
          older: null,
          under: const UnreadDivider(count: 1),
        ),
      );

      final pill = tester.getTopLeft(find.byKey(const Key('day-pill'))).dy;
      final line = tester.getTopLeft(find.byKey(const Key('unread-divider')));
      final message = tester.getTopLeft(find.text('hello')).dy;
      expect(pill, lessThan(line.dy));
      expect(line.dy, lessThan(message));
    });

    testWidgets('an unread line alone still sits above its message', (
      tester,
    ) async {
      final sent = DateTime.now();
      await pumpInApp(
        tester,
        withDayPill(
          bubble,
          current: sent,
          older: sent,
          under: const UnreadDivider(count: 2),
        ),
      );

      expect(find.byKey(const Key('day-pill')), findsNothing);
      expect(find.text('2 unread messages'), findsOneWidget);
    });
  });
}

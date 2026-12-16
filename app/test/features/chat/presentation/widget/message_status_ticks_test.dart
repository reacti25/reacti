// Unit + widget tests for the centralised sent-message status indicator.
//
// Covers the pure tickStatusFor mapping (including the reciprocal
// read-receipts suppression) and the three rendered states of
// MessageStatusTicks, plus the reaction grey→green dot.

import 'package:reacti_app/features/chat/presentation/widget/message_status_ticks.dart';
import 'package:reacti_app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../support/widget_harness.dart';

void main() {
  group('tickStatusFor', () {
    test('an in-flight local message is sending', () {
      expect(
        tickStatusFor(isLocal: true, isSeen: true, readReceiptsEnabled: true),
        MessageTickStatus.sending,
      );
    });

    test('seen only when seen AND read receipts on', () {
      expect(
        tickStatusFor(isLocal: false, isSeen: true, readReceiptsEnabled: true),
        MessageTickStatus.seen,
      );
    });

    test('receipts off hides seen (reciprocal) → delivered, like WhatsApp', () {
      expect(
        tickStatusFor(isLocal: false, isSeen: true, readReceiptsEnabled: false),
        MessageTickStatus.delivered,
      );
    });

    test("on the friend's phone but not read → delivered", () {
      expect(
        tickStatusFor(
          isLocal: false,
          isSeen: false,
          isDelivered: true,
          readReceiptsEnabled: true,
        ),
        MessageTickStatus.delivered,
      );
    });

    test('not seen yet → sent', () {
      expect(
        tickStatusFor(isLocal: false, isSeen: false, readReceiptsEnabled: true),
        MessageTickStatus.sent,
      );
    });
  });

  group('MessageStatusTicks', () {
    testWidgets('sending shows a spinner only', (tester) async {
      await pumpInApp(
        tester,
        const MessageStatusTicks(status: MessageTickStatus.sending),
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsNothing);
      expect(find.byIcon(Icons.done_all), findsNothing);
    });

    testWidgets('sent shows a single check', (tester) async {
      await pumpInApp(
        tester,
        const MessageStatusTicks(status: MessageTickStatus.sent),
      );
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      expect(find.byIcon(Icons.done_all), findsNothing);
    });

    testWidgets('seen shows the double check', (tester) async {
      await pumpInApp(
        tester,
        const MessageStatusTicks(status: MessageTickStatus.seen),
      );
      expect(find.byIcon(Icons.done_all), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsNothing);
    });

    testWidgets('delivered is two ticks in the unread colour, seen lights '
        'them in the seen colour', (tester) async {
      Color tickColour() =>
          tester.widget<Icon>(find.byIcon(Icons.done_all)).color!;
      await pumpInApp(
        tester,
        const MessageStatusTicks(
          status: MessageTickStatus.delivered,
          checkColor: Colors.grey,
          seenColor: Color(0xFFDCFC53),
        ),
      );
      expect(tickColour(), Colors.grey);

      await pumpInApp(
        tester,
        const MessageStatusTicks(
          status: MessageTickStatus.seen,
          checkColor: Colors.grey,
          seenColor: Color(0xFFDCFC53),
        ),
      );
      expect(tickColour(), const Color(0xFFDCFC53));
    });
  });

  group('what a screen reader hears', () {
    for (final (status, label) in [
      (MessageTickStatus.sending, 'Sending'),
      (MessageTickStatus.sent, 'Sent'),
      (MessageTickStatus.delivered, 'Delivered'),
      (MessageTickStatus.seen, 'Read'),
      (MessageTickStatus.failed, 'Not sent'),
    ]) {
      testWidgets('${status.name} is announced as "$label"', (tester) async {
        final semantics = tester.ensureSemantics();
        await pumpInApp(tester, MessageStatusTicks(status: status));
        expect(find.bySemanticsLabel(label), findsOneWidget);
        semantics.dispose();
      });
    }

    testWidgets('the reaction dot says whether it was watched', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpInApp(tester, const ReactionSeenDot(seen: false));
      expect(find.bySemanticsLabel('Not watched yet'), findsOneWidget);

      await pumpInApp(tester, const ReactionSeenDot(seen: true));
      expect(find.bySemanticsLabel('Watched'), findsOneWidget);
      semantics.dispose();
    });
  });

  group('ReactionSeenDot', () {
    BoxDecoration dotOf(WidgetTester tester) =>
        tester
                .widget<Container>(
                  find.descendant(
                    of: find.byType(ReactionSeenDot),
                    matching: find.byType(Container),
                  ),
                )
                .decoration
            as BoxDecoration;

    testWidgets('is a hollow ring when not seen, a filled dot when seen, in '
        'colours that read on a light page', (tester) async {
      await pumpInApp(
        tester,
        const ReactionSeenDot(seen: false),
        theme: AppTheme.light,
      );
      expect(dotOf(tester).color, isNull);
      expect(
        (dotOf(tester).border! as Border).top.color,
        ReactiColors.light.textTertiary,
      );

      await pumpInApp(
        tester,
        const ReactionSeenDot(seen: true),
        theme: AppTheme.light,
      );
      expect(dotOf(tester).color, ReactiColors.light.brandAccent);
      expect(dotOf(tester).border, isNull);
    });
  });
}

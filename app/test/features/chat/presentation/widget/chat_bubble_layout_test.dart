// Tests for the shared chat-bubble shape and text layout of the visual
// refresh: the 18 px radius with a 6 px tail corner on the sender's side, the
// time tucked inside the bubble at the bottom right, and the sent ticks in
// the brand accent.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/presentation/widget/chat_bubble_layout.dart';
import 'package:reacti_app/features/chat/presentation/widget/receiver_text_bubble.dart';
import 'package:reacti_app/features/chat/presentation/widget/sender_text_bubble.dart';
import 'package:reacti_app/theme/app_theme.dart';

import '../../../../support/widget_harness.dart';

/// The [BoxDecoration] of the bubble [Container] that holds [text].
BoxDecoration _bubbleOf(WidgetTester tester, String text) {
  final container = tester.widget<Container>(
    find.ancestor(of: find.text(text), matching: find.byType(Container)).first,
  );
  return container.decoration! as BoxDecoration;
}

void main() {
  // The app is English, so a Hebrew message used to be laid out as
  // left-to-right text: its full stop on the wrong side, lines on the left.
  testWidgets('a Hebrew message reads right-to-left, an English one does '
      'not', (tester) async {
    Future<TextDirection?> directionOf(String message) async {
      await pumpInApp(
        tester,
        ChatBubbleText(
          message: message,
          textColor: Colors.black,
          meta: const SizedBox(),
        ),
      );
      return tester.widget<Text>(find.text(message)).textDirection;
    }

    expect(await directionOf('שלום, מה נשמע?'), TextDirection.rtl);
    expect(await directionOf('Hello'), TextDirection.ltr);
  });

  group('chatBubbleRadius', () {
    testWidgets('a sent bubble has its small tail corner at the bottom right', (
      tester,
    ) async {
      late BorderRadius radius;
      await pumpInApp(
        tester,
        Builder(
          builder: (context) {
            radius = chatBubbleRadius(outgoing: true);
            return const SizedBox();
          },
        ),
      );

      expect(radius.bottomRight.x, lessThan(radius.bottomLeft.x));
      expect(radius.topLeft, radius.topRight);
      expect(radius.topLeft, radius.bottomLeft);
    });

    testWidgets('a received bubble has its tail corner at the bottom left', (
      tester,
    ) async {
      late BorderRadius radius;
      await pumpInApp(
        tester,
        Builder(
          builder: (context) {
            radius = chatBubbleRadius(outgoing: false);
            return const SizedBox();
          },
        ),
      );

      expect(radius.bottomLeft.x, lessThan(radius.bottomRight.x));
      expect(radius.topLeft, radius.bottomRight);
    });
  });

  group('text bubbles', () {
    testWidgets(
      'a sent bubble keeps a short message and its time on one line',
      (tester) async {
        await pumpInApp(
          tester,
          const Align(
            alignment: Alignment.topRight,
            child: SenderTextBubble(
              message: 'hi',
              time: '18:42',
              isLocal: false,
            ),
          ),
          theme: AppTheme.dark,
        );

        // Inside the bubble, to the right of the text, on the same line.
        final text = tester.getRect(find.text('hi'));
        final time = tester.getRect(find.text('18:42'));
        expect(time.left, greaterThan(text.right));
        expect((time.bottom - text.bottom).abs(), lessThan(4));
        expect(
          find.ancestor(
            of: find.text('18:42'),
            matching: find.byType(ChatBubbleText),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('a sent bubble is bubbleOut with grey ticks in dark', (
      tester,
    ) async {
      await pumpInApp(
        tester,
        const SenderTextBubble(message: 'hey', time: '9:00', isLocal: false),
        theme: AppTheme.dark,
      );

      expect(_bubbleOf(tester, 'hey').color, ReactiColors.dark.bubbleOut);
      final tick = tester.widget<Icon>(find.byIcon(Icons.check_rounded));
      // Grey until read; lime is kept for "read" (Achia, 2026-12-07).
      expect(tick.color, ReactiColors.dark.onBubbleOut.withValues(alpha: 0.55));
    });

    testWidgets('a sent bubble is black with grey ticks in light', (
      tester,
    ) async {
      await pumpInApp(
        tester,
        const SenderTextBubble(message: 'hey', time: '9:00', isLocal: false),
        theme: AppTheme.light,
      );

      expect(_bubbleOf(tester, 'hey').color, const Color(0xFF1C1C1E));
      final tick = tester.widget<Icon>(find.byIcon(Icons.check_rounded));
      expect(
        tick.color,
        ReactiColors.light.onBubbleOut.withValues(alpha: 0.55),
      );
    });

    testWidgets('a received bubble is bubbleIn with 16 pt text', (
      tester,
    ) async {
      await pumpInApp(
        tester,
        const ReceiverTextBubble(message: 'yo', time: '9:01', hasFile: false),
        theme: AppTheme.dark,
      );

      expect(_bubbleOf(tester, 'yo').color, ReactiColors.dark.bubbleIn);
      final body = tester.widget<Text>(find.text('yo'));
      final time = tester.widget<Text>(find.text('9:01'));
      expect(body.style!.fontSize, greaterThan(time.style!.fontSize!));
    });
  });

  group('closesRun', () {
    final noon = DateTime(2026, 12, 3, 12);

    /// Whether a message from sender 1 at noon groups with the next one.
    bool run({int? newerSender = 1, DateTime? newerAt}) => closesRun(
      senderId: 1,
      sentAt: noon,
      newerSenderId: newerSender,
      newerSentAt: newerAt ?? noon.add(const Duration(minutes: 1)),
    );

    test('same sender on the same day is one run', () {
      expect(run(), isTrue);
    });

    test('another sender, or no next message, ends the run', () {
      expect(run(newerSender: 2), isFalse);
      expect(run(newerSender: null), isFalse);
    });

    test('the next day ends the run', () {
      expect(run(newerAt: noon.add(const Duration(days: 1))), isFalse);
    });

    test('a message without a sender or a send time never groups', () {
      expect(
        closesRun(
          senderId: null,
          sentAt: noon,
          newerSenderId: null,
          newerSentAt: noon,
        ),
        isFalse,
      );
      expect(
        closesRun(
          senderId: 1,
          sentAt: null,
          newerSenderId: 1,
          newerSentAt: noon,
        ),
        isFalse,
      );
    });
  });
}

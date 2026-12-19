// Tests for the sender's sealed-media status: how the step is picked from
// the message's data, and how it is written in the media's corner.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/presentation/widget/media_meta_chip.dart';
import 'package:reacti_app/features/chat/presentation/widget/sealed_status_tracker.dart';
import 'package:reacti_app/theme/app_theme.dart';

import '../../../../support/widget_harness.dart';

/// Pumps the tracker at [step] in the dark theme.
Future<void> _pumpAt(WidgetTester tester, SealStep step) =>
    pumpInApp(tester, SealedStatusTracker(step: step), theme: AppTheme.dark);

void main() {
  group('sealStepFor', () {
    test('not opened and no reaction is "sealed"', () {
      expect(sealStepFor(opened: false, reacted: false), SealStep.sealed);
    });

    test('opened without a reaction is "opened"', () {
      expect(sealStepFor(opened: true, reacted: false), SealStep.opened);
    });

    test('a reaction wins, even when receipts hid the "opened" signal', () {
      expect(sealStepFor(opened: false, reacted: true), SealStep.reactionBack);
      expect(sealStepFor(opened: true, reacted: true), SealStep.reactionBack);
    });
  });

  group('groupSealStatus', () {
    test('no reaction yet keeps the plain steps', () {
      expect(groupSealStatus(opened: true, reacted: 0, others: 2), (
        step: SealStep.opened,
        label: null,
      ));
    });

    test('one of two members reacted is not "Reaction back" yet', () {
      expect(groupSealStatus(opened: true, reacted: 1, others: 2), (
        step: SealStep.opened,
        label: '1 of 2 reactions back',
      ));
    });

    test('every other member reacted is all back', () {
      expect(groupSealStatus(opened: true, reacted: 2, others: 2), (
        step: SealStep.reactionBack,
        label: 'All reactions back',
      ));
    });

    test('before the member list loads, the count shows alone', () {
      expect(groupSealStatus(opened: false, reacted: 1, others: 0), (
        step: SealStep.opened,
        label: '1 reaction back',
      ));
    });
  });

  testWidgets('a label replaces the step word', (tester) async {
    await pumpInApp(
      tester,
      const SealedStatusTracker(
        step: SealStep.opened,
        label: '1 of 2 reactions back',
      ),
      theme: AppTheme.dark,
    );
    expect(find.text('1 of 2 reactions back'), findsOneWidget);
    expect(find.text('Opened'), findsNothing);
  });

  group('SealedStatusTracker', () {
    testWidgets('writes one word, the current step, in the corner chip', (
      tester,
    ) async {
      await _pumpAt(tester, SealStep.opened);

      expect(find.byType(MediaMetaChip), findsOneWidget);
      expect(find.text('Opened'), findsOneWidget);
      expect(find.text('Sealed'), findsNothing);
      expect(find.text('Reaction back'), findsNothing);
    });

    testWidgets('puts the time before the word when given one', (tester) async {
      await pumpInApp(
        tester,
        const SealedStatusTracker(step: SealStep.sealed, time: '18:41'),
      );

      expect(find.text('18:41 ·'), findsOneWidget);
      expect(find.text('Sealed'), findsOneWidget);
    });

    testWidgets('"Opened" is white, "Reaction back" bold lime, in light mode '
        'too (the chip is dark in both)', (tester) async {
      await pumpInApp(
        tester,
        const SealedStatusTracker(step: SealStep.opened),
        theme: AppTheme.light,
      );
      expect(
        tester.widget<Text>(find.text('Opened')).style!.color,
        Colors.white,
      );

      await pumpInApp(
        tester,
        const SealedStatusTracker(step: SealStep.reactionBack),
        theme: AppTheme.light,
      );
      final word = tester.widget<Text>(find.text('Reaction back'));
      expect(word.style!.color, ReactiColors.light.brandFill);
      expect(word.style!.fontWeight, FontWeight.w700);
    });

    testWidgets('a screen reader hears the status', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpInApp(
        tester,
        const SealedStatusTracker(step: SealStep.opened, time: '18:41'),
      );
      expect(find.bySemanticsLabel('Status: Opened'), findsOneWidget);
      semantics.dispose();
    });

    testWidgets('the new word pops in when the step moves on, then settles', (
      tester,
    ) async {
      await _pumpAt(tester, SealStep.opened);
      await _pumpAt(tester, SealStep.reactionBack);
      await tester.pump();

      // Mid-change the old word is still fading out beside the new one.
      expect(find.text('Opened'), findsOneWidget);
      expect(find.text('Reaction back'), findsOneWidget);

      await tester.pumpAndSettle();
      expect(find.text('Opened'), findsNothing);
      expect(find.text('Reaction back'), findsOneWidget);
    });
  });
}

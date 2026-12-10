// Tests for the sender's sealed-media tracker: how the step is picked from
// the message's data, and how the current step is drawn.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/presentation/widget/sealed_status_tracker.dart';
import 'package:reacti_app/theme/app_theme.dart';

import '../../../../support/widget_harness.dart';

/// The fill of the bar drawn for [step].
Color? _barColor(WidgetTester tester, SealStep step) {
  final bar = tester.widget<AnimatedContainer>(
    find.byKey(Key('seal-tracker-bar-${step.name}')),
  );
  return (bar.decoration! as BoxDecoration).color;
}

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
    const dark = ReactiColors.dark;

    testWidgets('shows one word, the current step, and three bars', (
      tester,
    ) async {
      await _pumpAt(tester, SealStep.opened);

      expect(find.text('Opened'), findsOneWidget);
      expect(find.text('Sealed'), findsNothing);
      expect(find.text('Reaction back'), findsNothing);
      expect(find.byType(AnimatedContainer), findsNWidgets(3));
    });

    testWidgets('at "Sealed" only the first bar is filled', (tester) async {
      await _pumpAt(tester, SealStep.sealed);

      expect(_barColor(tester, SealStep.sealed), dark.brandAccent);
      expect(_barColor(tester, SealStep.opened), dark.outline);
      expect(_barColor(tester, SealStep.reactionBack), dark.outline);
    });

    testWidgets('at "Opened" two bars are filled and the word stays grey', (
      tester,
    ) async {
      await _pumpAt(tester, SealStep.opened);

      expect(_barColor(tester, SealStep.sealed), dark.brandAccent);
      expect(_barColor(tester, SealStep.opened), dark.brandAccent);
      expect(_barColor(tester, SealStep.reactionBack), dark.outline);
      final word = tester.widget<Text>(find.text('Opened'));
      expect(word.style!.color, dark.textSecondary);
    });

    testWidgets('at "Reaction back" all bars and the word are lime', (
      tester,
    ) async {
      await _pumpAt(tester, SealStep.reactionBack);

      for (final step in SealStep.values) {
        expect(_barColor(tester, step), dark.brandAccent);
      }
      final word = tester.widget<Text>(find.text('Reaction back'));
      expect(word.style!.color, dark.brandAccent);
      expect(word.style!.fontWeight, FontWeight.w600);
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

    testWidgets('uses the legible dark olive accent in light', (tester) async {
      await pumpInApp(
        tester,
        const SealedStatusTracker(step: SealStep.reactionBack),
        theme: AppTheme.light,
      );

      expect(
        _barColor(tester, SealStep.reactionBack),
        ReactiColors.light.brandAccent,
      );
    });
  });
}

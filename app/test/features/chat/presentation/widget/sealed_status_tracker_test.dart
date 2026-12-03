// Tests for the sender's sealed-media tracker: how the step is picked from
// the message's data, and how the current step is drawn.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/presentation/widget/sealed_status_tracker.dart';
import 'package:reacti_app/theme/app_theme.dart';

import '../../../../support/widget_harness.dart';

/// The fill of the dot that marks the current step.
Color? _currentDotColor(WidgetTester tester) {
  final dot = tester.widget<AnimatedContainer>(
    find.byKey(const Key('seal-tracker-current')),
  );
  return (dot.decoration! as BoxDecoration).color;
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

  group('SealedStatusTracker', () {
    testWidgets('shows all three steps', (tester) async {
      await pumpInApp(tester, const SealedStatusTracker(step: SealStep.sealed));

      expect(find.text('Sealed'), findsOneWidget);
      expect(find.text('Opened'), findsOneWidget);
      expect(find.text('Reaction back'), findsOneWidget);
    });

    testWidgets('at "Sealed" only the first step is ticked', (tester) async {
      await _pumpAt(tester, SealStep.sealed);

      expect(find.byIcon(Icons.check), findsOneWidget);
      final ahead = tester.widget<Text>(find.text('Opened'));
      expect(ahead.style!.color, ReactiColors.dark.textSecondary);
    });

    testWidgets('at "Opened" the steps passed stay lit, the next is hollow', (
      tester,
    ) async {
      await _pumpAt(tester, SealStep.opened);

      expect(find.byIcon(Icons.check), findsNWidgets(2));
      expect(_currentDotColor(tester), ReactiColors.dark.brandAccent);
      final passed = tester.widget<Text>(find.text('Sealed'));
      final current = tester.widget<Text>(find.text('Opened'));
      final ahead = tester.widget<Text>(find.text('Reaction back'));
      expect(passed.style!.color, ReactiColors.dark.brandAccent);
      expect(passed.style!.fontWeight, FontWeight.w400);
      expect(current.style!.fontWeight, FontWeight.w600);
      expect(ahead.style!.color, ReactiColors.dark.textSecondary);
    });

    testWidgets('at "Reaction back" all three steps are ticked', (
      tester,
    ) async {
      await _pumpAt(tester, SealStep.reactionBack);

      expect(find.byIcon(Icons.check), findsNWidgets(3));
      expect(find.byKey(const Key('seal-tracker-current')), findsOneWidget);
      for (final label in SealedStatusTracker.labels.values) {
        final text = tester.widget<Text>(find.text(label));
        expect(text.style!.color, ReactiColors.dark.brandAccent);
      }
    });

    testWidgets('uses the legible dark olive accent in light', (tester) async {
      await pumpInApp(
        tester,
        const SealedStatusTracker(step: SealStep.reactionBack),
        theme: AppTheme.light,
      );

      expect(_currentDotColor(tester), ReactiColors.light.brandAccent);
    });
  });
}

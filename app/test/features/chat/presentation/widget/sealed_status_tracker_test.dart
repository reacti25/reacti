// Tests for the sender's sealed-media tracker: how the step is picked from
// the message's data, and how the current step is drawn.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/presentation/widget/sealed_status_tracker.dart';
import 'package:reacti_app/theme/app_theme.dart';

import '../../../../support/widget_harness.dart';

/// The fill of the dot that marks the current step.
Color? _currentDotColor(WidgetTester tester) {
  final dot = tester.widget<Container>(
    find.byKey(const Key('seal-tracker-current')),
  );
  return (dot.decoration! as BoxDecoration).color;
}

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

    testWidgets('marks only the current step, with a lime dot in dark', (
      tester,
    ) async {
      await pumpInApp(
        tester,
        const SealedStatusTracker(step: SealStep.opened),
        theme: AppTheme.dark,
      );

      expect(find.byKey(const Key('seal-tracker-current')), findsOneWidget);
      expect(_currentDotColor(tester), ReactiColors.dark.brandAccent);
      final current = tester.widget<Text>(find.text('Opened'));
      final other = tester.widget<Text>(find.text('Sealed'));
      expect(current.style!.fontWeight, FontWeight.w600);
      expect(other.style!.color, ReactiColors.dark.textSecondary);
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

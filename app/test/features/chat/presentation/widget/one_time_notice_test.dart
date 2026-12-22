// The quiet "Opened" line of view-once media carries its own time, so it
// reads as a message of its own, not as a caption of the photo above it.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/presentation/widget/one_time_notice.dart';

import '../../../../support/widget_harness.dart';

void main() {
  final time = find.byKey(const Key('one-time-notice-time'));

  testWidgets('shows its label and its time, the time after the label', (
    tester,
  ) async {
    await pumpInApp(
      tester,
      const OneTimeNotice(label: 'Opened', time: '9:47 PM'),
    );

    expect(find.text('Opened'), findsOneWidget);
    expect(find.text('9:47 PM'), findsOneWidget);
    expect(
      tester.getTopLeft(time).dx,
      greaterThan(tester.getTopRight(find.text('Opened')).dx),
    );
  });

  testWidgets('without a time (the composer card) shows the label alone', (
    tester,
  ) async {
    await pumpInApp(tester, const OneTimeNotice(label: 'One-time photo'));
    expect(time, findsNothing);

    await pumpInApp(tester, const OneTimeNotice(label: 'Opened', time: ''));
    expect(time, findsNothing);
  });
}

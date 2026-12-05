// confirmAction: the one "are you sure?" dialog. Only the confirm button
// answers yes.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/common_widget/confirm_dialog.dart';
import 'package:reacti_app/theme/app_theme.dart';

import '../support/widget_harness.dart';

void main() {
  /// Pumps a button that opens the dialog and records its answer.
  Future<List<bool>> open(
    WidgetTester tester, {
    bool destructive = false,
  }) async {
    final answers = <bool>[];
    await pumpInApp(
      tester,
      Builder(
        builder:
            (context) => TextButton(
              onPressed:
                  () async => answers.add(
                    await confirmAction(
                      context,
                      title: 'Block Dana?',
                      message: "She won't be able to message you.",
                      confirmLabel: 'Block',
                      destructive: destructive,
                    ),
                  ),
              child: const Text('open'),
            ),
      ),
      theme: AppTheme.light,
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return answers;
  }

  testWidgets('shows the title, the message and both buttons', (tester) async {
    await open(tester);

    expect(find.text('Block Dana?'), findsOneWidget);
    expect(find.text("She won't be able to message you."), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('Block'), findsOneWidget);
  });

  testWidgets('the confirm button answers yes', (tester) async {
    final answers = await open(tester);

    await tester.tap(find.byKey(const Key('confirm-action')));
    await tester.pumpAndSettle();

    expect(answers, [true]);
  });

  testWidgets('Cancel answers no', (tester) async {
    final answers = await open(tester);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(answers, [false]);
  });

  testWidgets('a tap outside the dialog answers no', (tester) async {
    final answers = await open(tester);

    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    expect(answers, [false]);
  });

  testWidgets('a destructive confirm is drawn in the error colour', (
    tester,
  ) async {
    await open(tester, destructive: true);

    expect(
      tester.widget<Text>(find.text('Block')).style!.color,
      ReactiColors.light.error,
    );
  });
}

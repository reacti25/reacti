// "Choose your @name": the nudge's shape check, and the dialog showing the
// server's reason or closing with the saved name.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/edit_profile/presentation/widget/choose_username_dialog.dart';

import '../../../../support/widget_harness.dart';

void main() {
  test('good names need no nudge; made-up odd ones do', () {
    expect(isGoodUsername('@dana.levi_2'), isTrue);
    expect(isGoodUsername('@1'), isFalse);
    expect(isGoodUsername('@'), isFalse);
    expect(isGoodUsername('@Dana'), isFalse);
    expect(isGoodUsername('@dana.'), isFalse);
    expect(isGoodUsername('@da..na'), isFalse);
  });

  Future<String? Function()> open(
    WidgetTester tester,
    Future<String?> Function(String) save,
  ) async {
    String? result;
    await pumpInApp(
      tester,
      Builder(
        builder:
            (context) => TextButton(
              onPressed: () async {
                result = await showChooseUsername(
                  context,
                  current: '@1',
                  save: save,
                );
              },
              child: const Text('open'),
            ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return () => result;
  }

  testWidgets('shows the server reason and stays open', (tester) async {
    await open(tester, (_) async => 'That @name is taken.');
    await tester.enterText(find.byKey(const Key('username-field')), 'maya');
    await tester.tap(find.byKey(const Key('username-save')));
    await tester.pumpAndSettle();
    expect(find.text('That @name is taken.'), findsOneWidget);
  });

  testWidgets('a saved name closes it, in small letters', (tester) async {
    String? sent;
    final result = await open(tester, (n) async {
      sent = n;
      return null;
    });
    await tester.enterText(find.byKey(const Key('username-field')), 'Maya');
    await tester.tap(find.byKey(const Key('username-save')));
    await tester.pumpAndSettle();
    expect(sent, 'maya');
    expect(result(), '@maya');
    expect(find.byKey(const Key('username-field')), findsNothing);
  });
}

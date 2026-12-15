// The eye on password fields: it must say what it does to a screen reader,
// and keep the look the fields already had.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/common_widget/password_visibility_toggle.dart';

import '../support/widget_harness.dart';

void main() {
  testWidgets('while the password is hidden it offers to show it', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpInApp(
      tester,
      PasswordVisibilityToggle(hidden: true, onTap: () {}),
    );

    expect(find.bySemanticsLabel('Show password'), findsOneWidget);
    expect(find.byIcon(Icons.visibility), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('while the password is shown it offers to hide it', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpInApp(
      tester,
      PasswordVisibilityToggle(hidden: false, onTap: () {}),
    );

    expect(find.bySemanticsLabel('Hide password'), findsOneWidget);
    expect(find.byIcon(Icons.visibility_off), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a tap flips it', (tester) async {
    var taps = 0;
    await pumpInApp(
      tester,
      PasswordVisibilityToggle(hidden: true, onTap: () => taps++),
    );

    await tester.tap(find.byType(PasswordVisibilityToggle));

    expect(taps, 1);
  });

  testWidgets('a screen reader can press it, not only name it', (tester) async {
    final semantics = tester.ensureSemantics();
    var taps = 0;
    await pumpInApp(
      tester,
      PasswordVisibilityToggle(hidden: true, onTap: () => taps++),
    );

    tester.semantics.tap(find.semantics.byLabel('Show password'));

    expect(taps, 1);
    semantics.dispose();
  });
}

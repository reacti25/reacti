// Tests for the shared form look: CustomButton is a flat pill unless a
// caller gives it corners, and CustomFormField has no outline at rest and an
// accent outline while focused.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/common_widget/custom_button.dart';
import 'package:reacti_app/common_widget/custom_form_field.dart';
import 'package:reacti_app/theme/app_theme.dart';

import '../support/widget_harness.dart';

/// The shape of the button under test.
OutlinedBorder? _shape(WidgetTester tester) => tester
    .widget<ElevatedButton>(find.byType(ElevatedButton))
    .style!
    .shape!
    .resolve({});

/// The decoration of the field under test.
InputDecoration _decoration(WidgetTester tester) =>
    tester.widget<TextField>(find.byType(TextField)).decoration!;

void main() {
  testWidgets('CustomButton is a pill by default', (tester) async {
    await pumpInApp(tester, CustomButton(onTap: () {}, btnName: 'Log in'));

    expect(_shape(tester), isA<StadiumBorder>());
  });

  testWidgets('CustomButton keeps corners a caller asks for', (tester) async {
    await pumpInApp(
      tester,
      CustomButton(onTap: () {}, btnName: 'Log Out', borderRadius: 10),
    );

    expect(_shape(tester), isA<RoundedRectangleBorder>());
  });

  testWidgets('CustomFormField: card fill, no outline at rest, accent outline '
      'when focused', (tester) async {
    await pumpInApp(
      tester,
      const CustomFormField(hintText: 'Email Address'),
      theme: AppTheme.dark,
    );

    final decoration = _decoration(tester);
    expect(decoration.fillColor, ReactiColors.dark.card);
    expect(decoration.enabledBorder!.borderSide.color, Colors.transparent);
    expect(
      decoration.focusedBorder!.borderSide.color,
      ReactiColors.dark.brandAccent,
    );
  });
}

// Tests for DateOfBirthField: the calendar, the age rule and what it reports.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/auth/presentation/widget/date_of_birth_field.dart';
import 'package:reacti_app/theme/app_theme.dart';

import '../../../../support/route_log.dart';

void main() {
  late List<DateTime> picked;
  late List<String> refused;
  final form = GlobalKey<FormState>();

  setUp(() {
    picked = [];
    refused = [];
  });

  /// The field inside a form, as both screens use it.
  Widget field() => Scaffold(
    body: Form(
      key: form,
      child: DateOfBirthField(onPicked: picked.add, onInvalid: refused.add),
    ),
  );

  /// Types [date] (month/day/year) into the calendar and confirms it.
  Future<void> pick(WidgetTester tester, String date) async {
    await tester.tap(find.byType(DateOfBirthField));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Switch to input'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(DatePickerDialog),
        matching: find.byType(TextField),
      ),
      date,
    );
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
  }

  test('formatDob pads the month and the day', () {
    expect(formatDob(DateTime(2001, 2, 3)), '2001-02-03');
  });

  testWidgets('a picked date is shown, reported and accepted', (tester) async {
    await pumpWithRouteLog(tester, field());
    await pick(tester, '02/03/2001');

    expect(picked, [DateTime(2001, 2, 3)]);
    expect(find.text('2001-02-03'), findsOneWidget);
    expect(form.currentState!.validate(), isTrue);
    expect(refused, isEmpty);
  });

  testWidgets('no date is refused as missing', (tester) async {
    await pumpWithRouteLog(tester, field());

    expect(form.currentState!.validate(), isFalse);
    await tester.pump();
    expect(find.text('Date of birth required'), findsOneWidget);
    expect(refused, ['dob_missing']);
  });

  testWidgets('a child is refused, and an older date clears the error', (
    tester,
  ) async {
    await pumpWithRouteLog(tester, field());
    await pick(tester, '01/01/${DateTime.now().year - 5}');
    expect(find.textContaining('You must be at least'), findsOneWidget);
    expect(refused, contains('under_age'));

    await pick(tester, '02/03/2001');
    expect(find.textContaining('You must be at least'), findsNothing);
  });

  testWidgets('closing the calendar changes nothing', (tester) async {
    await pumpWithRouteLog(tester, field());
    await tester.tap(find.byType(DateOfBirthField));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CANCEL'));
    await tester.pumpAndSettle();

    expect(picked, isEmpty);
  });

  testWidgets('a screen reader finds one button that says what it is for', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpWithRouteLog(tester, field());

    expect(
      tester.getSemantics(find.byType(DateOfBirthField)),
      isSemantics(label: 'Date of Birth', isButton: true, hasTapAction: true),
    );
    handle.dispose();
  });

  for (final (name, theme) in [
    ('light', AppTheme.light),
    ('dark', AppTheme.dark),
  ]) {
    testWidgets('is readable and easy to tap in $name mode', (tester) async {
      await pumpWithRouteLog(tester, field(), theme: theme);
      await expectAccessible(tester);
    });
  }
}

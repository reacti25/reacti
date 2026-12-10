// Tests for ToastUtil, the app's one pop-up message style: a capsule with an
// icon and one sentence, and no "Warning!" / "Successful!" title.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:reacti_app/helpers/toast.dart';

/// Pumps the minimum shell a GetX snackbar needs: screen sizing and a
/// [GetMaterialApp] (the snackbar is drawn on its overlay).
Future<void> _pumpShell(WidgetTester tester) => tester.pumpWidget(
  ScreenUtilInit(
    designSize: const Size(375, 812),
    builder: (_, _) => const GetMaterialApp(home: Scaffold()),
  ),
);

/// Lets the snackbar slide in, then runs out its timers so none is left
/// pending when the test ends.
Future<void> _showThenDismiss(
  WidgetTester tester,
  void Function() expectations,
) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  expectations();
  await tester.pump(const Duration(seconds: 4));
  await tester.pump(const Duration(seconds: 2));
}

void main() {
  testWidgets('a problem shows its sentence with an error icon, no title', (
    tester,
  ) async {
    await _pumpShell(tester);
    ToastUtil.showErrorMessage('Could not send the photo');

    await _showThenDismiss(tester, () {
      expect(find.text('Could not send the photo'), findsOneWidget);
      expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);
      expect(find.text('Warning!'), findsNothing);
    });
  });

  testWidgets('a success shows its sentence with a tick, no title', (
    tester,
  ) async {
    await _pumpShell(tester);
    ToastUtil.showSuccessMessage('Friend request sent');

    await _showThenDismiss(tester, () {
      expect(find.text('Friend request sent'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
      expect(find.text('Successful!'), findsNothing);
    });
  });
}

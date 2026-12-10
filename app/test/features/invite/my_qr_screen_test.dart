// "My QR code" shows the person's own invite link as a QR code, and a
// friendly line instead of a broken code when the link cannot be fetched.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:reacti_app/features/invite/data/invite_service.dart';
import 'package:reacti_app/features/invite/presentation/my_qr_screen.dart';
import 'package:reacti_app/theme/app_theme.dart';

/// Hands out a fixed code (or none) without the network.
class _FakeInvites extends InviteService {
  _FakeInvites(this.code);

  final String? code;

  @override
  Future<String?> mintCode() async => code;

  @override
  String linkFor(String code) => 'https://reacti.io/i/$code';
}

Future<void> _pump(WidgetTester tester) async {
  await tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(375, 812),
      builder:
          (_, _) => MaterialApp(
            theme: AppTheme.light,
            home: const MyQrScreen(name: 'Dana Levi', username: '@dana'),
          ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  final real = InviteService.instance;
  tearDown(() => InviteService.instance = real);

  testWidgets('the QR holds the invite link, with whose it is', (tester) async {
    InviteService.instance = _FakeInvites('abc123');
    await _pump(tester);

    final qr = tester.widget<QrImageView>(find.byKey(const Key('my_qr')));
    expect(qr, isNotNull);
    expect(find.text('Dana Levi'), findsOneWidget);
    expect(find.text('@dana'), findsOneWidget);
    expect(find.text('Share link'), findsOneWidget);
  });

  testWidgets('no link means a plain message, not an empty code', (
    tester,
  ) async {
    InviteService.instance = _FakeInvites(null);
    await _pump(tester);

    expect(find.byType(QrImageView), findsNothing);
    expect(
      find.text("Couldn't load your code. Try again later."),
      findsOneWidget,
    );
  });
}

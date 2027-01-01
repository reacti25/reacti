// The invite screen tells "no such invite" apart from "no answer": a missing
// invite is named as such, and a lookup that failed offers another try
// instead of calling a good link bad.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/invite/data/invite_service.dart';
import 'package:reacti_app/features/invite/model/inviter.dart';
import 'package:reacti_app/features/invite/presentation/connect_inviter_screen.dart';
import 'package:reacti_app/theme/app_theme.dart';

/// Answers each lookup with the next scripted answer, without the network.
class _FakeInvites extends InviteService {
  _FakeInvites(this.answers);

  final List<Future<InviteLookup>> answers;

  /// How many lookups the screen asked for.
  int lookups = 0;

  @override
  Future<InviteLookup> resolveInviter(String code) => answers[lookups++];
}

Future<void> _pump(WidgetTester tester) async {
  // A phone-shaped surface. The default 800x600 test window is wider than the
  // 375-point design, so everything scales up into a layout no phone has.
  tester.view.physicalSize = const Size(1125, 2436);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(375, 812),
      builder:
          (_, _) => MaterialApp(
            theme: AppTheme.light,
            home: const ConnectInviterScreen(code: 'abc123'),
          ),
    ),
  );
  // One frame for the lookup's answer. Not pumpAndSettle: a spinner that is
  // still showing never settles.
  await tester.pump();
}

void main() {
  final real = InviteService.instance;
  tearDown(() => InviteService.instance = real);

  testWidgets('an invite the server does not know is "not found"', (
    tester,
  ) async {
    InviteService.instance = _FakeInvites([
      Future.value(const InviteNotFound()),
    ]);
    await _pump(tester);

    expect(find.text('Invite not found'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets('a lookup that failed offers "Try again", which looks again', (
    tester,
  ) async {
    final secondAnswer = Completer<InviteLookup>();
    final invites = _FakeInvites([
      Future.value(const InviteLookupFailed('offline')),
      secondAnswer.future,
    ]);
    InviteService.instance = invites;
    await _pump(tester);

    expect(find.text("Couldn't open this invite"), findsOneWidget);
    expect(find.text('Check your connection and try again.'), findsOneWidget);
    expect(find.text('Invite not found'), findsNothing);
    final tryAgain = find.widgetWithText(FilledButton, 'Try again');
    expect(tester.getSize(tryAgain).height, greaterThanOrEqualTo(48));

    await tester.tap(tryAgain);
    await tester.pump();

    expect(invites.lookups, 2);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    secondAnswer.complete(
      const InviteFound(Inviter(id: 7, firstName: 'Dana', lastName: 'Levi')),
    );
    await tester.pump();

    expect(find.text('Dana invited you'), findsOneWidget);
    expect(find.text("Couldn't open this invite"), findsNothing);
  });
}

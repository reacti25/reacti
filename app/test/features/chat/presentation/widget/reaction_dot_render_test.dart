// Pins the sender-side reaction "watched" dot rendering across its states:
//   - in-flight (isLocal)      -> spinner, no dot
//   - sent, not yet watched    -> hollow grey ring
//   - watched (isSeen + on)    -> filled lime dot
//   - receipts off             -> stays a hollow ring even if isSeen
//
// The reaction renders a video; the fake platform resolves its controller with
// no timers, and the trailing pump drains the controls' 5s auto-hide timer.

import 'package:reacti_app/features/chat/presentation/widget/message_status_ticks.dart';
import 'package:reacti_app/features/chat/presentation/widget/sender_message_widget.dart';
import 'package:reacti_app/gen/colors.gen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import '../../../../support/fake_video_player_platform.dart';

Widget _wrap(Widget child) => ScreenUtilInit(
  designSize: const Size(375, 812),
  minTextAdapt: true,
  // Scrollable, as in the chat list: the round reaction bubble is taller
  // than the test viewport.
  builder:
      (context, _) => MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: child)),
      ),
);

SenderMessageWidget _reaction({
  required bool isLocal,
  required bool isSeen,
  bool readReceiptsEnabled = true,
}) => SenderMessageWidget(
  message: '',
  time: 'now',
  file: 'fake/reaction.mp4',
  mediaType: 'reaction',
  messageType: 'reaction',
  isLocal: isLocal,
  isSeen: isSeen,
  readReceiptsEnabled: readReceiptsEnabled,
  messageId: 1,
  onLongPress: (_) {},
  onReply: () {},
);

/// The dot's decoration: a fill colour when watched, only a border when not.
BoxDecoration _dot(WidgetTester tester) {
  final c = tester.widget<Container>(
    find.descendant(
      of: find.byType(ReactionSeenDot),
      matching: find.byType(Container),
    ),
  );
  return c.decoration as BoxDecoration;
}

void main() {
  late VideoPlayerPlatform original;

  setUp(() => original = installFakeVideoPlayerPlatform());
  tearDown(() => VideoPlayerPlatform.instance = original);

  testWidgets('sent reaction, not yet watched -> hollow ring', (tester) async {
    await tester.pumpWidget(_wrap(_reaction(isLocal: false, isSeen: false)));
    await tester.pump(const Duration(seconds: 6));

    expect(find.byType(ReactionSeenDot), findsOneWidget);
    expect(_dot(tester).color, isNull);
    expect(_dot(tester).border, isNotNull);
  });

  testWidgets('watched reaction -> filled lime dot', (tester) async {
    await tester.pumpWidget(_wrap(_reaction(isLocal: false, isSeen: true)));
    await tester.pump(const Duration(seconds: 6));

    expect(find.byType(ReactionSeenDot), findsOneWidget);
    expect(_dot(tester).color, AppColors.allPrimaryColor);
  });

  testWidgets('receipts off -> hollow ring even when watched', (tester) async {
    await tester.pumpWidget(
      _wrap(
        _reaction(isLocal: false, isSeen: true, readReceiptsEnabled: false),
      ),
    );
    await tester.pump(const Duration(seconds: 6));

    expect(_dot(tester).color, isNull);
    expect(_dot(tester).border, isNotNull);
  });

  testWidgets('in-flight reaction -> spinner, no dot', (tester) async {
    await tester.pumpWidget(_wrap(_reaction(isLocal: true, isSeen: false)));
    await tester.pump(const Duration(seconds: 6));

    expect(find.byType(ReactionSeenDot), findsNothing);
    expect(find.byType(MessageStatusTicks), findsOneWidget);
  });
}

// Pins the sender-side reaction "watched" dot rendering across its states:
//   - in-flight (isLocal)      -> spinner, no dot
//   - sent, not yet watched    -> hollow grey ring
//   - watched (isSeen + on)    -> filled lime dot
//   - receipts off             -> stays a hollow ring even if isSeen
//
// The reaction renders a video; the fake platform resolves its controller with
// no timers, and the trailing pump drains the controls' 5s auto-hide timer.

import 'package:reacti_app/features/chat/model/inbox_response.dart';
import 'package:reacti_app/features/chat/presentation/widget/message_action_menu.dart';
import 'package:reacti_app/features/chat/presentation/widget/message_status_ticks.dart';
import 'package:reacti_app/features/chat/presentation/widget/sender_reply_quote.dart';
import 'package:flick_video_player/flick_video_player.dart';
import 'package:reacti_app/features/chat/logic/face_framing.dart';
import 'package:reacti_app/features/chat/presentation/widget/face_framed_video.dart';
import 'package:reacti_app/features/chat/presentation/widget/sender_message_widget.dart';
import 'package:reacti_app/helpers/face_framings.dart';
import 'package:reacti_app/helpers/feature_flags.dart';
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

  testWidgets('my reaction puts Full screen and Replay in the press-and-hold '
      'menu', (tester) async {
    await tester.pumpWidget(_wrap(_reaction(isLocal: false, isSeen: false)));
    await tester.pump(const Duration(seconds: 6));

    final bubble = tester.state(find.byType(SenderMessageWidget));
    final labels = [
      for (final a in (bubble as MessageMenuExtras).menuExtras) a.label,
    ];
    expect(labels, ['Full screen', 'Replay']);
  });

  testWidgets('my reaction shows what it answers as the quote above it, '
      'with no picture inside the face', (tester) async {
    await tester.pumpWidget(
      _wrap(
        SenderMessageWidget(
          message: '',
          time: 'now',
          file: 'fake/reaction.mp4',
          mediaType: 'reaction',
          messageType: 'reaction',
          isLocal: false,
          messageId: 1,
          replyTo: ReplyTo(
            id: 5,
            senderId: 7,
            file: 'https://example.invalid/original.jpg',
            mediaType: 'image',
          ),
          onLongPress: (_) {},
          onReply: () {},
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 6));

    expect(find.byKey(const Key('reaction-original')), findsNothing);
    expect(find.byType(SenderReplyQuote), findsOneWidget);
  });

  group('face framing of my own reaction circle', () {
    late FaceFramings realFramings;
    late _Framings framings;

    setUp(() {
      realFramings = faceFramings;
      faceFramings = framings = _Framings();
    });

    tearDown(() {
      FeatureFlags.debugResetInstance();
      faceFramings = realFramings;
    });

    testWidgets('switch off: the plain player, and nothing is looked at', (
      tester,
    ) async {
      FeatureFlags.debugInstance = FeatureFlags.withSource(_FlagSource(false));
      await tester.pumpWidget(_wrap(_reaction(isLocal: false, isSeen: false)));
      await tester.pump(const Duration(seconds: 6));

      expect(find.byType(FlickVideoWithControls), findsOneWidget);
      expect(find.byType(FaceFramedFlick), findsNothing);
      expect(framings.asked, isEmpty);
    });

    testWidgets('switch on: the circle asks where the face is and frames it', (
      tester,
    ) async {
      FeatureFlags.debugInstance = FeatureFlags.withSource(_FlagSource(true));
      await tester.pumpWidget(_wrap(_reaction(isLocal: false, isSeen: false)));
      await tester.pump(const Duration(seconds: 6));

      expect(find.byType(FaceFramedFlick), findsOneWidget);
      expect(find.byType(FlickVideoWithControls), findsNothing);
      expect(framings.asked, ['fake/reaction.mp4']);
    });
  });
}

/// A flag source that answers [on] for every flag.
class _FlagSource implements FlagSource {
  _FlagSource(this.on);

  final bool on;

  @override
  bool? cached(String key) => on;

  @override
  Future<void> reload(Iterable<String> keys) async {}
}

/// A finder of framings that finds no face and remembers what it was asked.
class _Framings extends FaceFramings {
  /// Every video asked about.
  final List<String> asked = [];

  @override
  Future<FaceFraming?> of(String source) async {
    asked.add(source);
    return null;
  }
}

// Render-state tests for the patent-flow widget.
//
// What this file covers:
//   The visual states ReceiverMessageWidget passes through during the
//   patent flow — plain text, blurred media (the sealed "Tap to open"
//   placeholder), and the "Reaction" bubble. If any of these visual
//   contracts break, this test fails.
//
// What this file does NOT cover (yet):
//   The actual interactive trigger:
//
//     tap blur placeholder
//       -> viewInboxImageRx.viewInboxImage(...).waitingForSuccess()
//          -> setState(_isBlurred = false)
//             -> recordVideoSilently()
//                -> sendMessageRx.sendMessage(type: "reaction", ...)
//
//   Locking that flow in a widget test requires either:
//
//     1. Refactoring ReceiverMessageWidget so the rx_* singletons,
//        recordVideoSilently(), and NavigationService context are
//        injected via constructor (proper DI), or
//     2. An integration_test/ test that boots a fake camera platform
//        channel + a fake HTTP server.
//
//   Both are tracked as Phase-4 follow-ups in docs/testing/inventory.md.
//   Until one lands, the *server-side* ReactionFlowTest.php is what
//   guarantees the loop end-to-end; this file guarantees the *visual
//   contract* the loop depends on.
//
// Convention this file establishes for future widget tests:
//   - Wrap the widget in `ScreenUtilInit` so `.h`/`.w`/`.r`/`.sp`
//     extensions resolve.
//   - Wrap in `MaterialApp(home: Material(...))` so MediaQuery,
//     Directionality, and theme are available.
//   - Avoid props that hit platform plugins (don't pass `fileType:
//     'video'` here — that initializes flick_video_player + the cache
//     and requires real video controllers).

import 'package:reacti_app/common_widget/avatar_circle.dart';
import 'package:reacti_app/common_widget/inbox_custom_network_image.dart';
import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/features/chat/model/inbox_response.dart';
import 'package:reacti_app/features/chat/presentation/widget/chat_bubble_layout.dart';
import 'package:reacti_app/features/chat/presentation/full_screen_video_viewer.dart';
import 'package:reacti_app/features/chat/presentation/widget/message_action_menu.dart';
import 'package:reacti_app/features/chat/presentation/widget/one_time_notice.dart';
import 'package:reacti_app/features/chat/presentation/widget/quoted_video_tile.dart';
import 'package:reacti_app/features/chat/presentation/widget/returned_reaction_bubble.dart';
import 'package:reacti_app/features/chat/presentation/widget/receiver_reply_quote.dart';
import 'package:reacti_app/helpers/di.dart';
import 'package:reacti_app/features/chat/presentation/widget/receiver_message_widget.dart';
import 'package:flick_video_player/flick_video_player.dart';
import 'package:reacti_app/features/chat/logic/face_framing.dart';
import 'package:reacti_app/features/chat/presentation/widget/custom_video_controls.dart';
import 'package:reacti_app/features/chat/presentation/widget/face_framed_video.dart';
import 'package:reacti_app/helpers/face_framings.dart';
import 'package:reacti_app/helpers/feature_flags.dart';
import 'package:reacti_app/helpers/video_controller_cache.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:reacti_app/features/tour/first_run_tour.dart';
import 'package:reacti_app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/presentation/watch_together_screen.dart';

import '../../../support/fake_video_player_platform.dart';
import '../../../support/test_storage.dart';

/// Wraps [child] in the minimum tree a [ReceiverMessageWidget] needs to
/// render, optionally under a specific [theme].
///
/// [ScreenUtilInit] makes the `.h`/`.w`/`.r`/`.sp` sizing extensions
/// resolve; the [MaterialApp]/[Scaffold] put [MediaQuery], [Directionality],
/// and the theme in scope.
Widget _wrap(Widget child, {ThemeData? theme}) {
  return ScreenUtilInit(
    designSize: const Size(375, 812),
    minTextAdapt: true,
    builder:
        (context, _) => MaterialApp(
          theme: theme,
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
  );
}

/// Builds a [ReceiverMessageWidget] with safe defaults so each test only
/// overrides the fields it actually exercises.
///
/// Deliberately never defaults `fileType` to `'video'`: that path boots
/// flick_video_player and needs real video controllers the test can't
/// provide.
ReceiverMessageWidget _build({
  String message = '',
  String? file,
  String? fileType,
  bool isBlurred = false,
  String? messageType,
  int? messageId = 1,
  int? userId = 2,
  String? firstName,
  bool isGroup = false,
  bool oneTime = false,
  ReplyTo? replyTo,
  bool closeToNext = false,
  bool startsRun = true,
  bool inCluster = false,
  String? time,
  WatchTogetherPair? watchTogether,
}) {
  return ReceiverMessageWidget(
    watchTogether: watchTogether,
    replyTo: replyTo,
    inCluster: inCluster,
    time: time,
    closeToNext: closeToNext,
    startsRun: startsRun,
    message: message,
    avatar: '',
    firstName: firstName,
    isGroup: isGroup,
    oneTime: oneTime,
    file: file,
    fileType: fileType,
    isBlurred: isBlurred,
    messageId: messageId,
    userId: userId,
    messageType: messageType,
    onUnblur: () {},
    onReply: () {},
    onLongPress: (_) {},
  );
}

void main() {
  // The bubble now reads the walkthrough flags while building a sealed tile
  // (to decide whether it carries the one-time "Sealed" tip), so storage has
  // to exist before any of these pump.
  setUp(() async {
    await initTestGetStorage();
    FirstRunTour.resetAll();
  });

  testWidgets('renders the plain text message body when not blurred', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(_build(message: 'hello world')));
    await tester.pump();

    expect(find.text('hello world'), findsOneWidget);
  });

  testWidgets('in a group, shows the avatar on a bubble that ends a run', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(_build(message: 'last one', isGroup: true)));
    await tester.pump();

    expect(find.byType(AvatarCircle), findsOneWidget);
  });

  testWidgets('in a group, the text that opens a run names its sender', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(_build(message: 'hi all', isGroup: true, firstName: 'Maya')),
    );
    await tester.pump();
    expect(find.byKey(const Key('bubble-sender-name')), findsOneWidget);
    expect(find.text('Maya'), findsOneWidget);

    // The next message of the same run does not repeat it.
    await tester.pumpWidget(
      _wrap(
        _build(
          message: 'hi all',
          isGroup: true,
          firstName: 'Maya',
          startsRun: false,
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('bubble-sender-name')), findsNothing);
  });

  testWidgets('a one-to-one text never names its sender', (tester) async {
    await tester.pumpWidget(_wrap(_build(message: 'hi', firstName: 'Maya')));
    await tester.pump();

    expect(find.byKey(const Key('bubble-sender-name')), findsNothing);
  });

  testWidgets('in a one-to-one chat there is no avatar beside a message', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(_build(message: 'hello')));
    await tester.pump();

    expect(find.byType(AvatarCircle), findsNothing);
  });

  testWidgets('a bubble close to the next one has no avatar and a small gap', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(_build(message: 'first of two', isGroup: true)),
    );
    await tester.pump();
    final apart = tester.getSize(find.byType(ReceiverMessageWidget)).height;

    await tester.pumpWidget(
      _wrap(_build(message: 'first of two', isGroup: true, closeToNext: true)),
    );
    await tester.pump();

    expect(find.byType(AvatarCircle), findsNothing);
    expect(
      tester.getSize(find.byType(ReceiverMessageWidget)).height,
      lessThan(apart),
    );
  });

  testWidgets('renders a caption UNDER the media, not above it', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        _build(
          message: 'at the beach',
          file: 'https://example.invalid/photo.jpg',
          fileType: 'image',
          isBlurred: true,
        ),
      ),
    );
    await tester.pump();

    // WhatsApp attaches the caption beneath its media; the sender side already
    // did, the receiver used to render the text first. Compare on-screen Y:
    // the blur placeholder (the media slot) must sit above the caption.
    final mediaY = tester.getTopLeft(find.text('Tap to open')).dy;
    final captionY = tester.getTopLeft(find.text('at the beach')).dy;

    expect(
      mediaY,
      lessThan(captionY),
      reason: 'media must render above its caption',
    );
  });

  testWidgets('shows the blur placeholder for media when isBlurred is true', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        _build(
          file: 'https://example.invalid/photo.jpg',
          fileType: 'image',
          isBlurred: true,
        ),
      ),
    );
    await tester.pump();

    // The "Tap to open" affordance is the only thing the
    // patent flow exposes to the receiver pre-tap. If this string moves
    // or the placeholder stops rendering for blurred media, the user
    // has no way to trigger mark-viewed → silent reaction.
    expect(find.text('Tap to open'), findsOneWidget);
  });

  // OWNER DECISION: sealed media stays completely sealed until the tap. The
  // card may say what is waiting and who sent it, but must carry no image,
  // no blur and no glimpse of the media.
  group('sealed card', () {
    ReceiverMessageWidget sealedPhoto({
      bool isGroup = false,
      bool oneTime = false,
    }) => _build(
      file: 'https://example.invalid/photo.jpg',
      fileType: 'image',
      isBlurred: true,
      firstName: 'Maya',
      isGroup: isGroup,
      oneTime: oneTime,
    );

    testWidgets('shows an opaque card with no image and no blur', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(sealedPhoto(), theme: AppTheme.dark));
      await tester.pump();

      expect(find.byKey(const Key('sealed-media-card')), findsOneWidget);
      expect(find.byType(InboxCustomNetworkImage), findsNothing);
      expect(find.byType(Image), findsNothing);
      expect(find.byType(ImageFiltered), findsNothing);
      expect(find.byType(BackdropFilter), findsNothing);
    });

    testWidgets('says "Tap to open" and nothing about the reaction', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(sealedPhoto(), theme: AppTheme.dark));
      await tester.pump();

      expect(find.text('Tap to open'), findsOneWidget);
      expect(find.text('Sealed photo'), findsNothing);
      // One-to-one: the top bar names the sender, the card does not.
      expect(find.text('Maya'), findsNothing);
      expect(find.byIcon(Icons.photo_camera_outlined), findsNothing);
      expect(find.textContaining('Your reaction'), findsNothing);
    });

    testWidgets('a group card names its sender and says nothing about the '
        'reaction either', (tester) async {
      await tester.pumpWidget(_wrap(sealedPhoto(isGroup: true)));
      await tester.pump();

      expect(find.byKey(const Key('sealed-card-name')), findsOneWidget);
      expect(find.text('Maya'), findsOneWidget);
      expect(find.textContaining('Your reaction'), findsNothing);
    });

    testWidgets('a group card that carries on a run does not repeat the name', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          _build(
            file: 'https://example.invalid/photo.jpg',
            fileType: 'image',
            isBlurred: true,
            firstName: 'Maya',
            isGroup: true,
            startsRun: false,
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('sealed-card-name')), findsNothing);
    });

    testWidgets('one-time media keeps its "1" and says "Tap to view once"', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(sealedPhoto(oneTime: true)));
      await tester.pump();

      expect(find.text('Tap to view once'), findsOneWidget);
      expect(find.text('Tap to open'), findsNothing);
      expect(find.byType(OneTimeBadge), findsOneWidget);
    });

    testWidgets('reads as one button to a screen reader', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_wrap(sealedPhoto()));
      await tester.pump();

      expect(
        find.bySemanticsLabel(
          RegExp(r'Sealed photo from Maya\. Tap to open\.'),
        ),
        findsOneWidget,
      );
      // Spoken or shown, the card never mentions the reaction.
      expect(find.bySemanticsLabel(RegExp('reaction')), findsNothing);
      handle.dispose();
    });

    testWidgets('stays legible in light mode (always-dark card)', (
      tester,
    ) async {
      await tester.pumpWidget(_wrap(sealedPhoto(), theme: AppTheme.light));
      await tester.pump();

      final label = tester.widget<Text>(find.text('Tap to open'));
      expect(label.style!.color, Colors.black);
    });
  });

  testWidgets('renders the reaction bubble when messageType is "reaction"', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        _build(
          file: 'https://example.invalid/reaction.mp4',
          fileType: 'reaction',
          messageType: 'reaction',
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(ReturnedReactionBubble), findsOneWidget);
  });

  testWidgets(
    'syncs local blur state when parent rebuilds with updated isBlurred',
    (tester) async {
      // First mount: blurred media → placeholder visible.
      await tester.pumpWidget(
        _wrap(
          _build(
            file: 'https://example.invalid/photo.jpg',
            fileType: 'image',
            isBlurred: true,
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Tap to open'), findsOneWidget);

      // Parent rebuilds with isBlurred:false. Per didUpdateWidget, the
      // local _isBlurred must follow. The placeholder should disappear.
      await tester.pumpWidget(
        _wrap(
          _build(
            file: 'https://example.invalid/photo.jpg',
            fileType: 'image',
            isBlurred: false,
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Tap to open'), findsNothing);
    },
  );

  // The returned reaction is the peak of the thread: "{name}'s reaction",
  // the clip in a lime-ringed circle, and a lime "Replay". Kept off the
  // video path on purpose (see the file header), so these check the frame
  // around the player, not playback.
  testWidgets('an opened photo is frameless, with the corners of a bubble', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(_build(file: 'https://example.invalid/p.jpg', fileType: 'image')),
    );
    await tester.pump();

    final clip = tester.widget<ClipRRect>(
      find
          .ancestor(
            of: find.byType(InboxCustomNetworkImage),
            matching: find.byType(ClipRRect),
          )
          .first,
    );
    expect(clip.borderRadius, chatBubbleRadius(outgoing: false));
  });

  group('returned reaction', () {
    ReceiverMessageWidget reaction({String? firstName, ReplyTo? replyTo}) =>
        _build(
          file: 'https://example.invalid/reaction.mp4',
          fileType: 'reaction',
          messageType: 'reaction',
          firstName: firstName,
          replyTo: replyTo,
        );

    /// A photo that the reaction answers, sent by user [senderId].
    ReplyTo photoFrom(int senderId) => ReplyTo(
      id: 5,
      senderId: senderId,
      file: 'https://example.invalid/original.jpg',
      mediaType: 'image',
    );

    // Achia, staging 1257: what a reaction answers is the quote above it,
    // as in the live app, never a picture inside the face.
    for (final (whose, sender) in [('my own', 99), ("someone else's", 7)]) {
      testWidgets('to $whose photo shows the quote above it and nothing '
          'inside the face', (tester) async {
        await appData.write(kKeyUserId, 99);
        addTearDown(() => appData.remove(kKeyUserId));
        await tester.pumpWidget(_wrap(reaction(replyTo: photoFrom(sender))));
        await tester.pump();

        expect(find.byType(ReceiverReplyQuote), findsOneWidget);
        expect(find.byKey(const Key('reaction-original')), findsNothing);
        expect(
          tester.getBottomLeft(find.byType(ReceiverReplyQuote)).dy,
          lessThanOrEqualTo(
            tester.getTopLeft(find.byKey(const Key('reaction-bubble'))).dy,
          ),
        );
      });
    }

    testWidgets("is one photo-shaped bubble named for a screen reader by the "
        "reactor, with the time in its corner", (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        _wrap(
          _build(
            file: 'https://example.invalid/reaction.mp4',
            fileType: 'reaction',
            messageType: 'reaction',
            firstName: 'Maya',
            time: '18:41',
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(ReturnedReactionBubble), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp("Maya's reaction")), findsOneWidget);
      // A one-to-one chat: the top bar says who it is, the corner only when.
      expect(find.text('18:41'), findsOneWidget);
      expect(find.text("Maya's reaction"), findsNothing);
      semantics.dispose();
    });

    testWidgets('in a group the corner says whose face it is', (tester) async {
      await tester.pumpWidget(
        _wrap(
          _build(
            file: 'https://example.invalid/reaction.mp4',
            fileType: 'reaction',
            messageType: 'reaction',
            firstName: 'Maya',
            isGroup: true,
            time: '18:41',
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Maya · 18:41'), findsOneWidget);
    });

    testWidgets('in a group reaction card: no picture beside it and no room '
        'kept for one', (tester) async {
      Future<double> leftEdge({required bool inCluster}) async {
        await tester.pumpWidget(
          _wrap(
            _build(
              file: 'https://example.invalid/reaction.mp4',
              fileType: 'reaction',
              messageType: 'reaction',
              firstName: 'Maya',
              isGroup: true,
              inCluster: inCluster,
            ),
          ),
        );
        await tester.pump();
        return tester.getTopLeft(find.byKey(const Key('reaction-bubble'))).dx;
      }

      final inCard = await leftEdge(inCluster: true);
      expect(find.byType(AvatarCircle), findsNothing);
      final alone = await leftEdge(inCluster: false);
      expect(find.byType(AvatarCircle), findsOneWidget);
      expect(inCard, lessThan(alone));
    });

    testWidgets('a sealed reaction adds nothing to the press-and-hold menu', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          _build(
            file: 'https://example.invalid/reaction.mp4',
            fileType: 'reaction',
            messageType: 'reaction',
            isBlurred: true,
          ),
        ),
      );
      await tester.pump();

      final bubble = tester.state(find.byType(ReceiverMessageWidget));
      expect((bubble as MessageMenuExtras).menuExtras, isEmpty);
    });

    testWidgets('a photo adds nothing to the press-and-hold menu', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          _build(
            file: 'https://example.invalid/photo.jpg',
            fileType: 'image',
            messageType: 'normal',
          ),
        ),
      );
      await tester.pump();

      final bubble = tester.state(find.byType(ReceiverMessageWidget));
      expect((bubble as MessageMenuExtras).menuExtras, isEmpty);
    });
  });

  group('an opened reaction with its player', () {
    const address = 'https://example.invalid/menu-reaction.mp4';
    late VideoPlayerPlatform realPlatform;

    setUp(() => realPlatform = installFakeVideoPlayerPlatform());

    tearDown(() async {
      await VideoControllerCache.clear();
      VideoPlayerPlatform.instance = realPlatform;
    });

    /// Takes the reaction off the screen and closes its player, then lets
    /// the player's own five-second timer run out.
    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(VideoControllerCache.clear);
      await tester.pump(const Duration(seconds: 6));
    }

    testWidgets('puts Full screen and Replay in the press-and-hold menu', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          _build(file: address, fileType: 'video', messageType: 'reaction'),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      final bubble = tester.state(find.byType(ReceiverMessageWidget));
      final labels = [
        for (final a in (bubble as MessageMenuExtras).menuExtras) a.label,
      ];
      // No "Watch together" here: this chat offered no pair for it.
      expect(labels, ['Full screen', 'Replay']);
      await close(tester);
    });

    testWidgets('a tap opens it full screen when Watch together is not '
        'offered', (tester) async {
      await tester.pumpWidget(
        _wrap(
          _build(file: address, fileType: 'video', messageType: 'reaction'),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.byKey(const Key('reaction-open')));
      // The page slides in over a few frames.
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(FullScreenVideoViewer), findsOneWidget);

      // Opening it big played it with sound; the cache's clean-up expects
      // a paused player.
      await tester.runAsync(
        () =>
            VideoControllerCache.getFlickManager(
              address,
            ).flickVideoManager!.videoPlayerController!.pause(),
      );
      await close(tester);
    });

    testWidgets('where a tap opens Watch together, the corner button opens '
        'the reaction alone, full screen', (tester) async {
      await tester.pumpWidget(
        _wrap(
          _build(
            file: address,
            fileType: 'video',
            messageType: 'reaction',
            watchTogether: const WatchTogetherPair(
              mediaUrl: 'https://example.invalid/photo.jpg',
              mediaIsVideo: false,
              reactionUrl: address,
              reactionLabel: 'Maya',
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.byKey(const Key('reaction-full-screen')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(FullScreenVideoViewer), findsOneWidget);

      await tester.runAsync(
        () =>
            VideoControllerCache.getFlickManager(
              address,
            ).flickVideoManager!.videoPlayerController!.pause(),
      );
      await close(tester);
    });

    testWidgets('without Watch together there is no corner button: the tap '
        'itself opens full screen', (tester) async {
      await tester.pumpWidget(
        _wrap(
          _build(file: address, fileType: 'video', messageType: 'reaction'),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('reaction-full-screen')), findsNothing);
      await close(tester);
    });

    testWidgets('a one-time reaction plays once: only Full screen in the '
        "menu, and the player keeps its own tap", (tester) async {
      await tester.pumpWidget(
        _wrap(
          _build(
            file: address,
            fileType: 'video',
            messageType: 'reaction',
            oneTime: true,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      final bubble = tester.state(find.byType(ReceiverMessageWidget));
      final labels = [
        for (final a in (bubble as MessageMenuExtras).menuExtras) a.label,
      ];
      expect(labels, ['Full screen']);
      expect(find.byKey(const Key('reaction-open')), findsNothing);
      await close(tester);
    });
  });

  group('face framing of the reaction circle', () {
    const address = 'https://example.invalid/framed-reaction.mp4';
    late VideoPlayerPlatform realPlatform;
    late FaceFramings realFramings;
    late _Framings framings;

    setUp(() {
      realPlatform = installFakeVideoPlayerPlatform();
      realFramings = faceFramings;
      faceFramings = framings = _Framings();
    });

    tearDown(() async {
      FeatureFlags.debugResetInstance();
      faceFramings = realFramings;
      await VideoControllerCache.clear();
      VideoPlayerPlatform.instance = realPlatform;
    });

    /// Shows a returned reaction with the face framing switch [on] or off.
    Future<void> show(
      WidgetTester tester, {
      required bool on,
      bool oneTime = false,
    }) async {
      FeatureFlags.debugInstance = FeatureFlags.withSource(_FlagSource(on));
      await tester.pumpWidget(
        _wrap(
          _build(
            file: address,
            fileType: 'video',
            messageType: 'reaction',
            oneTime: oneTime,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }

    /// Takes the reaction off the screen and closes its player (the circle
    /// plays by itself, in a loop), then lets the player's own five-second
    /// timer run out, so no test leaves one behind.
    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(VideoControllerCache.clear);
      await tester.pump(const Duration(seconds: 6));
    }

    testWidgets('switch off: the plain player, and nothing is looked at', (
      tester,
    ) async {
      await show(tester, on: false);

      expect(find.byType(FlickVideoWithControls), findsOneWidget);
      expect(find.byType(FaceFramedFlick), findsNothing);
      expect(framings.asked, isEmpty);
      await close(tester);
    });

    testWidgets('switch on: the circle asks where the face is and frames it', (
      tester,
    ) async {
      await show(tester, on: true);

      expect(find.byType(FaceFramedFlick), findsOneWidget);
      expect(find.byType(FlickVideoWithControls), findsNothing);
      expect(framings.asked, [address]);
      // The player's own controls are still there, over the framed picture.
      expect(find.byType(CustomFlickPortraitControls), findsOneWidget);
      await close(tester);
    });

    testWidgets('a one-time reaction is never looked at, switch on or not', (
      tester,
    ) async {
      await show(tester, on: true, oneTime: true);

      expect(find.byType(FaceFramedFlick), findsNothing);
      expect(framings.asked, isEmpty);
      await close(tester);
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

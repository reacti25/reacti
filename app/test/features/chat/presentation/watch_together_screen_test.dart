// Tests for "Watch together": when a reaction offers it
// (WatchTogetherPair.forReaction) and what the screen draws. The two players
// run on the fake video platform, which loads at once and never moves.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/features/chat/logic/clip_recipe.dart';
import 'package:reacti_app/features/chat/model/inbox_response.dart';
import 'package:reacti_app/features/chat/presentation/watch_together_screen.dart';
import 'package:reacti_app/helpers/clip_maker.dart';
import 'package:reacti_app/helpers/di.dart';
import 'package:reacti_app/helpers/feature_flags.dart';
import 'package:reacti_app/helpers/video_controller_cache.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import '../../../support/fake_video_player_platform.dart';
import '../../../support/test_storage.dart';

/// A flag source that answers [on] for every flag.
class _FlagSource implements FlagSource {
  _FlagSource(this.on);

  final bool on;

  @override
  bool? cached(String key) => on;

  @override
  Future<void> reload(Iterable<String> keys) async {}
}

/// A clip maker on a phone that cannot make clips.
class _NoClipMaker extends ClipMaker {
  @override
  bool get available => false;
}

/// A clip maker that can make clips here and never finishes one.
class _WaitingClipMaker extends ClipMaker {
  @override
  bool get available => true;

  @override
  Future<String> make({
    required String key,
    required String mediaUrl,
    required bool mediaIsVideo,
    required String reactionUrl,
    required ClipRecipe recipe,
    void Function(double fraction)? onProgress,
  }) => Completer<String>().future;

  @override
  Future<void> cancel() async {}
}

/// The fake platform, but every video is [size] big.
class _SizedVideoPlatform extends FakeVideoPlayerPlatform {
  _SizedVideoPlatform(this.size);

  final Size size;

  /// Every value the app-wide "mix with others" setting was given, in order.
  final List<bool> mixSettings = [];

  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async =>
      mixSettings.add(mixWithOthers);

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => Stream<VideoEvent>.value(
    VideoEvent(
      eventType: VideoEventType.initialized,
      duration: const Duration(seconds: 5),
      size: size,
    ),
  );
}

const _media = 'https://example.invalid/uploads/chat/video.mp4';
const _reaction = 'https://example.invalid/uploads/chat/reaction.mp4';

/// The original of a reaction: a video I (user 5) sent, open to the viewer.
ReplyTo _original({
  dynamic file = _media,
  String? mediaType = 'video',
  dynamic isBlurred = false,
}) => ReplyTo(
  id: 7,
  senderId: 5,
  file: file,
  mediaType: mediaType,
  isBlurred: isBlurred,
);

/// [WatchTogetherPair.forReaction] for a friend's uploaded reaction, with one
/// thing changed per test.
WatchTogetherPair? _pairFor({
  dynamic original = const Object(),
  String? messageType = 'reaction',
  dynamic reactionFile = _reaction,
  int? mediaOffsetMs,
  bool oneTime = false,
  bool isLocal = false,
  bool mine = false,
  bool sealed = false,
}) => WatchTogetherPair.forReaction(
  original: identical(original, const Object()) ? _original() : original,
  messageType: messageType,
  reactionFile: reactionFile,
  reactionId: 11,
  mediaOffsetMs: mediaOffsetMs,
  oneTime: oneTime,
  isLocal: isLocal,
  mine: mine,
  sealed: sealed,
  reactorName: 'Maya',
);

Future<void> _open(WidgetTester tester, WatchTogetherPair pair) async {
  await tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(375, 812),
      builder: (_, _) => MaterialApp(home: WatchTogetherScreen(pair: pair)),
    ),
  );
  // Both players load, then the pair starts.
  await tester.pump();
  await tester.pump();
}

/// Takes the screen down so its players and timer are closed.
Future<void> _close(WidgetTester tester) =>
    tester.pumpWidget(const SizedBox.shrink());

void main() {
  late VideoPlayerPlatform realPlatform;

  setUp(() async {
    await initTestGetStorage();
    await appData.write(kKeyUserId, 5);
    FeatureFlags.debugInstance = FeatureFlags.withSource(_FlagSource(true));
    realPlatform = installFakeVideoPlayerPlatform();
  });

  tearDown(() {
    FeatureFlags.debugResetInstance();
    VideoPlayerPlatform.instance = realPlatform;
  });

  group('WatchTogetherPair.forReaction', () {
    test('a friend\'s reaction to my video can be watched together', () {
      final pair = _pairFor(mediaOffsetMs: -300)!;

      expect(pair.mediaUrl, _media);
      expect(pair.mediaIsVideo, isTrue);
      expect(pair.reactionUrl, _reaction);
      expect(pair.reactionLabel, 'Maya');
      expect(pair.mediaLabel, 'You sent');
      expect(pair.offsetMs, -300);
      expect(pair.viewerIsReactor, isFalse);
    });

    test('my own reaction is labelled "You", and the media has no label', () {
      final pair =
          WatchTogetherPair.forReaction(
            original: ReplyTo(
              id: 7,
              senderId: 42,
              file: 'https://example.invalid/uploads/chat/photo.jpg',
              mediaType: 'image',
            ),
            messageType: 'reaction',
            reactionFile: _reaction,
            reactionId: 11,
            mediaOffsetMs: null,
            oneTime: false,
            isLocal: false,
            mine: true,
          )!;

      expect(pair.reactionLabel, 'You');
      expect(pair.mediaLabel, isNull);
      expect(pair.mediaIsVideo, isFalse);
      expect(pair.viewerIsReactor, isTrue);
    });

    test('it is hidden while the flag is off', () {
      FeatureFlags.debugInstance = FeatureFlags.withSource(_FlagSource(false));

      expect(_pairFor(), isNull);
    });

    test('it is hidden for anything that is not an open, uploaded reaction '
        'to media the viewer can see', () {
      expect(_pairFor(messageType: 'normal'), isNull);
      expect(_pairFor(oneTime: true), isNull);
      expect(_pairFor(isLocal: true), isNull);
      expect(_pairFor(sealed: true), isNull);
      expect(_pairFor(reactionFile: '/data/tmp/reaction.mp4'), isNull);
      expect(_pairFor(original: null), isNull);
      // The original was deleted or erased (no file), or is a one-timer.
      expect(_pairFor(original: _original(file: null)), isNull);
      // The original is still sealed for the viewer.
      expect(_pairFor(original: _original(isBlurred: true)), isNull);
      expect(_pairFor(original: _original(isBlurred: 1)), isNull);
      // Not a photo or a video.
      expect(_pairFor(original: _original(mediaType: 'file')), isNull);
    });
  });

  group('WatchTogetherScreen', () {
    testWidgets('tall media sits beside the face, each half labelled', (
      tester,
    ) async {
      VideoPlayerPlatform.instance = _SizedVideoPlatform(const Size(9, 16));

      await _open(tester, _pairFor()!);

      expect(find.byKey(const Key('watch-together-tall')), findsOneWidget);
      expect(find.byKey(const Key('watch-together-wide')), findsNothing);
      final media = tester.getCenter(
        find.byKey(const Key('watch-together-media')),
      );
      final face = tester.getCenter(
        find.byKey(const Key('watch-together-reaction')),
      );
      expect(media.dx, lessThan(face.dx));
      expect(media.dy, face.dy);
      expect(find.text('You sent'), findsOneWidget);
      expect(find.text('Maya'), findsOneWidget);

      await _close(tester);
    });

    testWidgets('on Android both players may run at once, and the app-wide '
        'setting is put back for the chat', (tester) async {
      // The test host counts as Android.
      final platform = _SizedVideoPlatform(const Size(9, 16));
      VideoPlayerPlatform.instance = platform;

      await _open(tester, _pairFor()!);

      expect(platform.mixSettings, [true, true, false]);

      await _close(tester);
    });

    testWidgets('opening pauses a chat video that is playing, without '
        'redrawing the chat in mid-build', (tester) async {
      const chatVideo = 'https://reacti.test/chat-video.mp4';
      final chatPlayer =
          VideoControllerCache.getFlickManager(
            chatVideo,
          ).flickVideoManager!.videoPlayerController!;

      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(375, 812),
          builder:
              (_, _) => MaterialApp(
                home: Builder(
                  builder:
                      (context) => Column(
                        children: [
                          // Stands in for the chat's bubble: it redraws
                          // whenever its player changes.
                          ListenableBuilder(
                            listenable: chatPlayer,
                            builder: (_, _) => const SizedBox.shrink(),
                          ),
                          TextButton(
                            onPressed:
                                () => WatchTogetherScreen.open(
                                  context,
                                  _pairFor()!,
                                ),
                            child: const Text('open'),
                          ),
                        ],
                      ),
                ),
              ),
        ),
      );
      await tester.pump();
      await chatPlayer.play();
      expect(chatPlayer.value.isPlaying, isTrue);

      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(chatPlayer.value.isPlaying, isFalse);

      await _close(tester);
      // The chat's player keeps a few seconds' timer of its own: close it
      // and let that run out before the test ends.
      VideoControllerCache.clear();
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('wide media sits above the face', (tester) async {
      VideoPlayerPlatform.instance = _SizedVideoPlatform(const Size(16, 9));

      await _open(tester, _pairFor()!);

      expect(find.byKey(const Key('watch-together-wide')), findsOneWidget);
      final media = tester.getCenter(
        find.byKey(const Key('watch-together-media')),
      );
      final face = tester.getCenter(
        find.byKey(const Key('watch-together-reaction')),
      );
      expect(media.dy, lessThan(face.dy));

      await _close(tester);
    });

    testWidgets('a tap pauses the pair and a second tap carries on', (
      tester,
    ) async {
      await _open(tester, _pairFor()!);
      expect(find.byKey(const Key('watch-together-paused')), findsNothing);

      await tester.tap(find.byKey(const Key('watch-together-pair')));
      await tester.pump();
      expect(find.byKey(const Key('watch-together-paused')), findsOneWidget);

      await tester.tap(find.byKey(const Key('watch-together-pair')));
      await tester.pump();
      expect(find.byKey(const Key('watch-together-paused')), findsNothing);

      await _close(tester);
    });

    testWidgets('Share shows only where clips can be made, and opens the '
        'share sheet', (tester) async {
      final real = clipMaker;
      addTearDown(() => clipMaker = real);
      clipMaker = _NoClipMaker();
      await _open(tester, _pairFor()!);
      expect(find.byKey(const Key('watch-together-share')), findsNothing);
      await _close(tester);

      clipMaker = _WaitingClipMaker();
      await _open(tester, _pairFor()!);

      await tester.tap(find.byKey(const Key('watch-together-share')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Making your clip'), findsOneWidget);
      // Sharing pauses the pair behind the sheet.
      expect(find.byKey(const Key('watch-together-paused')), findsOneWidget);

      await _close(tester);
    });

    testWidgets('the sound button switches between on and off', (tester) async {
      await _open(tester, _pairFor()!);
      expect(find.byTooltip('Sound off'), findsOneWidget);

      await tester.tap(find.byKey(const Key('watch-together-sound')));
      await tester.pump();

      expect(find.byTooltip('Sound on'), findsOneWidget);

      await _close(tester);
    });
  });
}

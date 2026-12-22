// Tests for "Watch together": when a reaction offers it
// (WatchTogetherPair.forReaction) and what the screen draws. The two players
// run on the fake video platform, which loads at once and never moves.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/logic/clip_recipe.dart';
import 'package:reacti_app/features/chat/logic/face_framing.dart';
import 'package:reacti_app/features/chat/model/inbox_response.dart';
import 'package:reacti_app/features/chat/presentation/watch_together_screen.dart';
import 'package:reacti_app/helpers/clip_maker.dart';
import 'package:reacti_app/helpers/face_framings.dart';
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

/// A finder of framings that answers [framing] at once, without a phone.
class _Framings extends FaceFramings {
  _Framings([this.framing]);

  /// What every reaction is framed as; null is "no face".
  final FaceFraming? framing;

  @override
  Future<FaceFraming?> of(String source) async => framing;
}

/// The framing of a face that stays low in the reaction's picture.
FaceFraming get _lowFace =>
    FaceFraming.fromRaw([
      6,
      for (var i = 0; i < 6; i++) ...[i * 500, 0.25, 0.65, 0.5, 0.3],
    ])!;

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

/// A wide media video and a tall reaction: players are made reaction first.
class _TallFaceVideoPlatform extends _SizedVideoPlatform {
  _TallFaceVideoPlatform() : super(const Size(16, 9));

  int? _reactionPlayer;

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) {
    _reactionPlayer ??= playerId;
    return Stream<VideoEvent>.value(
      VideoEvent(
        eventType: VideoEventType.initialized,
        duration: const Duration(seconds: 5),
        size: playerId == _reactionPlayer ? const Size(9, 16) : size,
      ),
    );
  }
}

/// Tall videos that can be told they reached their end, and that remember
/// every "play" and every move.
class _EndingVideoPlatform extends _SizedVideoPlatform {
  _EndingVideoPlatform() : super(const Size(9, 16));

  final _events = StreamController<VideoEvent>.broadcast();

  /// How many times a player was told to play.
  int plays = 0;

  /// Every position a player was moved to, in order.
  final List<Duration> seeks = [];

  /// Whether the last thing the players were told was to play.
  bool playing = false;

  /// While set, a player's move takes until this completes, as on a slow
  /// phone.
  Completer<void>? slowSeek;

  /// Tells the players their video has ended.
  void end() => _events.add(VideoEvent(eventType: VideoEventType.completed));

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) async* {
    yield* super.videoEventsFor(playerId);
    yield* _events.stream;
  }

  @override
  Future<void> play(int playerId) async {
    plays++;
    playing = true;
  }

  @override
  Future<void> pause(int playerId) async => playing = false;

  @override
  Future<void> seekTo(int playerId, Duration position) async {
    seeks.add(position);
    await slowSeek?.future;
  }
}

const _media = 'https://example.invalid/uploads/chat/video.mp4';
const _reaction = 'https://example.invalid/uploads/chat/reaction.mp4';

/// The original of a reaction: a video, open to the viewer.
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
  bool isGroup = false,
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
  isGroup: isGroup,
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
    FeatureFlags.debugInstance = FeatureFlags.withSource(_FlagSource(true));
    realPlatform = installFakeVideoPlayerPlatform();
    // No phone here to look for faces: every reaction shows its middle
    // unless a test says where the face is.
    faceFramings = _Framings();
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
      expect(pair.offsetMs, -300);
      expect(pair.viewerIsReactor, isFalse);
    });

    test('my own reaction is labelled "You"', () {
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
    testWidgets('tall media sits beside the face, both taller than 9:16, '
        'with no names in a private chat', (tester) async {
      // A phone's shape: the test window is wider than tall otherwise.
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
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
      final half = tester.getSize(
        find.byKey(const Key('watch-together-media')),
      );
      expect(half.height / half.width, greaterThan(16 / 9));
      expect(find.text('Maya'), findsNothing);

      await _close(tester);
    });

    testWidgets("in a group, someone else's face carries their name", (
      tester,
    ) async {
      await _open(tester, _pairFor(isGroup: true)!);
      expect(find.text('Maya'), findsOneWidget);
      await _close(tester);

      await _open(tester, _pairFor(isGroup: true, mine: true)!);
      expect(find.text('You'), findsNothing);
      await _close(tester);
    });

    testWidgets('the pair starts over when the reaction ends', (tester) async {
      final platform = _EndingVideoPlatform();
      VideoPlayerPlatform.instance = platform;
      await _open(tester, _pairFor()!);
      final playsBefore = platform.plays;
      platform.seeks.clear();

      platform.end();
      await tester.pump();
      // The screen compares the players a few times a second.
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();

      expect(platform.seeks.last, Duration.zero);
      expect(platform.plays, greaterThan(playsBefore));
      expect(find.byKey(const Key('watch-together-paused')), findsNothing);

      await _close(tester);
    });

    testWidgets('a tap while the pair is starting over still pauses it', (
      tester,
    ) async {
      final platform = _EndingVideoPlatform();
      VideoPlayerPlatform.instance = platform;
      await _open(tester, _pairFor()!);

      platform.end();
      await tester.pump();
      platform.seeks.clear();
      final slowSeek = platform.slowSeek = Completer<void>();
      // The screen sees the end and begins to move both players back.
      await tester.pump(const Duration(milliseconds: 300));
      expect(platform.seeks, isNotEmpty);

      await tester.tap(find.byKey(const Key('watch-together-pair')));
      await tester.pump();
      slowSeek.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byKey(const Key('watch-together-paused')), findsOneWidget);
      expect(platform.playing, isFalse);

      await _close(tester);
    });

    testWidgets('dragging the progress line moves both halves to that moment, '
        'and the pair carries on when the finger lifts', (tester) async {
      final platform = _EndingVideoPlatform();
      VideoPlayerPlatform.instance = platform;
      await _open(tester, _pairFor()!);
      final playsBefore = platform.plays;
      platform.seeks.clear();
      final line = tester.getRect(
        find.byKey(const Key('watch-together-scrub')),
      );

      // Down at a quarter of the line, dragged to its middle.
      final finger = await tester.startGesture(
        Offset(line.left + line.width / 4, line.center.dy),
      );
      await tester.pump();
      // Held: the pair waits without the "paused" mark over it.
      expect(find.byKey(const Key('watch-together-paused')), findsNothing);
      await finger.moveTo(Offset(line.left + line.width / 3, line.center.dy));
      await finger.moveTo(line.center);
      await tester.pump();
      await finger.up();
      await tester.pump();
      await tester.pump();

      // The videos are five seconds long: the middle is 2.5 s, in both.
      expect(platform.seeks.length, greaterThanOrEqualTo(2));
      expect(
        platform.seeks.sublist(platform.seeks.length - 2),
        everyElement(const Duration(milliseconds: 2500)),
      );
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byKey(const Key('watch-together-progress')),
            )
            .value,
        closeTo(0.5, 0.01),
      );
      expect(platform.plays, greaterThan(playsBefore));

      await _close(tester);
    });

    testWidgets('a tap on the progress line jumps there, and a paused pair '
        'stays paused', (tester) async {
      final platform = _EndingVideoPlatform();
      VideoPlayerPlatform.instance = platform;
      await _open(tester, _pairFor()!);
      await tester.tap(find.byKey(const Key('watch-together-pair')));
      await tester.pump();
      final playsBefore = platform.plays;
      final line = tester.getRect(
        find.byKey(const Key('watch-together-scrub')),
      );

      await tester.tapAt(Offset(line.left + line.width * 0.8, line.center.dy));
      await tester.pump();
      await tester.pump();

      expect(platform.seeks.last, const Duration(seconds: 4));
      expect(platform.plays, playsBefore);
      expect(find.byKey(const Key('watch-together-paused')), findsOneWidget);

      await _close(tester);
    });

    testWidgets('a flick down closes the screen', (tester) async {
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(375, 812),
          builder:
              (_, _) => MaterialApp(
                home: Builder(
                  builder:
                      (context) => TextButton(
                        onPressed:
                            () =>
                                WatchTogetherScreen.open(context, _pairFor()!),
                        child: const Text('open'),
                      ),
                ),
              ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final pair = find.byKey(const Key('watch-together-pair'));
      expect(pair, findsOneWidget);

      await tester.fling(pair, const Offset(0, 300), 1000);
      await tester.pumpAndSettle();

      expect(pair, findsNothing);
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

    testWidgets('the face half is framed around the face once the phone '
        'found it', (tester) async {
      VideoPlayerPlatform.instance = _SizedVideoPlatform(const Size(16, 9));
      final pane = find.byKey(const Key('watch-together-reaction'));
      // How far the middle of the reaction's whole picture sits under the
      // middle of its place: 0 shows the middle of the picture.
      double pictureBelowMiddle() =>
          tester
              .getCenter(
                find.descendant(
                  of: pane,
                  matching: find.byKey(const Key('face-framed-picture')),
                ),
              )
              .dy -
          tester.getCenter(pane).dy;

      // No face found: the middle of the picture.
      await _open(tester, _pairFor()!);
      expect(pictureBelowMiddle(), closeTo(0, 0.01));
      await _close(tester);

      // Under wide media the face's place is wide too, so a tall reaction
      // loses top and bottom; with a low face it loses more of its top.
      VideoPlayerPlatform.instance = _TallFaceVideoPlatform();
      faceFramings = _Framings(_lowFace);
      await _open(tester, _pairFor()!);
      // The picture glides over to the face.
      await tester.pump(const Duration(milliseconds: 400));

      expect(pictureBelowMiddle(), lessThan(-10));

      await _close(tester);
    });

    testWidgets('a tap on the face watches it alone, the media in a small '
        'window, and a tap on that window brings them back side by side', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final media = find.byKey(const Key('watch-together-media'));
      final face = find.byKey(const Key('watch-together-reaction'));
      final pair = find.byKey(const Key('watch-together-pair'));
      await _open(tester, _pairFor()!);
      final sideBySide = tester.getSize(face);
      // The face says what a tap on it does.
      expect(
        find.descendant(
          of: face,
          matching: find.byIcon(Icons.open_in_full_rounded),
        ),
        findsOneWidget,
      );

      await tester.tap(face);
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(tester.getSize(face), tester.getSize(pair));
      expect(tester.getSize(media).width, lessThan(sideBySide.width));
      expect(
        tester.getCenter(media).dx,
        greaterThan(tester.getCenter(face).dx),
      );
      // Watching alone is still watching: it did not pause.
      expect(find.byKey(const Key('watch-together-paused')), findsNothing);

      await tester.tap(media);
      await tester.pumpAndSettle(const Duration(milliseconds: 50));
      expect(tester.getSize(face), sideBySide);
      expect(tester.getCenter(media).dx, lessThan(tester.getCenter(face).dx));

      await _close(tester);
    });

    testWidgets('while the face is alone, a tap on it pauses', (tester) async {
      await _open(tester, _pairFor()!);
      await tester.tap(find.byKey(const Key('watch-together-reaction')));
      await tester.pumpAndSettle(const Duration(milliseconds: 50));

      await tester.tap(find.byKey(const Key('watch-together-reaction')));
      await tester.pump();
      expect(find.byKey(const Key('watch-together-paused')), findsOneWidget);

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
      // Sharing pauses the pair behind the sheet...
      expect(find.byKey(const Key('watch-together-paused')), findsOneWidget);

      // ...and it carries on once the sheet is closed.
      await tester.tap(find.byKey(const Key('clip-share-cancel')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(const Key('watch-together-paused')), findsNothing);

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

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import '../../../analytics/analytics_locator.dart';
import '../../../analytics/events.dart';
import '../../../common_widget/inbox_custom_network_image.dart';
import '../../../helpers/clip_maker.dart';
import '../../../helpers/face_framings.dart';
import '../../../helpers/feature_flags.dart';
import '../../../helpers/video_controller_cache.dart';
import '../../../theme/app_theme.dart';
import '../logic/clip_recipe.dart';
import '../logic/face_framing.dart';
import '../logic/pair_layout.dart';
import '../logic/pair_timeline.dart';
import 'clip_share_sheet.dart';
import 'media_seal.dart';
import 'widget/face_framed_video.dart';

/// One media and the reaction to it, as "Watch together" needs them.
class WatchTogetherPair {
  /// Describes the pair to play.
  ///
  /// [mediaUrl] is the photo or video that was sent ([mediaIsVideo] says
  /// which) and [reactionUrl] the reaction clip. [offsetMs] is the reaction's
  /// measured `media_offset_ms`; null plays the two as "started together".
  /// [reactionLabel] names the face ("You", or the friend's first name);
  /// the screen shows it only where it tells something: on someone else's
  /// face in a group ([isGroup], [viewerIsReactor]).
  const WatchTogetherPair({
    required this.mediaUrl,
    required this.mediaIsVideo,
    required this.reactionUrl,
    required this.reactionLabel,
    this.offsetMs,
    this.reactionId,
    this.isGroup = false,
    this.viewerIsReactor = false,
  });

  /// The photo or video that was sent.
  final String mediaUrl;

  /// Whether [mediaUrl] is a video (otherwise a photo).
  final bool mediaIsVideo;

  /// The reaction clip.
  final String reactionUrl;

  /// Short name for the reaction half.
  final String reactionLabel;

  /// Where the media was when the reaction's recording began; see
  /// [PairTimeline].
  final int? offsetMs;

  /// The reaction message's id. It names the shared clip kept on the phone;
  /// null (a pair built by hand) offers no Share.
  final int? reactionId;

  /// Whether the pair comes from a group chat.
  final bool isGroup;

  /// Whether the person watching is the one who reacted.
  final bool viewerIsReactor;

  /// The pair for one reaction message, or null when it cannot be watched
  /// together (null hides the button).
  ///
  /// [original] is the reaction's `ReplyTo` (one-to-one or group model, so
  /// loosely typed), [reactionFile] its clip and [reactionId] its id. It is offered only when the
  /// `watch_together` flag is on, the message is a reaction that is neither
  /// one-time, still [sealed] for the viewer nor still uploading ([isLocal]),
  /// and both files are on the server and open to the viewer: an original
  /// that was deleted, erased or is still sealed has no usable file. The
  /// viewer's own fresh reaction is a local file until the chat reloads from
  /// the server, a moment after the upload; the button appears then.
  ///
  /// [mine] says the viewer recorded this reaction; [reactorName] is the
  /// friend's first name otherwise.
  static WatchTogetherPair? forReaction({
    required dynamic original,
    required String? messageType,
    required dynamic reactionFile,
    required int? reactionId,
    required int? mediaOffsetMs,
    required bool oneTime,
    required bool isLocal,
    required bool mine,
    bool sealed = false,
    String? reactorName,
    bool isGroup = false,
  }) {
    if (!FeatureFlags.instance.isEnabled(Flags.watchTogether)) return null;
    if (messageType != 'reaction' || oneTime || isLocal || sealed) return null;
    if (original == null || !_onServer(reactionFile)) return null;
    final mediaType = original.mediaType;
    if (!_onServer(original.file) || isMediaSealed(original.isBlurred)) {
      return null;
    }
    if (mediaType != 'image' && mediaType != 'video') return null;
    final name = reactorName?.trim() ?? '';
    return WatchTogetherPair(
      mediaUrl: original.file as String,
      mediaIsVideo: mediaType == 'video',
      reactionUrl: reactionFile as String,
      reactionLabel: mine ? 'You' : (name.isEmpty ? 'Reaction' : name),
      offsetMs: mediaOffsetMs,
      reactionId: reactionId,
      isGroup: isGroup,
      viewerIsReactor: mine,
    );
  }

  /// Whether [file] is a file on the server (a web address), not a local
  /// path or nothing.
  static bool _onServer(dynamic file) =>
      file is String && file.startsWith('http');
}

/// Plays a media and the reaction to it side by side, in step.
///
/// Tall media sits beside the face; wide media sits above it ([PairLayout]).
/// The pair plays for as long as the reaction lasts ([PairTimeline]) and then
/// starts over, until it is paused or closed. The reaction's sound plays; the
/// media's own sound stays off, because the reaction's microphone already
/// recorded it.
///
/// The screen is the pair and little else: Close, Sound, one thin line of
/// progress, which a finger can drag to any moment, and Share.
///
/// The screen owns its two players. It does not use the chat's cached ones,
/// which allow a single video at a time; it pauses those while it is open.
class WatchTogetherScreen extends StatefulWidget {
  /// Creates the screen for [pair].
  const WatchTogetherScreen({super.key, required this.pair});

  /// The media and reaction to play.
  final WatchTogetherPair pair;

  /// Opens the screen for [pair] over the chat.
  static Future<void> open(BuildContext context, WatchTogetherPair pair) {
    // The chat lets one video play at a time; this screen plays its own two.
    // Paused here, on the tap, and not while the screen builds: a pause tells
    // the chat's players to redraw, which Flutter refuses in mid-build.
    VideoControllerCache.pauseAllOtherVideos('');
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => WatchTogetherScreen(pair: pair),
      ),
    );
  }

  @override
  State<WatchTogetherScreen> createState() => _WatchTogetherScreenState();
}

/// Loads the two players, keeps them in step and draws the pair.
class _WatchTogetherScreenState extends State<WatchTogetherScreen> {
  /// How loud the media's own sound is. Zero: the reaction's microphone
  /// already recorded it, and two copies a moment apart would echo.
  ///
  /// ponytail: a constant, to be set by ear on staging; make it a mix the
  /// viewer can change only if listeners ask for it.
  static const double _mediaVolume = 0;

  /// How far the media may drift from where it should be before it is moved.
  static const Duration _driftAllowed = Duration(milliseconds: 150);

  /// How often the two players are compared.
  static const Duration _syncEvery = Duration(milliseconds: 250);

  /// Lets both players run at once on Android, which otherwise pauses one of
  /// two. iPhone needs nothing, and its audio settings, which the silent
  /// recording depends on, are left alone.
  static final VideoPlayerOptions? _together =
      defaultTargetPlatform == TargetPlatform.android
          ? VideoPlayerOptions(mixWithOthers: true)
          : null;

  late VideoPlayerController _reaction;
  VideoPlayerController? _media;
  PairTimeline? _timeline;
  Timer? _sync;
  ImageStream? _photoStream;
  ImageStreamListener? _photoListener;

  /// Width over height of the media; decides beside (tall) or above (wide).
  double _mediaAspect = 9 / 16;

  /// How to frame the reaction around its face, once the phone has looked
  /// ([FaceFramings]). Null shows the middle.
  FaceFraming? _framing;
  bool _failed = false;
  bool _playing = false;
  bool _muted = false;
  bool _comparing = false;

  /// Whether a finger is on the progress line.
  bool _scrubbing = false;

  /// Whether the reaction fills the screen with the media in a small window
  /// in its corner, as in a video call, instead of the two side by side.
  bool _alone = false;

  /// How long the panes take to move between side by side and alone.
  static const Duration _focusMove = Duration(milliseconds: 250);

  /// Whether the pair carries on once the finger lifts: it was playing when
  /// the finger came down.
  bool _resumeAfterScrub = false;

  /// The finger coming down, still being handled: the lift waits for it.
  Future<void>? _scrubStart;

  /// The moment of the pair asked for and not yet shown, 0 to 1.
  double? _wanted;

  /// The moves to [_wanted] under way; null when the players are at rest.
  Future<void>? _move;

  /// How much of the pair has played, 0 to 1.
  final ValueNotifier<double> _progress = ValueNotifier(0);

  @override
  void initState() {
    super.initState();
    _trackOpened();
    _load();
    _findFraming();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!widget.pair.mediaIsVideo && _photoStream == null) _measurePhoto();
  }

  @override
  void dispose() {
    _sync?.cancel();
    final listener = _photoListener;
    if (listener != null) _photoStream?.removeListener(listener);
    _reaction.dispose();
    _media?.dispose();
    _progress.dispose();
    super.dispose();
  }

  /// Counts the opening (metadata only). Never affects the screen.
  void _trackOpened() {
    final pair = widget.pair;
    try {
      analytics.track(Events.watchTogetherOpened, {
        Props.scope: pair.isGroup ? 'group' : 'private',
        Props.mediaKind: pair.mediaIsVideo ? 'video' : 'image',
        Props.viewerRole: pair.viewerIsReactor ? 'reactor' : 'sender',
        Props.exactTiming: pair.offsetMs != null,
      });
    } catch (_) {}
  }

  /// Looks for the face while the players load. It never holds the screen
  /// up: the half glides over to the face when the answer comes.
  Future<void> _findFraming() async {
    final framing = await faceFramings.of(widget.pair.reactionUrl);
    if (framing != null && mounted) setState(() => _framing = framing);
  }

  /// Reads the photo's shape from the very image the chat already loaded.
  void _measurePhoto() {
    final stream = InboxCustomNetworkImage.providerOf(
      context,
      widget.pair.mediaUrl,
    ).resolve(createLocalImageConfiguration(context));
    final listener = ImageStreamListener((info, _) {
      if (!mounted) return;
      setState(() => _mediaAspect = info.image.width / info.image.height);
    }, onError: (_, _) {});
    _photoStream = stream;
    _photoListener = listener;
    stream.addListener(listener);
  }

  /// Opens both players, then starts the pair. A failure shows "try again".
  Future<void> _load() async {
    final pair = widget.pair;
    _reaction = VideoPlayerController.networkUrl(
      Uri.parse(pair.reactionUrl),
      videoPlayerOptions: _together,
    );
    final media =
        pair.mediaIsVideo
            ? VideoPlayerController.networkUrl(
              Uri.parse(pair.mediaUrl),
              videoPlayerOptions: _together,
            )
            : null;
    _media = media;
    try {
      await Future.wait([
        _reaction.initialize(),
        if (media != null) media.initialize(),
      ]);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
      return;
    } finally {
      // On Android that option is one setting for the whole app, applied to
      // every player made after it: put it back, or the chat's later videos
      // would play over other apps' sound.
      if (_together != null) {
        await VideoPlayerPlatform.instance.setMixWithOthers(false);
      }
    }
    if (!mounted) return;
    _timeline = PairTimeline(
      reaction: _reaction.value.duration,
      media: media?.value.duration,
      offsetMs: pair.offsetMs ?? 0,
    );
    if (media != null) _mediaAspect = media.value.aspectRatio;
    await media?.setVolume(_mediaVolume);
    _playing = true;
    await _restart();
  }

  /// Closes the players that failed and tries again.
  Future<void> _retry() async {
    await _reaction.dispose();
    await _media?.dispose();
    if (!mounted) return;
    setState(() => _failed = false);
    await _load();
  }

  /// Plays the pair from its first moment, unless it is paused while the
  /// players are still on their way there.
  Future<void> _restart() async {
    final timeline = _timeline;
    if (timeline == null) return;
    await _reaction.seekTo(timeline.reactionAt(Duration.zero));
    await _media?.seekTo(timeline.mediaAt(Duration.zero));
    if (!mounted) return;
    _progress.value = 0;
    if (_playing) await _play();
  }

  /// Plays both halves. [_playing] changes before the players are told, here
  /// and in [_pause]: the last tap decides, and nothing still under way can
  /// undo it.
  Future<void> _play() async {
    setState(() => _playing = true);
    _sync ??= Timer.periodic(_syncEvery, (_) => _compare());
    final media = _media;
    await Future.wait([_reaction.play(), if (media != null) media.play()]);
  }

  /// Pauses both halves.
  Future<void> _pause() async {
    setState(() => _playing = false);
    _sync?.cancel();
    _sync = null;
    final media = _media;
    await Future.wait([_reaction.pause(), if (media != null) media.pause()]);
  }

  /// A tap on the pair: pause, or carry on.
  void _onTapPair() {
    if (_timeline == null) return;
    unawaited(_playing ? _pause() : _play());
  }

  /// Pauses the pair and opens the share sheet, which makes the clip with
  /// the very layout and timing on screen. The pair carries on when the
  /// sheet closes, if it was playing.
  Future<void> _share() async {
    final timeline = _timeline;
    if (timeline == null) return;
    final wasPlaying = _playing;
    await _pause();
    if (!mounted) return;
    await ClipShareSheet.open(
      context,
      pair: widget.pair,
      recipe: ClipRecipe(
        mediaAspect: _mediaAspect,
        reactionAspect: _reaction.value.aspectRatio,
        reactionFraming: _framing,
        timeline: timeline,
      ),
    );
    if (mounted && wasPlaying) await _play();
  }

  /// A finger came down on the progress line at [fraction] of its width:
  /// holds the pair still and shows that moment.
  void _onScrubDown(double fraction) {
    if (_timeline == null || _scrubbing) return;
    _resumeAfterScrub = _playing;
    setState(() => _scrubbing = true);
    _moveTo(fraction);
    _scrubStart = _playing ? _pause() : null;
  }

  /// The finger lifted: the pair carries on from where it was left, if it
  /// was playing before.
  Future<void> _onScrubUp() async {
    if (!_scrubbing) return;
    await _scrubStart;
    await _move;
    if (!mounted) return;
    setState(() => _scrubbing = false);
    if (_resumeAfterScrub) await _play();
  }

  /// Shows moment [fraction] (0 to 1) of the pair in both halves.
  ///
  /// A finger asks for far more moves than a player can make. They are not
  /// queued: while one is under way only the newest is kept, so the picture
  /// stays with the finger instead of trailing behind it.
  void _moveTo(double fraction) {
    final timeline = _timeline;
    if (timeline == null) return;
    final to = fraction.clamp(0.0, 1.0);
    _progress.value = to;
    _wanted = to;
    _move ??= _makeMoves(timeline).whenComplete(() => _move = null);
  }

  /// Moves both players to [_wanted] until nothing newer was asked for.
  Future<void> _makeMoves(PairTimeline timeline) async {
    try {
      for (var to = _wanted; to != null; to = _wanted) {
        _wanted = null;
        final at = timeline.length * to;
        await _reaction.seekTo(timeline.reactionAt(at));
        await _media?.seekTo(timeline.mediaAt(at));
      }
    } catch (_) {
      // A player closed under us (the screen is going away): nothing to do.
    }
  }

  Future<void> _toggleMute() async {
    setState(() => _muted = !_muted);
    await _reaction.setVolume(_muted ? 0 : 1);
  }

  /// Keeps the media where [PairTimeline] says it should be for the
  /// reaction's real position, and starts the pair over when the reaction
  /// ends.
  ///
  /// The reaction leads: it carries the sound, so it is never moved.
  Future<void> _compare() async {
    final timeline = _timeline;
    if (timeline == null || _comparing || !_playing) return;
    _comparing = true;
    try {
      final at = (await _reaction.position ?? Duration.zero) - timeline.lead;
      if (!mounted || !_playing) return;
      final total = timeline.length.inMilliseconds;
      _progress.value =
          total <= 0 ? 1 : (at.inMilliseconds / total).clamp(0.0, 1.0);
      if (at >= timeline.length || _reaction.value.isCompleted) {
        await _restart();
        return;
      }
      await _alignMedia(timeline, at);
    } catch (_) {
      // A player closed under us (the screen is going away): nothing to do.
    } finally {
      _comparing = false;
    }
  }

  /// Moves the media video to its place at moment [at] of the pair if it has
  /// drifted, and stops it on its last picture once it has run out.
  Future<void> _alignMedia(PairTimeline timeline, Duration at) async {
    final media = _media;
    if (media == null) return;
    if (timeline.mediaEndedAt(at)) {
      if (media.value.isPlaying) await media.pause();
      return;
    }
    final should = timeline.mediaAt(at);
    final actual = await media.position ?? should;
    if ((actual - should).abs() > _driftAllowed) await media.seekTo(should);
    if (!media.value.isPlaying && _playing) await media.play();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            _buildProgress(),
            _buildTopBar(),
            Expanded(
              child: Padding(
                padding: EdgeInsets.fromLTRB(8.w, 4.h, 8.w, 16.h),
                child: _buildBody(),
              ),
            ),
            _buildShare(),
            SizedBox(height: 12.h),
          ],
        ),
      ),
    );
  }

  /// One thin line across the top for both halves, as on a story.
  ///
  /// The players are read a few times a second; the line glides between
  /// those readings instead of jumping. A finger on the line (or anywhere in
  /// the strip around it, which is easier to hit) moves the pair to that
  /// moment: a tap jumps there, a drag looks for it. The line grows a little
  /// while it is held.
  Widget _buildProgress() {
    final line = ValueListenableBuilder<double>(
      valueListenable: _progress,
      builder:
          (context, value, _) => TweenAnimationBuilder<double>(
            tween: Tween(end: value),
            // Starting over snaps back, and a finger is followed at once.
            duration: value == 0 || _scrubbing ? Duration.zero : _syncEvery,
            builder:
                (context, shown, _) => LinearProgressIndicator(
                  key: const Key('watch-together-progress'),
                  value: shown,
                  borderRadius: BorderRadius.circular(4),
                  backgroundColor: Colors.white24,
                  color: Colors.white,
                ),
          ),
    );
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 12.w),
      child: LayoutBuilder(
        builder: (context, room) {
          double fractionAt(Offset place) => place.dx / room.maxWidth;
          return GestureDetector(
            key: const Key('watch-together-scrub'),
            behavior: HitTestBehavior.opaque,
            onHorizontalDragDown:
                (details) => _onScrubDown(fractionAt(details.localPosition)),
            onHorizontalDragUpdate:
                (details) => _moveTo(fractionAt(details.localPosition)),
            onHorizontalDragEnd: (_) => _onScrubUp(),
            // A tap: the finger lifted without dragging.
            onHorizontalDragCancel: _onScrubUp,
            child: SizedBox(
              height: 24,
              child: Center(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  height: _scrubbing ? 7 : 3,
                  child: line,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Close on the left, sound on the right: plain white, on the black above
  /// the pair.
  Widget _buildTopBar() {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 4.w),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            key: const Key('watch-together-close'),
            tooltip: 'Close',
            color: Colors.white,
            iconSize: 28,
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.close_rounded),
          ),
          IconButton(
            key: const Key('watch-together-sound'),
            tooltip: _muted ? 'Sound on' : 'Sound off',
            color: Colors.white,
            disabledColor: Colors.white38,
            iconSize: 26,
            onPressed: _timeline == null ? null : _toggleMute,
            icon: Icon(
              _muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
            ),
          ),
        ],
      ),
    );
  }

  /// The pair, a spinner while it loads, or "try again" when it could not.
  Widget _buildBody() {
    if (_failed) return Center(child: _buildFailed());
    if (_timeline == null) {
      return const Center(
        child: SizedBox.square(
          dimension: 28,
          child: CircularProgressIndicator(
            color: Colors.white,
            strokeWidth: 2.5,
          ),
        ),
      );
    }
    return GestureDetector(
      key: const Key('watch-together-pair'),
      behavior: HitTestBehavior.opaque,
      onTap: _onTapPair,
      // A flick down closes, as on any full-screen viewer.
      onVerticalDragEnd: (details) {
        if ((details.primaryVelocity ?? 0) > 300) {
          Navigator.of(context).maybePop();
        }
      },
      child: LayoutBuilder(
        builder: (context, room) {
          final layout = PairLayout(
            box: room.biggest,
            mediaAspect: _mediaAspect,
            reactionAspect: _reaction.value.aspectRatio,
          );
          final box = Offset.zero & room.biggest;
          // The media is drawn after the face, so its window lies on top
          // when the face fills the screen; side by side they never overlap.
          return Stack(
            key: Key(
              layout.wide ? 'watch-together-wide' : 'watch-together-tall',
            ),
            children: [
              AnimatedPositioned.fromRect(
                duration: _focusMove,
                curve: Curves.easeOutCubic,
                rect: _alone ? box : layout.reaction,
                child: _buildReactionPane(),
              ),
              AnimatedPositioned.fromRect(
                duration: _focusMove,
                curve: Curves.easeOutCubic,
                rect: _alone ? _windowIn(box.size) : layout.media,
                child: _buildMediaPane(),
              ),
              if (!_playing && !_scrubbing)
                Center(
                  child: Icon(
                    Icons.play_arrow_rounded,
                    key: const Key('watch-together-paused'),
                    size: 72.sp,
                    color: Colors.white,
                    shadows: const [
                      Shadow(color: Colors.black54, blurRadius: 16),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildFailed() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 12.h,
      children: [
        Text(
          "Couldn't play this.",
          style: TextStyle(color: Colors.white, fontSize: 16.sp),
        ),
        TextButton(
          key: const Key('watch-together-retry'),
          onPressed: _retry,
          child: const Text('Try again'),
        ),
      ],
    );
  }

  /// Where the media's small window sits while the reaction fills [box]:
  /// the top right corner, a third of the width, in the media's own shape
  /// (held between a wide strip and a tall card).
  Rect _windowIn(Size box) {
    final inset = 12.w;
    final width = box.width / 3;
    final height = (width / _mediaAspect).clamp(width * 0.6, box.height * 0.4);
    return Rect.fromLTWH(box.width - width - inset, inset, width, height);
  }

  /// Turns watching the reaction alone on or off.
  void _toggleAlone() => setState(() => _alone = !_alone);

  /// The photo or video that was sent. While the reaction is alone it is
  /// the small window, and a tap on it brings the two back side by side.
  Widget _buildMediaPane() {
    final media = _media;
    return _Pane(
      key: const Key('watch-together-media'),
      dimmed: !_playing && !_scrubbing,
      onTap: _alone ? _toggleAlone : null,
      hint: _alone ? Icons.close_fullscreen_rounded : null,
      hintLabel: 'Back to side by side',
      child:
          media == null
              ? InboxCustomNetworkImage(
                urls: widget.pair.mediaUrl,
                fit: BoxFit.cover,
              )
              : FaceFramedVideo(controller: media),
    );
  }

  /// The face. It carries a name only where that tells something: someone
  /// else's face in a group. Side by side, a tap on it makes it fill the
  /// screen, to watch the reaction alone (its corner mark says so); once it
  /// fills the screen a tap pauses, as anywhere else.
  Widget _buildReactionPane() {
    final pair = widget.pair;
    return _Pane(
      key: const Key('watch-together-reaction'),
      dimmed: !_playing && !_scrubbing,
      onTap: _alone ? null : _toggleAlone,
      hint: _alone ? null : Icons.open_in_full_rounded,
      hintLabel: 'Watch the reaction alone',
      label: pair.isGroup && !pair.viewerIsReactor ? pair.reactionLabel : null,
      child: FaceFramedVideo(controller: _reaction, framing: _framing),
    );
  }

  /// The one thing to do here besides watching: share the pair as a clip.
  /// Nothing where this phone cannot make one.
  Widget _buildShare() {
    if (!clipMaker.available || widget.pair.reactionId == null) {
      return const SizedBox.shrink();
    }
    final colors = context.reacti;
    return FilledButton.icon(
      key: const Key('watch-together-share'),
      onPressed: _timeline == null ? null : _share,
      style: FilledButton.styleFrom(
        backgroundColor: colors.brandFill,
        foregroundColor: colors.onBrandFill,
        disabledBackgroundColor: Colors.white12,
        disabledForegroundColor: Colors.white38,
        minimumSize: Size(0, 48.h),
        padding: EdgeInsets.symmetric(horizontal: 28.w),
        shape: const StadiumBorder(),
        textStyle: TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w700),
      ),
      icon: const Icon(Icons.ios_share_rounded, size: 20),
      label: const Text('Share'),
    );
  }
}

/// One half of the pair: [child] with rounded corners, darkened a little
/// while the pair is paused ([dimmed]), with a small [label] in its bottom
/// corner when there is one.
class _Pane extends StatelessWidget {
  const _Pane({
    super.key,
    required this.child,
    required this.dimmed,
    this.label,
    this.onTap,
    this.hint,
    this.hintLabel,
  });

  /// What a tap on the pane does; null leaves the tap to the pair (pause).
  final VoidCallback? onTap;

  /// A small mark in the top right corner saying what a tap does; null
  /// shows none.
  final IconData? hint;

  /// What a screen reader says the tap does, when [onTap] is set.
  final String? hintLabel;

  /// What fills the pane.
  final Widget child;

  /// Whether the pane is darkened, so the play mark over it stands out.
  final bool dimmed;

  /// Short text over the bottom-left corner; null shows none.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final text = label;
    final mark = hint;
    final pane = ClipRRect(
      borderRadius: BorderRadius.circular(20.r),
      child: Stack(
        fit: StackFit.expand,
        children: [
          child,
          IgnorePointer(
            child: AnimatedOpacity(
              opacity: dimmed ? 1 : 0,
              duration: const Duration(milliseconds: 150),
              child: const ColoredBox(color: Colors.black38),
            ),
          ),
          if (text != null && text.isNotEmpty)
            Positioned(
              left: 12.w,
              bottom: 10.h,
              child: Text(
                text,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 13.sp,
                  fontWeight: FontWeight.w600,
                  shadows: const [Shadow(color: Colors.black87, blurRadius: 6)],
                ),
              ),
            ),
          if (mark != null)
            Positioned(
              top: 8.r,
              right: 8.r,
              child: IgnorePointer(
                child: Container(
                  key: const Key('watch-together-pane-hint'),
                  padding: EdgeInsets.all(5.r),
                  decoration: const BoxDecoration(
                    color: Colors.black45,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(mark, size: 16.r, color: Colors.white),
                ),
              ),
            ),
        ],
      ),
    );
    if (onTap == null) return pane;
    return Semantics(
      button: true,
      label: hintLabel,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: pane,
      ),
    );
  }
}

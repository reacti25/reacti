import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import '../../../analytics/analytics_locator.dart';
import '../../../analytics/events.dart';
import '../../../common_widget/inbox_custom_network_image.dart';
import '../../../constants/app_constants.dart';
import '../../../helpers/clip_maker.dart';
import '../../../helpers/di.dart';
import '../../../helpers/feature_flags.dart';
import '../../../helpers/video_controller_cache.dart';
import '../../../theme/app_theme.dart';
import '../logic/clip_recipe.dart';
import '../logic/pair_timeline.dart';
import 'clip_share_sheet.dart';
import 'media_seal.dart';

/// One media and the reaction to it, as "Watch together" needs them.
class WatchTogetherPair {
  /// Describes the pair to play.
  ///
  /// [mediaUrl] is the photo or video that was sent ([mediaIsVideo] says
  /// which) and [reactionUrl] the reaction clip. [offsetMs] is the reaction's
  /// measured `media_offset_ms`; null plays the two as "started together".
  /// [reactionLabel] names the face ("You", or the friend's first name) and
  /// [mediaLabel] the media, when there is something to say ("You sent").
  /// [isGroup] and [viewerIsReactor] only feed the usage count.
  const WatchTogetherPair({
    required this.mediaUrl,
    required this.mediaIsVideo,
    required this.reactionUrl,
    required this.reactionLabel,
    this.mediaLabel,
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

  /// Short name shown on the reaction half.
  final String reactionLabel;

  /// Short line shown on the media half, if any.
  final String? mediaLabel;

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
      mediaLabel:
          original.senderId == appData.read(kKeyUserId) ? 'You sent' : null,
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
/// Tall media sits beside the face; wide media sits above it. The pair plays
/// for as long as the reaction lasts ([PairTimeline]). The reaction's sound
/// plays; the media's own sound stays off, because the reaction's microphone
/// already recorded it.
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
  bool _failed = false;
  bool _playing = false;
  bool _ended = false;
  bool _muted = false;
  bool _comparing = false;

  /// How much of the pair has played, 0 to 1.
  final ValueNotifier<double> _progress = ValueNotifier(0);

  @override
  void initState() {
    super.initState();
    _trackOpened();
    _load();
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

  /// Plays the pair from its first moment.
  Future<void> _restart() async {
    final timeline = _timeline;
    if (timeline == null) return;
    await _reaction.seekTo(timeline.reactionAt(Duration.zero));
    await _media?.seekTo(timeline.mediaAt(Duration.zero));
    if (!mounted) return;
    _progress.value = 0;
    setState(() => _ended = false);
    await _play();
  }

  Future<void> _play() async {
    final media = _media;
    await Future.wait([_reaction.play(), if (media != null) media.play()]);
    if (!mounted) return;
    setState(() => _playing = true);
    _sync ??= Timer.periodic(_syncEvery, (_) => _compare());
  }

  Future<void> _pause() async {
    _sync?.cancel();
    _sync = null;
    final media = _media;
    await Future.wait([_reaction.pause(), if (media != null) media.pause()]);
    if (mounted) setState(() => _playing = false);
  }

  /// A tap on the pair: pause, carry on, or start over once it has ended.
  void _onTapPair() {
    if (_timeline == null) return;
    if (_ended) {
      unawaited(_restart());
    } else if (_playing) {
      unawaited(_pause());
    } else {
      unawaited(_play());
    }
  }

  /// Pauses the pair and opens the share sheet, which makes the clip with
  /// the very layout and timing on screen.
  Future<void> _share() async {
    final timeline = _timeline;
    if (timeline == null) return;
    await _pause();
    if (!mounted) return;
    await ClipShareSheet.open(
      context,
      pair: widget.pair,
      recipe: ClipRecipe(mediaAspect: _mediaAspect, timeline: timeline),
    );
  }

  Future<void> _toggleMute() async {
    setState(() => _muted = !_muted);
    await _reaction.setVolume(_muted ? 0 : 1);
  }

  /// Keeps the media where [PairTimeline] says it should be for the
  /// reaction's real position, and ends the pair when the reaction does.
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
        await _pause();
        if (mounted) setState(() => _ended = true);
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
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (_timeline != null && !_failed) _buildBackdrop(),
          SafeArea(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 10.w),
              child: Column(
                children: [
                  _buildTopBar(),
                  Expanded(child: Center(child: _buildBody())),
                  _buildControls(),
                  SizedBox(height: 12.h),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The media again, blurred and dimmed, behind everything: the room around
  /// the pair takes the media's colours instead of plain black.
  ///
  /// Drawn tiny and stretched, so the blur has little to work on while two
  /// videos play.
  Widget _buildBackdrop() {
    final media = _media;
    return ExcludeSemantics(
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: const BoxDecoration(color: Colors.black54),
        child: FittedBox(
          fit: BoxFit.cover,
          clipBehavior: Clip.hardEdge,
          child: SizedBox(
            width: 36,
            height: 64,
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
              child:
                  media == null
                      ? InboxCustomNetworkImage(
                        urls: widget.pair.mediaUrl,
                        fit: BoxFit.cover,
                      )
                      : _CoverVideo(controller: media),
            ),
          ),
        ),
      ),
    );
  }

  /// Close on the left, the screen's name, sound on the right.
  Widget _buildTopBar() {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 6.h),
      child: Row(
        children: [
          _roundButton(
            key: const Key('watch-together-close'),
            tooltip: 'Close',
            icon: Icons.close_rounded,
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: Text(
              'Watch together',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontSize: 16.sp,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          _roundButton(
            key: const Key('watch-together-sound'),
            tooltip: _muted ? 'Sound on' : 'Sound off',
            icon: _muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
            onPressed: _timeline == null ? null : _toggleMute,
          ),
        ],
      ),
    );
  }

  /// A round see-through button, readable over any picture.
  ///
  /// The circle is drawn here: this app's Material 2 theme ignores an
  /// IconButton's own style.
  Widget _roundButton({
    required Key key,
    required String tooltip,
    required IconData icon,
    required VoidCallback? onPressed,
  }) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Colors.white24,
        shape: BoxShape.circle,
      ),
      child: IconButton(
        key: key,
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(
          icon,
          color: onPressed == null ? Colors.white38 : Colors.white,
        ),
      ),
    );
  }

  /// The pair, a spinner while it loads, or "try again" when it could not.
  Widget _buildBody() {
    if (_failed) return _buildFailed();
    if (_timeline == null) {
      return CircularProgressIndicator(color: context.reacti.brandFill);
    }
    return GestureDetector(
      key: const Key('watch-together-pair'),
      behavior: HitTestBehavior.opaque,
      onTap: _onTapPair,
      child: Stack(
        alignment: Alignment.center,
        children: [
          _mediaAspect > 1 ? _buildWide() : _buildTall(),
          if (!_playing)
            DecoratedBox(
              decoration: const BoxDecoration(
                color: Colors.black45,
                shape: BoxShape.circle,
              ),
              child: Padding(
                padding: EdgeInsets.all(12.r),
                child: Icon(
                  _ended ? Icons.replay_rounded : Icons.play_arrow_rounded,
                  key: const Key('watch-together-paused'),
                  size: 40.sp,
                  color: Colors.white,
                ),
              ),
            ),
        ],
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

  /// Tall media: the two halves side by side, each a tall 9:16 pane.
  Widget _buildTall() {
    return AspectRatio(
      key: const Key('watch-together-tall'),
      aspectRatio: 9 / 8,
      child: Row(
        spacing: 6,
        children: [
          Expanded(child: _buildMediaPane()),
          Expanded(child: _buildReactionPane()),
        ],
      ),
    );
  }

  /// Wide media: the media in its own shape on top, the face below it.
  Widget _buildWide() {
    return Column(
      key: const Key('watch-together-wide'),
      mainAxisSize: MainAxisSize.min,
      spacing: 6,
      children: [
        Flexible(
          child: AspectRatio(
            aspectRatio: _mediaAspect.clamp(1.0, 16 / 9),
            child: _buildMediaPane(),
          ),
        ),
        Flexible(
          child: AspectRatio(aspectRatio: 4 / 3, child: _buildReactionPane()),
        ),
      ],
    );
  }

  Widget _buildMediaPane() {
    final media = _media;
    return _Pane(
      key: const Key('watch-together-media'),
      label: widget.pair.mediaLabel,
      child:
          media == null
              ? InboxCustomNetworkImage(
                urls: widget.pair.mediaUrl,
                fit: BoxFit.cover,
              )
              : _CoverVideo(controller: media),
    );
  }

  /// The face, ringed in the brand colour like a reaction in the chat.
  Widget _buildReactionPane() {
    return _Pane(
      key: const Key('watch-together-reaction'),
      label: widget.pair.reactionLabel,
      ring: context.reacti.brandFill,
      child: _CoverVideo(controller: _reaction),
    );
  }

  /// The time and one bar for both halves, then Replay and Share.
  Widget _buildControls() {
    final timeline = _timeline;
    final colors = context.reacti;
    final time = TextStyle(
      color: Colors.white70,
      fontSize: 12.sp,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 14.h,
      children: [
        ValueListenableBuilder<double>(
          valueListenable: _progress,
          builder:
              (context, value, _) => Row(
                spacing: 10.w,
                children: [
                  Text(_clock(value), style: time),
                  Expanded(
                    child: LinearProgressIndicator(
                      key: const Key('watch-together-progress'),
                      value: value,
                      minHeight: 4,
                      borderRadius: BorderRadius.circular(2),
                      backgroundColor: Colors.white24,
                      color: colors.brandFill,
                    ),
                  ),
                  Text(_clock(1), style: time),
                ],
              ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 12.w,
          children: [
            _roundButton(
              key: const Key('watch-together-replay'),
              tooltip: 'Replay',
              icon: Icons.replay_rounded,
              onPressed: timeline == null ? null : () => unawaited(_restart()),
            ),
            if (clipMaker.available && widget.pair.reactionId != null)
              Expanded(
                child: FilledButton.icon(
                  key: const Key('watch-together-share'),
                  onPressed: timeline == null ? null : _share,
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.brandFill,
                    foregroundColor: colors.onBrandFill,
                    minimumSize: Size.fromHeight(50.h),
                    shape: const StadiumBorder(),
                    textStyle: TextStyle(
                      fontSize: 16.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  icon: const Icon(Icons.ios_share_rounded),
                  label: const Text('Share this moment'),
                ),
              ),
          ],
        ),
      ],
    );
  }

  /// The time at [fraction] of the pair, as "0:05".
  String _clock(double fraction) {
    final total = _timeline?.length.inMilliseconds ?? 0;
    final seconds = (total * fraction / 1000).round();
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }
}

/// One half of the pair: [child] with rounded corners, a small [label] in
/// its bottom corner when there is one, and a thin [ring] around it when a
/// colour is given.
class _Pane extends StatelessWidget {
  const _Pane({super.key, required this.child, this.label, this.ring});

  /// What fills the pane.
  final Widget child;

  /// Short text over the bottom-left corner; null shows none.
  final String? label;

  /// The colour of a thin border around the pane; null draws none.
  final Color? ring;

  @override
  Widget build(BuildContext context) {
    final text = label;
    final ring = this.ring;
    final corners = BorderRadius.circular(18.r);
    return ClipRRect(
      borderRadius: corners,
      child: Stack(
        fit: StackFit.expand,
        children: [
          child,
          if (ring != null)
            DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: corners,
                border: Border.all(color: ring, width: 2),
              ),
            ),
          if (text != null && text.isNotEmpty)
            Positioned(
              left: 8.w,
              bottom: 8.h,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(12.r),
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: 10.w,
                    vertical: 4.h,
                  ),
                  child: Text(
                    text,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A video that fills its pane, cropped at the edges rather than squeezed.
class _CoverVideo extends StatelessWidget {
  const _CoverVideo({required this.controller});

  /// The player to draw; already initialized.
  final VideoPlayerController controller;

  @override
  Widget build(BuildContext context) {
    final size = controller.value.size;
    return FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(
        width: size.width,
        height: size.height,
        child: VideoPlayer(controller),
      ),
    );
  }
}

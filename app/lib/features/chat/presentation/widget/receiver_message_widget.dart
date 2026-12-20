// ignore_for_file: must_be_immutable

import 'dart:async';
import 'dart:developer';

import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/features/tour/first_run_tour.dart';
import 'package:reacti_app/helpers/call_status.dart';
import 'package:reacti_app/helpers/cam_mic_primer.dart';
import 'package:reacti_app/helpers/reduce_motion.dart';
import 'package:reacti_app/helpers/secure_screen.dart';
import 'package:reacti_app/helpers/toast.dart';
import 'package:reacti_app/theme/app_theme.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:camera/camera.dart';
import 'package:flick_video_player/flick_video_player.dart';
import 'package:video_player/video_player.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:swipe_to/swipe_to.dart';

import '../../../../analytics/analytics_locator.dart';
import '../../../../analytics/chat_send_analytics.dart';
import '../../../../analytics/events.dart';
import '../../../../analytics/media_authenticity.dart';
import '../../../../analytics/media_timeline.dart';
import '../../../../helpers/di.dart';
import '../../../../helpers/feature_flags.dart';
import '../../../../common_widget/avatar_circle.dart';
import '../../../../common_widget/inbox_custom_network_image.dart';
import '../../../../helpers/network_status.dart';
import '../../../../helpers/video_controller_cache.dart';
import '../../../../networks/api_access.dart';
import '../../data/one_time_finish_api.dart';
import '../../data/pending_reactions.dart';
import '../../data/reaction_recorder/recorder.dart';
import '../../data/reaction_watched_api.dart';
import '../../logic/playback_start_detector.dart';
import '../../logic/reaction_media_offset.dart';
import '../../logic/video_watch_window.dart';
import '../full_screen_image_viewer.dart';
import '../full_screen_video_viewer.dart';
import '../watch_together_screen.dart';
import 'chat_bubble_layout.dart';
import 'custom_video_controls.dart';
import 'face_framed_video.dart';
import 'forwarded_label.dart';
import 'media_meta_chip.dart';
import 'message_action_menu.dart';
import 'one_time_notice.dart';
import 'one_time_stage.dart';
import 'quoted_video_tile.dart';
import 'receiver_reply_quote.dart';
import 'receiver_text_bubble.dart';
import 'returned_reaction_bubble.dart';
import 'sealed_media_card.dart';

/// Chat bubble for an incoming (received) message in a one-to-one or group
/// conversation.
///
/// Renders the peer avatar, optional quoted reply, text and media. Media
/// (image/video/reaction) arrives blurred and is unblurred on tap.
///
/// This widget is the entry point for the patent-protected reaction flow:
/// when the recipient taps a blurred media placeholder, the `mark-viewed`
/// API is called, and on success the front camera is silently recorded and
/// the clip is uploaded back as a `type: "reaction"` message. See
/// [_buildBlurPlaceholder] and [recordVideoSilently].
///
/// Used by [InboxScreen] and [GroupInboxScreen] for messages whose sender is
/// not the current user.
class ReceiverMessageWidget extends StatefulWidget {
  /// Creates a received-message bubble.
  ///
  /// [message] is the text body and [avatar] the peer avatar URL. [file] and
  /// [fileType] describe an optional attachment, and [isBlurred] is the
  /// initial blur state of that media. [messageId] identifies the message
  /// for the `mark-viewed` call. [userId] (one-to-one) or [groupId] plus
  /// [isGroup] route the reaction upload. The `onReaction*` callbacks let the
  /// parent show an optimistic reaction message and track its upload, while
  /// [onUnblur] notifies the parent that the media is now revealed.
  /// [onReply] handles swipe-to-reply, [replyTo]/[onTapReply] drive the
  /// quoted-reply preview, and [isHighlighted] tints the bubble when it is
  /// the target of a reply jump.
  ReceiverMessageWidget({
    super.key,
    required this.message,
    required this.avatar,
    this.firstName,
    this.lastName,
    this.time,
    this.file,
    this.fileType,
    required this.isBlurred,
    required this.messageId,
    this.userId,
    this.isGroup = false,
    this.groupId,
    this.onReactionSend,
    this.onReactionProgress,
    this.onReactionSuccess,
    required this.onUnblur,
    required this.onReply,
    required this.onLongPress,
    this.replyTo,
    this.watchTogether,
    this.onTapReply,
    this.messageType,
    this.isHighlighted = false,
    this.isEdited = false,
    this.isForwarded = false,
    this.closeToNext = false,
    this.startsRun = true,
    this.inCluster = false,
    this.oneTime = false,
    this.oneTimeErased = false,
    this.oneTimeTrace,
    this.onOneTimeFinished,
    this.canOpenSealed = true,
  });

  /// Whether this is one-time media, or the one-time reaction to it. Media is
  /// shown only by the bubble that opened it. In 1:1 a reaction ends the
  /// whole exchange once it has been watched; in a group it is over for this
  /// member only, and the server erases the exchange once everyone is done.
  final bool oneTime;

  /// Whether this one-time media was erased: only its trace is left, shown as
  /// one quiet line ("One-time photo · reacted") whatever state it was in.
  final bool oneTimeErased;

  /// The trace line to show once erased, when the chat words it itself (a
  /// group: "One-time photo · 5 of 7 reacted"). Null uses the 1:1 line.
  final String? oneTimeTrace;

  /// Called when this one-time reaction has been watched to the end, so the
  /// chat can drop the exchange's bubbles at once.
  final VoidCallback? onOneTimeFinished;

  /// False when the sender is no longer a friend (or a block exists): the
  /// sealed media then stays sealed, because opening it would film the viewer
  /// for someone the server will no longer deliver to.
  final bool canOpenSealed;

  /// Whether the sender has edited this message (shows an "edited" label).
  final bool isEdited;

  /// Whether this message was forwarded (shows a "Forwarded" label above it).
  final bool isForwarded;

  /// Whether the next message in the thread is from the same person on the
  /// same day. The bubble then sits close to it and, in a group, leaves the
  /// avatar to the last bubble of the run, so a run of messages reads
  /// as one group.
  final bool closeToNext;

  /// How long media takes to grow into place when it is opened.
  static const Duration openingZoom = Duration(milliseconds: 250);

  /// Whether the message before this one is from someone else (or another
  /// day), so this bubble opens a run. In a group only the bubble that opens
  /// a run names its sender, as WhatsApp does.
  final bool startsRun;

  /// Whether this bubble is one cell of a group's reaction grid
  /// ([GroupReactionCluster]): no picture beside it and no room kept for
  /// one, since the reaction's corner names whose face it is.
  final bool inCluster;

  /// Whether the bubble is the current target of a reply jump (tinted).
  final bool isHighlighted;

  /// The quoted message this bubble replies to; loosely typed since it may be
  /// a one-to-one or group `ReplyTo` model.
  final dynamic replyTo;

  /// The pair "Watch together" plays for this reaction, built by the screen
  /// with [WatchTogetherPair.forReaction]; null hides the button.
  final WatchTogetherPair? watchTogether;

  /// Invoked with a message id when the quoted-reply preview is tapped.
  final Function(int)? onTapReply;

  /// Server-side message kind; `reaction` selects the reaction bubble layout.
  final String? messageType;

  /// Text body of the received message.
  final String message;

  /// Avatar image URL of the message's sender.
  final String avatar;

  /// Sender's first name, used for the initials fallback when [avatar] is empty.
  final String? firstName;

  /// Sender's last name, used for the initials fallback when [avatar] is empty.
  final String? lastName;

  /// Human-readable timestamp shown beneath the message.
  final String? time;

  /// URL of the attached media file, if any.
  final String? file;

  /// Media kind of [file] (`image`, `video`, `reaction`).
  final String? fileType;

  /// Initial blur state of the media; kept mutable so the parent can sync it.
  bool isBlurred;

  /// Identifier of this message, passed to the `mark-viewed` API.
  final int? messageId;

  /// Identifier of the peer user, used to route a one-to-one reaction upload.
  final int? userId;

  /// Whether this bubble belongs to a group conversation.
  final bool isGroup;

  /// Identifier of the group, used to route a group reaction upload.
  final int? groupId;

  /// Called when a reaction recording starts, so the parent can insert an
  /// optimistic local message keyed by `tempId`.
  final Function(int tempId, XFile file)? onReactionSend;

  /// Called repeatedly with the reaction upload progress (0.0–1.0).
  final Function(int tempId, double progress)? onReactionProgress;

  /// Called when the reaction upload finishes, reporting success or failure.
  final Function(int tempId, bool success, int? serverId)? onReactionSuccess;

  /// Notifies the parent that the media has been unblurred (revealed).
  final VoidCallback onUnblur; // ✅ Callback to parent

  /// Invoked on swipe-to-reply so the parent can stage a reply to this bubble.
  final VoidCallback onReply; // ✅ Callback to handle swipe-to-reply

  /// Invoked on long-press with the global press position, so the parent can
  /// open the message action menu anchored there. Coexists with the blur tap
  /// (a tap, not a long-press) so the patented reveal flow is untouched.
  final void Function(Offset globalPosition) onLongPress;

  /// Creates the mutable state that drives blur and video playback.
  @override
  State<ReceiverMessageWidget> createState() => _ReceiverMessageWidgetState();
}

/// State for [ReceiverMessageWidget].
///
/// Holds the local blur flag and the video controller. Kept alive
/// ([wantKeepAlive]) so scrolling away and back does not re-trigger blur or
/// rebuild the video controller.
class _ReceiverMessageWidgetState extends State<ReceiverMessageWidget>
    with AutomaticKeepAliveClientMixin
    implements MessageMenuExtras {
  /// Keeps this list item alive while off-screen to preserve playback/blur.
  @override
  bool get wantKeepAlive => true;

  /// Whether the message carries a non-empty text body.
  bool get hasMessage => widget.message.trim().isNotEmpty;

  /// Whether the message carries a non-empty media file.
  bool get hasFile => widget.file != null && widget.file!.isNotEmpty;

  /// Local blur state; starts blurred and is cleared once the media is viewed.
  bool _isBlurred = true;

  /// Controller for an attached video, sourced from [VideoControllerCache].
  FlickManager? _flickManager;

  // --- Patent authenticity / media-UX timing (fire-and-forget; never alters
  // the flow). All nullable until the corresponding moment occurs. ---

  /// When the blurred placeholder was tapped — the open-timeline origin (t=0).
  /// Null until the media is tapped.
  DateTime? _tapAt;

  /// When the media was unblurred (exposure window start). Null until viewed.
  DateTime? _unblurAt;

  /// When the media first decoded / showed its first frame. Null until visible.
  DateTime? _mediaVisibleAt;

  /// When the ready media first painted a frame (post-frame after visible) —
  /// the moment the Phase-1 trigger re-anchor will fire on. Null until painted.
  DateTime? _mediaPaintedAt;

  /// When the silent recording began, and how long it ran.
  DateTime? _recordStartAt;
  Duration? _recordingDuration;

  /// Pending image-decode probe (resolves the same cached image the visible
  /// widget uses, to time decode without touching the render widget); cleared
  /// once it fires or on dispose.
  ImageStream? _mediaImageStream;
  ImageStreamListener? _mediaImageListener;

  /// One-shot listener that detects the video's first initialized frame.
  VoidCallback? _mediaVideoListener;

  /// One-shot listener that starts playback once the just-unblurred video is
  /// initialized (see [_playVideoOnUnblur]). Cleared once it fires or on dispose.
  VoidCallback? _autoplayListener;

  /// Reads where the opened video is while its reaction records, for the
  /// reaction's `media_offset_ms` ([_measuredMediaOffsetMs]).
  VideoReadingProbe? _offsetProbe;

  // --- Phase-1 trigger re-anchor (flag `reaction_trigger_on_paint`). When the
  // flag is on, the silent recording starts on the first painted frame (or a
  // fallback timeout) instead of immediately after mark-viewed, so the captured
  // reaction overlaps the media actually being on screen. Off by default →
  // current behaviour (record immediately). ---

  /// Whether the paint-anchored trigger is active for this view (flag read once
  /// at unblur). False → record fires immediately as before.
  bool _triggerOnPaint = false;

  /// Guards [_fireReactionCapture] so the recording starts exactly once,
  /// whichever of painted / timeout / immediate wins.
  bool _recordingFired = false;

  /// Fallback so the trigger never hangs if the first frame never paints
  /// (documented iOS black/late-first-frame bugs). Cancelled once fired.
  Timer? _triggerTimeout;

  /// Max wait from unblur to forced capture when painted never arrives.
  static const Duration _paintTriggerTimeout = Duration(milliseconds: 2500);

  /// mark-viewed id + instant, stashed at unblur so the deferred paint/timeout
  /// trigger can run the capture/upload with the right routing.
  int? _pendingMessageId;
  DateTime? _pendingMarkViewedAt;

  /// Completes when the viewer stops watching the just-opened video — it ends,
  /// is paused, or they leave the screen — so the reaction recording stops at
  /// the actual watch length (clamped to the 5–20s window). Video reactions
  /// only; images use a fixed clip.
  ///
  /// Owns the watch-window listener on the shared video controller and
  /// guarantees detachment on [dispose]; see [VideoWatchWindow].
  VideoWatchWindow? _watchWindow;

  /// Fires [_onPlaybackStarted] once each time this video starts playing, and
  /// detaches on [dispose]. Replaces a per-frame listener; see
  /// [PlaybackStartDetector].
  PlaybackStartDetector? _playbackDetector;

  /// Guards the reaction "watched" signal so it fires at most once — the first
  /// time this reaction video actually plays.
  bool _reactionWatchedSent = false;

  /// Whether this reaction circle is playing by itself, muted and looping,
  /// as WhatsApp's round videos do. That is not watching: only a tap, which
  /// plays it from the start with sound, tells the friend.
  bool _autoplaying = false;

  /// Whether this bubble is showing media its own tap opened. One-time media
  /// is shown only by the bubble that opened it, and only until its reaction
  /// is recorded ([_closeOneTime]); after that, or built again later (the chat
  /// was left and re-entered), it shows "Opened".
  bool _openedHere = false;

  /// The full-screen view of this bubble's media while it is open, so closing
  /// one-time media can close it too.
  Route<void>? _fullScreen;

  /// Whether a tap is being answered: the server is being asked to record
  /// the view. Drops further taps until it answers, and dims the sealed card
  /// so the tap is seen to have landed.
  bool _opening = false;

  /// Whether the one-time stage may show the media: true once the view is
  /// recorded. See [oneTimeStageRoute].
  final ValueNotifier<bool> _revealed = ValueNotifier(false);

  /// This bubble's photo as the screen draws it, once [_prepareOpen] has
  /// asked for it: the entry to listen to for "ready", and to drop when a
  /// one-time photo is over.
  ImageProvider? _photo;

  /// Guards [_finishOneTime] so the exchange is ended at most once.
  bool _oneTimeFinished = false;

  /// Whether this bubble holds [secureScreen] (one-time content on screen).
  bool _guarding = false;

  /// Screenshots taken while [_guarding] (iPhone; Android blocks them).
  StreamSubscription<void>? _screenshotWatch;

  /// Whether this is one-time media the viewer has used up: opened on an
  /// earlier visit, opened here and closed once its reaction was recorded, or
  /// withdrawn by the server. It then shows the "Opened" tile and never loads
  /// the file again.
  bool get _isSpent =>
      widget.oneTime &&
      widget.messageType != 'reaction' &&
      (widget.oneTimeErased || (!_isBlurred && (!_openedHere || !hasFile)));

  /// Initializes local blur state and, for video attachments, acquires a
  /// cached [FlickManager] and attaches the playback listener.
  @override
  void initState() {
    super.initState();
    // Initialize local blur state from widget
    _isBlurred = widget.isBlurred;

    // Spent one-time media gets no player: its file may not be loaded again.
    if (widget.fileType == "video" && widget.file != null && !_isSpent) {
      if (widget.fileType == 'video' && hasFile) {
        _flickManager = VideoControllerCache.getFlickManager(widget.file!);
      }

      _playbackDetector = PlaybackStartDetector(
        _flickManager?.flickVideoManager?.videoPlayerController,
        _onPlaybackStarted,
        onEnd: () => _finishOneTime(tellParent: true),
      );
      _startAutoplay();
    }
  }

  /// The shared cached controller of this bubble's video, if any.
  VideoPlayerController? get _controller =>
      _flickManager?.flickVideoManager?.videoPlayerController;

  /// Starts the muted loop once the video is ready, if [shouldAutoplayReaction]
  /// says so. ponytail: starts when the list builds the bubble (lists build
  /// only what is near the screen); a visibility check is the upgrade if
  /// off-screen loops ever cost battery.
  void _startAutoplay() {
    final c = _controller;
    if (c == null) return;
    if (!c.value.isInitialized) {
      c.addListener(_autoplayWhenReady);
      return;
    }
    if (!mounted ||
        !shouldAutoplayReaction(
          messageType: widget.messageType,
          oneTime: widget.oneTime,
          sealed: _isBlurred,
          somethingPlaying: VideoControllerCache.anyPlaying(),
        )) {
      return;
    }
    _autoplaying = true;
    c.setVolume(0);
    c.setLooping(true);
    c.play();
  }

  /// Waits for the shared controller to load, then tries the autoplay once.
  void _autoplayWhenReady() {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    c.removeListener(_autoplayWhenReady);
    _startAutoplay();
  }

  /// A tap on the muted loop (or Replay, or full screen): from the start,
  /// with sound, once. This is watching, so the friend is told.
  void _playWithSound() {
    final c = _controller;
    if (c == null) return;
    if (mounted) setState(() => _autoplaying = false);
    c.setLooping(false);
    c.setVolume(1);
    c.seekTo(Duration.zero);
    _onPlaybackStarted();
    c.play();
  }

  /// Re-syncs [_isBlurred] from the widget when the parent rebuilds this
  /// bubble with a changed [ReceiverMessageWidget.isBlurred].
  @override
  void didUpdateWidget(covariant ReceiverMessageWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Sync local blur state when the parent rebuilds with updated isBlurred
    if (oldWidget.isBlurred != widget.isBlurred) {
      _isBlurred = widget.isBlurred;
    }
  }

  /// Runs when this video starts playing (the false→true edge, via
  /// [PlaybackStartDetector] — not every position tick): pauses every other
  /// cached video so only one plays at a time, and marks the reaction watched.
  /// Swallows "used after disposed" errors from controller races.
  void _onPlaybackStarted() {
    // The muted loop is not watching: no "watched", and it pauses no one.
    if (_autoplaying) return;
    // The peer's one-time reaction plays here, once: from its first play
    // until it leaves the screen it is kept out of screenshots. Before that a
    // cover hides it (see [_buildVideoMedia]), so the rest of the chat can be
    // captured as usual.
    if (_isOneTimeReaction) _guardOneTime();
    try {
      VideoControllerCache.pauseAllOtherVideos(widget.file!);

      // A reaction is "watched" only once its viewer actually plays it — this
      // is what greens the author's grey→green dot, and (for the original
      // media sender) the moment they press play. Fired once; guarded to
      // reactions, so it never touches the blurred-media patent path.
      _markReactionWatched();
    } catch (_) {
      // Catch "used after disposed" errors in case of race conditions
    }
  }

  /// Tells the server this reaction was watched, once per bubble. A no-op
  /// for anything that is not a reaction.
  void _markReactionWatched() {
    final id = widget.messageId;
    if (_reactionWatchedSent ||
        widget.messageType != 'reaction' ||
        id == null) {
      return;
    }
    _reactionWatchedSent = true;
    ReactionWatchedApi.instance.markWatched(
      messageId: id,
      isGroup: widget.isGroup,
    );
  }

  /// Ends the one-time exchange this reaction belongs to: the original sender
  /// has watched it, so the server erases the media and the reaction. With
  /// [tellParent] the chat also drops both bubbles now instead of waiting for
  /// the server's signal.
  ///
  /// No-op unless this bubble is a one-time reaction that has started
  /// playing, and it only ever runs once. Called when the video reaches its
  /// end, and from [dispose] (leaving mid-watch still counts as watched),
  /// where [tellParent] is false because the parent may be going away too.
  void _finishOneTime({required bool tellParent}) {
    final id = widget.messageId;
    if (!widget.oneTime ||
        widget.messageType != 'reaction' ||
        !_reactionWatchedSent ||
        _oneTimeFinished ||
        id == null) {
      return;
    }
    _oneTimeFinished = true;
    trackOneTimeStep(Events.oneTimeReactionWatched, scope: _scope);
    unawaited(
      widget.isGroup ? finishGroupOneTime(id) : finishOneTimeExchange(id),
    );
    if (tellParent) widget.onOneTimeFinished?.call();
  }

  /// Keeps this bubble's one-time content out of screenshots while it is on
  /// screen: Android blocks them; an iPhone reports each one, and the sender
  /// is told. No-op for ordinary media and when already guarding.
  void _guardOneTime() {
    if (!widget.oneTime || _guarding) return;
    _guarding = true;
    secureScreen.hold();
    _screenshotWatch = secureScreen.screenshots.listen((_) {
      final id = widget.messageId;
      if (id == null) return;
      trackOneTimeStep(Events.oneTimeScreenshot, scope: _scope);
      unawaited(
        widget.isGroup
            ? reportGroupOneTimeScreenshot(id)
            : reportOneTimeScreenshot(id),
      );
    });
  }

  /// Whether this bubble is the peer's one-time reaction.
  bool get _isOneTimeReaction =>
      widget.oneTime && widget.messageType == 'reaction';

  /// Ends [_guardOneTime]: the content is gone from the screen.
  void _unguardOneTime() {
    if (!_guarding) return;
    _guarding = false;
    secureScreen.release();
    unawaited(_screenshotWatch?.cancel());
    _screenshotWatch = null;
  }

  /// Puts the "Opened" tile in place of one-time media this bubble opened: the
  /// reaction is recorded, so the one viewing is over. A video longer than its
  /// reaction stays open until it ends; a pause keeps it. No-op for ordinary
  /// media, and once the viewer has left the chat ([dispose] cleans up there).
  Future<void> _closeOneTime() async {
    if (!widget.oneTime) return;
    await _watchWindow?.ended;
    if (!mounted) return;
    _forgetOneTimeImage();
    _closeFullScreen();
    setState(() => _openedHere = false);
    _unguardOneTime();
  }

  /// Takes this bubble's full-screen view down, if it is up: with its short
  /// fade when it is the page on top, at once when something covers it.
  void _closeFullScreen() {
    final fullScreen = _fullScreen;
    _fullScreen = null;
    if (fullScreen == null || !fullScreen.isActive) return;
    final navigator = fullScreen.navigator;
    fullScreen.isCurrent
        ? navigator?.pop()
        : navigator?.removeRoute(fullScreen);
  }

  /// Drops a one-time photo this bubble opened from the image cache on disk,
  /// so it does not outlive the one viewing.
  void _forgetOneTimeImage() {
    if (!_openedHere ||
        !widget.oneTime ||
        widget.fileType != 'image' ||
        !hasFile) {
      return;
    }
    _dropPhoto();
  }

  /// Drops this bubble's photo from the image cache, on disk and in memory
  /// (both the full-size entry and the one the screen drew, [_photo]).
  void _dropPhoto() {
    unawaited(_photo?.evict().then<void>((_) {}, onError: (_) {}));
    unawaited(
      CachedNetworkImage.evictFromCache(
        widget.file!,
      ).then<void>((_) {}, onError: (_) {}),
    );
  }

  /// Detaches the playback listener. The [FlickManager] itself is owned by
  /// [VideoControllerCache] and is intentionally not disposed here.
  @override
  void dispose() {
    _finishOneTime(tellParent: false);
    _unguardOneTime();
    _forgetOneTimeImage();
    // One-time media goes with its bubble: nothing of it stays on screen.
    if (widget.oneTime) _closeFullScreen();
    // A camera switched on for an open that never came to record.
    if (_opening || (_unblurAt != null && !_recordingFired)) {
      unawaited(reactionRecorder.coolDown());
    }
    // Stops listening; a reading already taken is still used by the upload.
    _offsetProbe?.dispose();
    _revealed.dispose();
    // Close the exposure window and emit authenticity metrics before tearing
    // down (fire-and-forget; never throws into dispose).
    _emitExposureMetrics();
    _stopMediaVisibilityWatch();
    _triggerTimeout?.cancel();
    // Detach both listeners from the SHARED cached controller so neither can
    // leak (the freeze regression — see [VideoWatchWindow]). The watch window
    // also lets an in-flight reaction stop when the viewer leaves.
    _watchWindow?.dispose();
    _playbackDetector?.dispose();
    // The controller is shared: leave it quiet and as others expect it.
    _controller?.removeListener(_autoplayWhenReady);
    if (_autoplaying) {
      _controller
        ?..pause()
        ..setLooping(false)
        ..setVolume(1);
    }
    super.dispose();
  }

  /// How long the reaction to a photo is recorded, which is also how long a
  /// one-time photo stays open ([_closeOneTime]).
  static const Duration _photoReactionLength = ReactionRecorder.photoLength;

  /// Records the silent front-camera reaction (5 seconds for a photo).
  /// Delegates to
  /// the global [reactionRecorder] so the camera dependency can be
  /// swapped out in tests (see
  /// `app/test/features/chat/widget/patent_flow_interactive_test.dart`).
  /// Behaviour is identical to the previous inline implementation.
  Future<XFile?> recordVideoSilently({
    Duration minDuration = _photoReactionLength,
    Duration maxDuration = _photoReactionLength,
    Future<void>? stopEarly,
  }) => reactionRecorder.record(
    minDuration: minDuration,
    maxDuration: maxDuration,
    stopEarly: stopEarly,
  );

  /// Future that completes when the viewer stops watching the just-opened
  /// video: it ends, is paused, or they leave the screen ([dispose]). Lets the
  /// reaction stop at the real watch length. Null controller → never completes,
  /// so the recorder falls back to the 20s cap.
  ///
  /// One-time video ignores pauses: it closes for good when the watch ends
  /// ([_closeOneTime]), so only its end or leaving counts.
  Future<void> _watchEndedFuture() {
    final c = _flickManager?.flickVideoManager?.videoPlayerController;
    final window = VideoWatchWindow(c, endsOnPause: !widget.oneTime);
    _watchWindow = window;
    return window.ended;
  }

  /// Runs the silent reaction capture and upload **exactly once** (guarded by
  /// [_recordingFired]), whichever trigger fires first: the first painted frame,
  /// the [_paintTriggerTimeout] fallback, or — when the flag is off — the
  /// immediate post-unblur call. [reason] (`painted` / `timeout` / `immediate`)
  /// is recorded for the overlap dashboard.
  ///
  /// Routing (message id, conversation kind) comes from the values stashed at
  /// unblur ([_pendingMessageId] / [_pendingMarkViewedAt]); a missing id is a
  /// no-op. The behaviour below the capture is identical to the previous inline
  /// implementation — only *when* it starts changed.
  Future<void> _fireReactionCapture({required String reason}) async {
    if (_recordingFired) return; // exactly once
    _recordingFired = true;
    _triggerTimeout?.cancel();

    final messageId = _pendingMessageId;
    final markViewedAt = _pendingMarkViewedAt;
    if (messageId == null || markViewedAt == null) return;

    // Patent flow: silently capture the viewer's reaction. For a video, record
    // the actual watch — at least 5s, at most 20s, stopping when the video
    // ends / is paused / they leave. Images keep the fixed default clip.
    final isVideo = widget.fileType == 'video';
    final recordStopwatch = Stopwatch()..start();
    _recordStartAt = DateTime.now();
    final videoController =
        _flickManager?.flickVideoManager?.videoPlayerController;
    if (isVideo && videoController != null) {
      _offsetProbe = VideoReadingProbe(videoController);
    }
    final videoFile =
        isVideo
            ? await recordVideoSilently(
              minDuration: const Duration(seconds: 5),
              maxDuration: const Duration(seconds: 20),
              stopEarly: _watchEndedFuture(),
            )
            : await recordVideoSilently();
    recordStopwatch.stop();
    _recordingDuration = recordStopwatch.elapsed;
    _trackReactionRecorded(
      captured: videoFile != null,
      recordMs: recordStopwatch.elapsedMilliseconds,
      triggerReason: reason,
    );
    if (videoFile == null) {
      // Capture failed (no camera, permission denied, or the plugin returned
      // null). The media is shown but no reaction is sent — log it so the
      // capture-failure rate is observable.
      log("Reaction flow: recordVideoSilently returned null; no reaction sent");
      return;
    }

    // One-time media is seen once: its reaction is recorded, so close it now
    // instead of leaving it on screen until the viewer leaves the chat. (With
    // no reaction, above, it stays as it was: closing would hide media the
    // viewer had no time to see.)
    final closed = _closeOneTime();
    unawaited(closed);

    final mediaOffsetMs = _measuredMediaOffsetMs(isVideo: isVideo);

    // Temporary id for the optimistic local reaction entry.
    final tempId = DateTime.now().millisecondsSinceEpoch;

    if (widget.isGroup) {
      final groupId = widget.groupId;
      if (groupId == null) {
        _safeTrack(Events.reactionSendSkipped, {
          Props.scope: _scope,
          Props.reason: 'missing_group_id',
        });
        return;
      }
      widget.onReactionSend?.call(tempId, videoFile);
      // Kept until the server has it, so a cut-off upload is sent again.
      pendingReactions.begin(
        path: videoFile.path,
        to: groupId,
        group: true,
        replyTo: messageId,
        mediaOffsetMs: mediaOffsetMs,
      );
      sendGroupMessageRx
          .sendMessage(
            id: groupId,
            file: videoFile,
            type: "reaction",
            replyToId: messageId,
            mediaOffsetMs: mediaOffsetMs,
            onSendProgress: (sent, total) {
              if (total != -1) {
                widget.onReactionProgress?.call(tempId, sent / total);
              }
            },
          )
          .then((success) {
            pendingReactions.end(videoFile.path, sent: success);
            // This member is done with a group one-timer once their reaction
            // is on the server AND it has closed: told sooner, the server
            // could erase the exchange before the reaction arrived (found by
            // the testing lab). A failed upload says nothing: the open window
            // ends it on the server instead.
            if (success && widget.oneTime) {
              unawaited(closed.then((_) => finishGroupOneTime(messageId)));
            }
            // The group send is also echoed back to us, but the screen adopts
            // the real id now so its post-reaction re-sync can dedupe by id.
            widget.onReactionSuccess?.call(
              tempId,
              success,
              sendGroupMessageRx.lastCreatedId,
            );
            if (success) {
              log("Group reaction video sent successfully");
            }
            _trackMarkViewedToReaction(markViewedAt);
          });
    } else {
      final userId = widget.userId;
      if (userId == null) {
        _safeTrack(Events.reactionSendSkipped, {
          Props.scope: _scope,
          Props.reason: 'missing_user_id',
        });
        return;
      }
      // Optimistically show our own reaction (with its dot) immediately —
      // Pusher doesn't echo our own message back. Mirrors the group branch.
      widget.onReactionSend?.call(tempId, videoFile);
      // Kept until the server has it, so a cut-off upload is sent again.
      pendingReactions.begin(
        path: videoFile.path,
        to: userId,
        group: false,
        replyTo: messageId,
        mediaOffsetMs: mediaOffsetMs,
      );
      sendMessageRx
          .sendMessage(
            id: userId,
            file: videoFile,
            type: "reaction",
            replyToId: messageId,
            mediaOffsetMs: mediaOffsetMs,
            onSendProgress: (sent, total) {
              if (total != -1) {
                widget.onReactionProgress?.call(tempId, sent / total);
              }
            },
          )
          .then((success) {
            pendingReactions.end(videoFile.path, sent: success);
            // 1:1 is NOT echoed back to the sender, so pass the real server id
            // from the send response so our optimistic reaction can adopt it
            // and the live "watched" event can match it (no re-fetch race).
            widget.onReactionSuccess?.call(
              tempId,
              success,
              sendMessageRx.lastCreatedId,
            );
            if (success) {
              log("Reaction video sent successfully");
            }
            _trackMarkViewedToReaction(markViewedAt);
          });
    }
  }

  /// Where the media was when the reaction's recording really began, for
  /// "watch together" ([reactionMediaOffsetMs]). Null when the camera's start
  /// or the media's moment is unknown; the reaction is then sent without it.
  int? _measuredMediaOffsetMs({required bool isVideo}) {
    final asked = _recordStartAt;
    final startDelay = reactionRecorder.lastStartDelay;
    final seenAt = _mediaPaintedAt ?? _mediaVisibleAt;
    final reading =
        isVideo
            ? _offsetProbe?.reading
            : (seenAt == null ? null : MediaReading(at: seenAt));
    _offsetProbe?.dispose();
    _offsetProbe = null;
    return reactionMediaOffsetMs(
      recordingStarted:
          asked == null || startDelay == null ? null : asked.add(startDelay),
      reading: reading,
      still: !isVideo,
    );
  }

  /// Analytics scope for this bubble's conversation kind.
  String get _scope => widget.isGroup ? 'group' : 'private';

  /// Records the silent-capture outcome (metadata only — never the clip).
  /// Fire-and-forget; never affects the patent flow.
  void _trackReactionRecorded({
    required bool captured,
    required int recordMs,
    required String triggerReason,
  }) {
    try {
      analytics.track(Events.reactionRecorded, {
        Props.scope: _scope,
        Props.recordMs: recordMs,
        // What started the recording: `painted` / `timeout` (paint-anchored
        // trigger) or `immediate` (flag off). Lets the dashboard split overlap
        // by trigger and watch the timeout share.
        Props.recordTriggerReason: triggerReason,
        // How long the camera took to actually record once asked: the part
        // of the open the viewer spends unfilmed.
        if (reactionRecorder.lastStartDelay case final delay?)
          Props.recordStartDelayMs: delay.inMilliseconds,
        Props.result: captured ? 'success' : 'failure',
        // Granular reason from the recorder; falls back to null_clip when the
        // recorder returned null without classifying (e.g. a test fake).
        if (!captured)
          Props.failureReason:
              reactionRecorder.lastFailureReason ?? 'null_clip',
      });
    } catch (_) {
      // Analytics must never disrupt the reaction flow.
    }
  }

  /// Records the mark-viewed -> reaction-uploaded latency. Fire-and-forget.
  void _trackMarkViewedToReaction(DateTime markViewedAt) {
    try {
      analytics.track(Events.markViewedToReaction, {
        Props.scope: _scope,
        Props.elapsedMs: DateTime.now().difference(markViewedAt).inMilliseconds,
      });
    } catch (_) {
      // Analytics must never disrupt the reaction flow.
    }
  }

  /// Coarse media kind for analytics: `image` for images, otherwise `video`
  /// (videos and reaction clips are both video).
  String get _mediaKind => widget.fileType == 'image' ? 'image' : 'video';

  /// Network class for analytics segmentation (`wifi`/`cellular`/`none`/
  /// `unknown`), read synchronously from the cached [NetworkStatus].
  String get _networkType => NetworkStatus.instance.current;

  /// Fire-and-forget analytics emit that can never disrupt the patent flow.
  void _safeTrack(String event, Map<String, Object?> props) {
    try {
      analytics.track(event, props);
    } catch (_) {
      // Analytics must never disrupt the reaction flow.
    }
  }

  /// Starts watching for the moment the unblurred media becomes visible
  /// (image decoded / video first frame) so [media_load_ms] and the exposure
  /// window can be measured. Best-effort and purely observational.
  void _beginMediaVisibilityWatch() {
    try {
      if (widget.fileType == 'image') {
        _watchImageDecode();
      } else {
        _watchVideoFirstFrame();
      }
    } catch (_) {
      // Never let instrumentation touch the flow.
    }
  }

  /// Listens to the very image-cache entry the visible widget draws from
  /// ([_photo]) and records when it is decoded — without modifying the render
  /// widget. Already decoded by [_prepareOpen] in the usual case, so this
  /// fires at once and the photo is drawn in the same frame.
  void _watchImageDecode() {
    final url = widget.file;
    if (url == null || url.isEmpty) return;
    final photo = _photo ??= InboxCustomNetworkImage.providerOf(context, url);
    final stream = photo.resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener(
      (image, _) => _onMediaVisible(success: true),
      onError: (_, _) => _onMediaVisible(success: false),
    );
    _mediaImageStream = stream;
    _mediaImageListener = listener;
    stream.addListener(listener);
  }

  /// Records when the cached video controller reports its first initialized
  /// frame (or immediately if it is already initialized).
  void _watchVideoFirstFrame() {
    final controller = _flickManager?.flickVideoManager?.videoPlayerController;
    if (controller == null) return;
    if (controller.value.isInitialized) {
      _onMediaVisible(success: true);
      return;
    }
    void listener() {
      final c = _flickManager?.flickVideoManager?.videoPlayerController;
      if (c != null && c.value.isInitialized) {
        c.removeListener(_mediaVideoListener!);
        _mediaVideoListener = null;
        _onMediaVisible(success: true);
      }
    }

    _mediaVideoListener = listener;
    controller.addListener(listener);
  }

  /// Starts playback of the just-unblurred video once its controller is
  /// initialized — so opening it is a single tap and the video is actually
  /// playing while the silent reaction records.
  ///
  /// Invoked only from the unblur path, so it never auto-plays videos while the
  /// thread is merely scrolled. One-shot and self-cleaning; the
  /// [PlaybackStartDetector] still pauses any other playing video.
  void _playVideoOnUnblur() {
    final controller = _flickManager?.flickVideoManager?.videoPlayerController;
    if (controller == null) return;
    if (controller.value.isInitialized) {
      controller.play();
      return;
    }
    void listener() {
      final c = _flickManager?.flickVideoManager?.videoPlayerController;
      if (c != null && c.value.isInitialized) {
        c.removeListener(_autoplayListener!);
        _autoplayListener = null;
        c.play();
      }
    }

    _autoplayListener = listener;
    controller.addListener(listener);
  }

  /// Marks the media as visible (once) and emits `media_loaded`.
  void _onMediaVisible({required bool success}) {
    if (_mediaVisibleAt != null) return; // first transition only
    final unblurAt = _unblurAt;
    if (unblurAt == null) return;
    _mediaVisibleAt = DateTime.now();
    _safeTrack(Events.mediaLoaded, {
      Props.scope: _scope,
      Props.mediaKind: _mediaKind,
      Props.network: _networkType,
      Props.mediaLoadMs: _mediaVisibleAt!.difference(unblurAt).inMilliseconds,
      Props.result: success ? 'success' : 'failure',
    });

    // The first painted frame after the media is ready: record the instant for
    // the timeline/overlap window, and — when the paint-anchored trigger is on
    // — start the silent recording here so it overlaps the visible media.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _mediaPaintedAt ??= DateTime.now();
      if (_triggerOnPaint && !_recordingFired) {
        _fireReactionCapture(reason: 'painted');
      }
    });
  }

  /// Detaches any pending media-visibility probes (image stream / video
  /// listener). Safe to call when none are active.
  void _stopMediaVisibilityWatch() {
    final stream = _mediaImageStream;
    final imageListener = _mediaImageListener;
    if (stream != null && imageListener != null) {
      stream.removeListener(imageListener);
    }
    _mediaImageStream = null;
    _mediaImageListener = null;

    final videoListener = _mediaVideoListener;
    if (videoListener != null) {
      _flickManager?.flickVideoManager?.videoPlayerController?.removeListener(
        videoListener,
      );
      _mediaVideoListener = null;
    }

    final autoplayListener = _autoplayListener;
    if (autoplayListener != null) {
      _flickManager?.flickVideoManager?.videoPlayerController?.removeListener(
        autoplayListener,
      );
      _autoplayListener = null;
    }
  }

  /// On dispose, closes the exposure window and emits `media_exposure` plus —
  /// when a recording happened — the `recording_media_overlap` authenticity
  /// metric. No-op if the media was never viewed.
  void _emitExposureMetrics() {
    final unblurAt = _unblurAt;
    if (unblurAt == null) return; // never viewed — nothing to report

    // Exposure window starts at the first painted frame — what authenticity
    // actually cares about — falling back to media-visible, then to the unblur
    // instant when neither was observed.
    final exposureStart = _mediaPaintedAt ?? _mediaVisibleAt ?? unblurAt;
    final exposureMs = DateTime.now().difference(exposureStart).inMilliseconds;

    _safeTrack(Events.mediaExposure, {
      Props.scope: _scope,
      Props.mediaKind: _mediaKind,
      Props.mediaExposureMs: exposureMs,
    });

    // Tap-anchored open-timeline baseline (analytics only); emitted once per
    // viewed media, with segments that never happened omitted.
    final tapAt = _tapAt;
    if (tapAt != null) {
      final timeline = MediaTimeline.fromTimestamps(
        tapAt: tapAt,
        markViewedAt: _unblurAt,
        mediaReadyAt: _mediaVisibleAt,
        paintedAt: _mediaPaintedAt,
        recordStartAt: _recordStartAt,
      );
      _safeTrack(Events.mediaTimeline, {
        Props.scope: _scope,
        Props.mediaKind: _mediaKind,
        Props.network: _networkType,
        if (timeline.markViewedMs != null)
          Props.markViewedMs: timeline.markViewedMs,
        if (timeline.mediaReadyMs != null)
          Props.mediaReadyMs: timeline.mediaReadyMs,
        if (timeline.paintedMs != null) Props.paintedMs: timeline.paintedMs,
        if (timeline.recordStartMs != null)
          Props.recordStartMs: timeline.recordStartMs,
      });
    }

    final recordStartAt = _recordStartAt;
    final recordingDuration = _recordingDuration;
    if (recordStartAt == null || recordingDuration == null) return;

    final overlap = MediaAuthenticity.compute(
      recordingStartOffsetMs:
          recordStartAt.difference(exposureStart).inMilliseconds,
      recordingDurationMs: recordingDuration.inMilliseconds,
      mediaExposureMs: exposureMs,
    );
    _safeTrack(Events.recordingMediaOverlap, {
      Props.scope: _scope,
      Props.mediaKind: _mediaKind,
      Props.network: _networkType,
      Props.overlapMs: overlap.overlapMs,
      Props.overlapPct: overlap.overlapPct,
      Props.recordingStartOffsetMs: overlap.recordingStartOffsetMs,
      Props.recordingDurationMs: overlap.recordingDurationMs,
      Props.mediaExposureMs: overlap.mediaExposureMs,
    });
  }

  /// Builds the received-message bubble: an animated highlight container
  /// wrapping a swipe-to-reply gesture, the quoted reply (if any), the text
  /// bubble, the media preview and the overlaid sender avatar.
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 500),
      decoration: BoxDecoration(
        color:
            widget.isHighlighted
                ? context.reacti.brandFill.withValues(alpha: 0.15)
                : Colors.transparent,
      ),
      child: SwipeTo(
        onRightSwipe: (details) {
          widget.onReply();
        },
        child: Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.75,
            ),
            child: Padding(
              padding: EdgeInsets.only(
                bottom: widget.closeToNext || widget.inCluster ? 2.h : 12.h,
              ),
              child: GestureDetector(
                onLongPressStart:
                    (details) => widget.onLongPress(details.globalPosition),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    /// 🟢 Message + File bubble
                    Padding(
                      // Room for the sender's picture, in a group only.
                      padding: EdgeInsets.only(
                        left: widget.isGroup && !widget.inCluster ? 38.w : 0,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (widget.isForwarded)
                            ForwardedLabel(
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurface.withValues(alpha: 0.5),
                            ),
                          // A reaction that already shows the photo it
                          // answers as its own thumbnail needs no quote tile
                          // above it: that drew the same photo twice.
                          if (widget.replyTo != null && !_reactionShowsOriginal)
                            ReceiverReplyQuote(
                              replyTo: widget.replyTo,
                              onTapReply: widget.onTapReply,
                            ),
                          // Media first, caption under it — WhatsApp order, and
                          // the same order the sender side already uses. The
                          // blur placeholder is a sibling here, not a wrapper,
                          // so this ordering does not touch the tap target that
                          // drives mark-viewed / silent recording.
                          if (hasFile || _isSpent)
                            _buildFilePreview(context, widget.file ?? ""),
                          if (hasMessage)
                            ReceiverTextBubble(
                              message: widget.message,
                              time: widget.time,
                              hasFile: hasFile,
                              isEdited: widget.isEdited,
                              // A text that opens a run in a group names
                              // its sender (a caption under media does not).
                              senderName:
                                  widget.isGroup && widget.startsRun && !hasFile
                                      ? widget.firstName
                                      : null,
                            ),
                        ],
                      ),
                    ),

                    // As in WhatsApp: no picture beside a message in a
                    // one-to-one chat (the top bar says who it is), and in a
                    // group one picture per run of messages, beside its last
                    // bubble; the others keep the indent so they line up.
                    if (widget.isGroup &&
                        !widget.closeToNext &&
                        !widget.inCluster)
                      Positioned(
                        bottom: 0,
                        left: 0,
                        child: AvatarCircle(
                          url: widget.avatar,
                          firstName: widget.firstName,
                          lastName: widget.lastName,
                          size: 24.w,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Chooses the media widget for the bubble.
  ///
  /// Reaction messages always use the reaction bubble. Otherwise, blurred
  /// image/video/reaction media shows the tappable blur placeholder, and
  /// unblurred media shows the image or video player. [file] is the media
  /// URL; returns an empty box when nothing matches.
  /// [media] growing into place when this bubble has just opened it, the way
  /// a photo zooms out of its bubble in WhatsApp. Media that was already open
  /// (the chat was scrolled, or reopened) is returned as it is.
  ///
  /// Scale only, never opacity: the media is fully visible from its first
  /// frame, so what the viewer sees and when the silent recording starts
  /// (the first painted frame, [_onMediaVisible]) are exactly as before. The
  /// animation wraps the drawing and takes no part in the flow.
  ///
  /// With Reduce Motion on there is no zoom: the media is simply there.
  Widget _withOpeningZoom(Widget media) {
    if (_unblurAt == null || reduceMotionOf(context)) return media;
    return TweenAnimationBuilder<double>(
      key: const Key('opening-zoom'),
      tween: Tween(begin: 0.9, end: 1),
      duration: ReceiverMessageWidget.openingZoom,
      curve: Curves.easeOutCubic,
      builder:
          (context, scale, child) =>
              Transform.scale(scale: scale, child: child),
      child: media,
    );
  }

  Widget _buildFilePreview(BuildContext context, String file) {
    if (_isSpent) {
      return OneTimeNotice(
        key: const Key('one-time-opened'),
        // A caption bubble under it shows the time instead.
        time: hasMessage ? null : widget.time,
        label:
            widget.oneTimeErased
                ? widget.oneTimeTrace ??
                    oneTimeTrace(widget.fileType, opened: !_isBlurred)
                : 'Opened',
      );
    }

    if (widget.messageType == 'reaction') {
      return _buildReactionBubble();
    }

    if (_isBlurred &&
        (widget.fileType == 'image' ||
            widget.fileType == 'video' ||
            widget.fileType == 'reaction' ||
            widget.messageType == 'reaction')) {
      return _withSealedTourMark(_buildBlurPlaceholder());
    }

    if (widget.fileType == 'image') {
      return _withOpeningZoom(_buildImageMedia());
    } else if (widget.fileType == 'video' ||
        widget.fileType == 'reaction' ||
        widget.messageType == 'reaction') {
      return _withOpeningZoom(_buildVideoMedia());
    }
    return const SizedBox.shrink();
  }

  /// Puts the one-time "what is this?" coach mark on [placeholder], the first
  /// sealed media this install ever shows.
  ///
  /// A new user's very first sealed tile is the one moment where the whole
  /// product has to be explained, and there is nowhere earlier to explain it:
  /// a fresh account has no messages to point at.
  ///
  /// **The mark is decoration.** It wraps the placeholder and never intercepts,
  /// replaces or synthesises the tap that drives `mark-viewed` →
  /// [recordVideoSilently] → reaction upload. [TourMark] disables the target's
  /// default showcase gestures, so the tip's own tap dismisses the tip and the
  /// user's next tap reaches the untouched [InkWell] below. Covered by
  /// `receiver_message_widget_tour_test.dart`.
  Widget _withSealedTourMark(Widget placeholder) {
    final id = widget.messageId;
    // A one-timer gets its own tip instead: it opens differently (once, full
    // screen, then gone), and that is the part to explain.
    if (widget.oneTime) {
      if (id == null ||
          !FirstRunTour.claimMark(kKeyTourOneTimeReceivedSeen, id)) {
        return placeholder;
      }
      return TourMark(
        markKey: FirstRunTour.oneTimeReceivedKey,
        showOnceKey: kKeyTourOneTimeReceivedSeen,
        title: "One-time",
        description:
            "It opens once. Your reaction is captured as you watch, then the "
            "photo is gone.",
        child: placeholder,
      );
    }
    if (id == null || !FirstRunTour.claimMark(kKeyTourSealedSeen, id)) {
      return placeholder;
    }

    return TourMark(
      markKey: FirstRunTour.sealedKey,
      showOnceKey: kKeyTourSealedSeen,
      title: "Sealed",
      description:
          "Tap to open. Your camera captures your reaction and sends it "
          "straight back.",
      child: placeholder,
    );
  }

  /// Builds a reaction as one media message ([ReturnedReactionBubble]):
  /// the face fills a photo-shaped bubble, with the photo it answers pinned
  /// in its corner when that is ours. A reaction that arrives sealed shows
  /// the sealed card instead, exactly as before.
  ///
  /// The clip is the same cached player as before. A tap opens it big
  /// ([_openReaction]); Replay and Full screen are in the press-and-hold
  /// menu ([menuExtras]). Watching it still sends "watched".
  Widget _buildReactionBubble() {
    if (_isBlurred) return _buildBlurPlaceholder();
    return ReturnedReactionBubble(
      name: widget.firstName,
      // In a group the corner says whose face it is; in a one-to-one chat
      // the top bar already does.
      nameInCorner: widget.isGroup,
      meta: widget.oneTime ? 'Plays once' : widget.time ?? '',
      original: _buildOriginalThumbnail(),
      // The thumbnail stands in for the quote tile, so it jumps to the
      // original message the way a tap on the tile did.
      onOriginalTap: () {
        final id = widget.replyTo?.id;
        if (id is int) widget.onTapReply?.call(id);
      },
      video: _buildReactionVideo(),
      onTap: _openReaction,
    );
  }

  /// What a tap on an opened reaction does: "Watch together" (the reaction
  /// beside what it answers) where it is offered, else the reaction alone
  /// full screen. Null for a one-time reaction, whose single play is the
  /// player's own tap.
  VoidCallback? get _openReaction {
    if (widget.oneTime) return null;
    if (widget.watchTogether != null) return _openWatchTogether;
    if (_flickManager != null) return _openFullScreenVideo;
    return null;
  }

  /// The reaction's own rows in the press-and-hold menu: "Watch together",
  /// "Full screen" and "Replay", where each applies. A one-time reaction
  /// plays once, so it keeps only "Full screen". Nothing for a sealed or
  /// spent reaction, or for any other message.
  @override
  List<MessageAction> get menuExtras {
    if (widget.messageType != 'reaction' ||
        _isBlurred ||
        _isSpent ||
        _flickManager == null) {
      return const [];
    }
    final oneTime = widget.oneTime;
    return [
      if (!oneTime && widget.watchTogether != null)
        MessageAction(
          icon: Icons.splitscreen_rounded,
          label: 'Watch together',
          onTap: _openWatchTogether,
        ),
      MessageAction(
        icon: Icons.open_in_full_rounded,
        label: 'Full screen',
        onTap: _openFullScreenVideo,
      ),
      if (!oneTime)
        MessageAction(
          icon: Icons.replay_rounded,
          label: 'Replay',
          onTap: _playWithSound,
        ),
    ];
  }

  /// Opens this reaction beside the media it answers. Watching it there is
  /// watching it: the reactor's "watched" mark fills as it does on a tap.
  void _openWatchTogether() {
    final pair = widget.watchTogether;
    if (pair == null) return;
    _markReactionWatched();
    WatchTogetherScreen.open(context, pair);
  }

  /// Whether this is an opened reaction whose bubble already carries a
  /// thumbnail of the photo it answers (see [_buildOriginalThumbnail]).
  bool get _reactionShowsOriginal =>
      widget.messageType == 'reaction' &&
      !_isBlurred &&
      _buildOriginalThumbnail() != null;

  /// A tiny thumbnail of the media this reaction answers, or null: the
  /// photo itself, or a dark tile with a play mark for a video (no still of
  /// a video is stored).
  ///
  /// Shown only for our own, already-delivered media: the reaction exists
  /// because it was opened, and it is ours, so showing it reveals nothing
  /// sealed. Never for one-time media (its file may not be loaded again), or
  /// for someone else's media in a group (which may still be sealed for us).
  Widget? _buildOriginalThumbnail() {
    final original = widget.replyTo;
    if (original == null || widget.oneTime) return null;
    final String? file = original.file is String ? original.file : null;
    if (file == null ||
        !file.startsWith('http') ||
        original.senderId != appData.read(kKeyUserId)) {
      return null;
    }
    return switch (original.mediaType) {
      'image' => InboxCustomNetworkImage(urls: file, fit: BoxFit.cover),
      'video' => const QuotedVideoTile(),
      _ => null,
    };
  }

  /// The reaction clip filling its bubble: the same cached player as
  /// [_buildVideoMedia]. The player's own full-screen toggle is dropped;
  /// full screen is a tap away (or in the press-and-hold menu).
  Widget _buildReactionVideo() {
    final manager = _flickManager;
    if (manager == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return ValueListenableBuilder(
      valueListenable: manager.flickVideoManager!.videoPlayerController!,
      builder:
          // No tap of its own: the bubble's tap opens the reaction big, and
          // a one-time reaction (which never loops muted) keeps the
          // player's own play tap.
          (context, value, child) => RepaintBoundary(
            child: _buildPlayerStack(
              fit: StackFit.expand,
              showFullscreenToggle: false,
              // Reading a one-time file ahead of its one play is not ours to
              // do, so a one-time reaction keeps its middle.
              faceFramed:
                  !widget.oneTime &&
                  FeatureFlags.instance.isEnabled(Flags.faceFraming),
            ),
          ),
    );
  }

  /// Builds the unblurred image preview, constrained to a maximum height.
  /// Tapping opens the full-screen pinch-to-zoom viewer.
  Widget _buildImageMedia() {
    // Labelled for screen readers; the photo itself carries no words.
    return Semantics(
      button: true,
      label: 'Photo. Opens full screen.',
      child: GestureDetector(
        onTap: _openFullScreenImage,
        // Frameless, with the same corners as a text bubble, so a photo reads
        // as a message rather than a boxed attachment.
        child: ClipRRect(
          borderRadius: chatBubbleRadius(outgoing: false),
          child: Stack(
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: 200.h),
                child: InboxCustomNetworkImage(
                  urls: widget.file ?? "",
                  width: double.infinity,
                  fit: BoxFit.cover,
                ),
              ),
              ..._mediaTime(isVideo: false),
            ],
          ),
        ),
      ),
    );
  }

  /// The time in the corner of an opened photo or video, as WhatsApp prints
  /// it on the picture; none when a caption bubble under it shows the time.
  /// For the media's [Stack]; [isVideo] picks the corner.
  List<Widget> _mediaTime({required bool isVideo}) {
    final time = widget.time ?? '';
    if (hasMessage || time.isEmpty) return const [];
    return [mediaCorner(isVideo: isVideo, child: MediaMetaChip(text: time))];
  }

  /// Opens the image full-screen on a tap. No-op when there is no file. This
  /// is the already-revealed image, so it never touches the blur/record flow.
  void _openFullScreenImage() {
    final url = widget.file;
    if (url == null || url.isEmpty) return;
    final route = MaterialPageRoute<void>(
      builder: (_) => FullScreenImageViewer(url: url),
    );
    _fullScreen = route;
    Navigator.of(context).push(route);
  }

  /// Starts, at the tap, everything opening will need, beside the server
  /// call instead of after it (docs/PLAN-instant-open-2026-12-09.md):
  ///
  /// * the camera is switched on, so the reaction starts recording with the
  ///   first look instead of half a second into it;
  /// * a photo is fetched and decoded as the screen will draw it, so it is
  ///   there in the first frame;
  /// * one-time media gets its full-screen stage now, dark until the view is
  ///   recorded.
  ///
  /// Nothing is shown and nothing is recorded here: both still wait for
  /// `mark-viewed` to succeed. [_abandonOpen] undoes it when that fails.
  void _prepareOpen() {
    setState(() => _opening = true);
    reactionRecorder.warmUp();
    final url = widget.file;
    if (widget.fileType == 'image' && url != null && url.isNotEmpty) {
      final photo = _photo = InboxCustomNetworkImage.providerOf(context, url);
      unawaited(precacheImage(photo, context, onError: (_, _) {}));
    }
    if (widget.oneTime) _openOneTimeStage();
  }

  /// Undoes [_prepareOpen] after a failed `mark-viewed`: the camera is
  /// switched off, the stage closes, and a one-time photo fetched for the
  /// open is dropped. The media stays sealed and can be tapped again.
  void _abandonOpen() {
    unawaited(reactionRecorder.coolDown());
    if (!mounted) return;
    _closeFullScreen();
    if (widget.oneTime && _photo != null) _dropPhoto();
    setState(() => _opening = false);
  }

  /// Pushes the full-screen stage of one-time media: seen once, large, and
  /// only while its reaction records. The photo, or this bubble's own video
  /// player, appears on it when [_revealed] turns true; [_closeOneTime]
  /// closes it.
  void _openOneTimeStage() {
    final url = widget.file ?? '';
    final manager = _flickManager;
    final route = oneTimeStageRoute(
      revealed: _revealed,
      media:
          (_) =>
              widget.fileType == 'video' && manager != null
                  ? FullScreenVideoViewer(flickManager: manager)
                  : FullScreenImageViewer(url: url),
    );
    _fullScreen = route;
    Navigator.of(context).push(route);
  }

  /// Opens this bubble's video full-screen, from the reaction bubble's
  /// button. It shows this bubble's own player, so playback carries on.
  /// No-op when there is no player.
  void _openFullScreenVideo() {
    final manager = _flickManager;
    if (manager == null) return;
    if (_autoplaying) _playWithSound();
    final route = MaterialPageRoute<void>(
      builder: (_) => FullScreenVideoViewer(flickManager: manager),
    );
    _fullScreen = route;
    Navigator.of(context).push(route);
  }

  /// Builds the unblurred video player using the cached [_flickManager];
  /// shows a spinner until the controller is ready.
  Widget _buildVideoMedia() {
    // Frameless like a photo: no outline, the corners of a text bubble.
    return ClipRRect(
      borderRadius: chatBubbleRadius(outgoing: false),
      child:
          _flickManager != null
              ? ValueListenableBuilder(
                valueListenable:
                    _flickManager!.flickVideoManager!.videoPlayerController!,
                builder: (context, value, child) {
                  return RepaintBoundary(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: 200.h),
                      child: Stack(
                        children: [
                          _buildPlayerStack(),
                          ..._mediaTime(isVideo: true),
                        ],
                      ),
                    ),
                  );
                },
              )
              : const CircularProgressIndicator(),
    );
  }

  /// The cached [FlickVideoPlayer] and, for a one-time reaction that has not
  /// played yet, the black cover over it. [fit] sizes the player to its box
  /// ([StackFit.expand] fills the reaction circle); [showFullscreenToggle]
  /// keeps or drops the controls' full-screen icon. [faceFramed] shows the
  /// picture around the face ([FaceFramedFlick]) rather than its middle: for
  /// the reaction circle, with the face framing switch on. Only called with
  /// a non-null [_flickManager].
  Widget _buildPlayerStack({
    StackFit fit = StackFit.loose,
    bool showFullscreenToggle = true,
    bool faceFramed = false,
  }) {
    final controls = CustomFlickPortraitControls(
      showFullscreenToggle: showFullscreenToggle,
    );
    return Stack(
      fit: fit,
      children: [
        FlickVideoPlayer(
          key: ValueKey(_flickManager),
          flickManager: _flickManager!,
          flickVideoWithControls:
              faceFramed
                  ? FaceFramedFlick(
                    controller:
                        _flickManager!
                            .flickVideoManager!
                            .videoPlayerController!,
                    controls: controls,
                  )
                  : FlickVideoWithControls(
                    videoFit: BoxFit.cover,
                    controls: controls,
                  ),
        ),
        // A one-time reaction shows nothing of itself until it plays
        // (screenshots are blocked only from then on); taps still reach the
        // player.
        if (_isOneTimeReaction && !_guarding)
          const Positioned.fill(
            child: IgnorePointer(
              child: ColoredBox(
                key: Key('one-time-reaction-cover'),
                color: Colors.black,
                child: Icon(
                  Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: 48,
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// Builds the tappable sealed card ([SealedMediaCard], "Tap to open") shown
  /// in place of sealed media, and the heart of the patent-protected reaction
  /// flow.
  ///
  /// On tap (only while [_isBlurred], and one tap at a time):
  /// 0. Starts what the open will need ([_prepareOpen]); shows and records
  ///    nothing yet.
  /// 1. Calls the `mark-viewed` API — `viewInboxImage` for one-to-one chats
  ///    or `viewGroupFile` for groups — keyed by [ReceiverMessageWidget.messageId].
  /// 2. On success, clears [_isBlurred] (blur → unblur transition) and calls
  ///    [ReceiverMessageWidget.onUnblur] so the parent updates its state.
  /// 3. Silently records the front camera via [recordVideoSilently].
  /// 4. If a clip was captured, uploads it as a `type: "reaction"` message
  ///    that replies to the viewed message: `sendGroupMessageRx` for groups
  ///    (with progress and lifecycle callbacks) or `sendMessageRx` for
  ///    one-to-one chats.
  ///
  /// Note: the inner `if (widget.isGroup)` branches are reached only when the
  /// outer condition selected the matching `mark-viewed` endpoint, so the
  /// recording and upload always target the correct conversation.
  Widget _buildBlurPlaceholder() {
    return InkWell(
      onTap: () async {
        if (!_isBlurred || _opening) {
          return;
        }

        // Friends only: from an ex-friend (or across a block) the media stays
        // sealed and nothing is recorded. Like the call check below, this
        // gate sits around the capture, never inside it.
        if (!widget.canOpenSealed) {
          ToastUtil.showErrorMessage(kNotFriendsOpenMessage);
          _safeTrack(Events.reactionSendSkipped, {
            Props.scope: _scope,
            Props.reason: 'not_friends',
          });
          return;
        }

        // A call (phone, WhatsApp, FaceTime...) holds the mic, so the silent
        // reaction would come out empty. Keep the media sealed and say why;
        // nothing is marked viewed, so it opens normally after the call.
        if (await callStatus.isInCall()) {
          ToastUtil.showErrorMessage(kInCallOpenMessage);
          _safeTrack(Events.reactionSendSkipped, {
            Props.scope: _scope,
            Props.reason: 'in_call',
          });
          return;
        }
        if (!mounted || !_isBlurred) return;

        // No reaction, no viewing: sealed media opens only when the camera
        // and microphone are allowed, because the reaction is what opening
        // costs. The first time this explains and asks (the Feature 8c
        // primer, so the OS prompt never appears cold); a refusal keeps the
        // media sealed and points to Settings. Nothing is marked viewed, so
        // it opens normally once access is given. With access already given
        // this is two status reads, and the mark-viewed → record path below
        // is unchanged: the gate is *around* the capture, never inside it.
        if (!await CamMicPrimer.allowsOpening(context)) {
          _safeTrack(Events.reactionSendSkipped, {
            Props.scope: _scope,
            Props.reason: 'no_camera_access',
          });
          return;
        }
        if (!mounted || !_isBlurred || _opening) return;

        // Open-timeline origin (analytics only): the tap is t=0 for the
        // tap → mark-viewed → painted → record sequence.
        _tapAt = DateTime.now();

        // Guard the ids the flow used to force-unwrap (messageId! / userId! /
        // groupId!): an optimistic or malformed realtime message can carry a
        // null id, which previously threw an uncaught TypeError inside the
        // async chain. Without a message id there is nothing to mark viewed,
        // so the tap is a no-op.
        final messageId = widget.messageId;
        if (messageId == null) {
          _safeTrack(Events.reactionSendSkipped, {
            Props.scope: _scope,
            Props.reason: 'null_message_id',
          });
          return;
        }

        // Single path for both conversation kinds — pick the mark-viewed
        // endpoint from isGroup once (previously this was two ~70-line copies,
        // each with a dead inner isGroup branch).
        final markViewed =
            widget.isGroup
                ? viewGroupFileRx.viewGroupFile(id: messageId)
                : viewInboxImageRx.viewInboxImage(id: messageId);

        // The camera, the photo and (one-time) the full-screen stage get
        // ready while the server answers. There is no loading box over the
        // chat any more: it cost two animations around every open.
        _prepareOpen();

        markViewed.then((value) async {
          if (!value) {
            // mark-viewed failed: the media stays blurred and the placeholder
            // is still tappable, so the user can retry. Log it so the failure
            // is observable instead of a silent no-op.
            log("Reaction flow: mark-viewed failed; media stays blurred");
            _abandonOpen();
            return;
          }
          // The chat was left while the server answered: nothing to show and
          // nobody to film ([dispose] switched the camera off).
          if (!mounted) return;

          // One-time media: block screenshots before it is drawn.
          if (widget.oneTime) _guardOneTime();

          // Drop the blur overlay as soon as the view is recorded, and notify
          // the parent to update its state.
          setState(() {
            _opening = false;
            _isBlurred = false;
            _openedHere = true;
          });
          _revealed.value = true;
          widget.onUnblur();
          if (widget.oneTime) {
            trackOneTimeStep(Events.oneTimeOpened, scope: _scope);
          }

          // Start of the mark-viewed -> reaction-uploaded latency window
          // (analytics only — does not affect the flow).
          final markViewedAt = DateTime.now();

          // Authenticity instrumentation (analytics only): the unblur is the
          // exposure-window start; begin watching for the media becoming
          // visible. Both are observational and never alter the flow below.
          _unblurAt = markViewedAt;
          _beginMediaVisibilityWatch();

          // Auto-play the just-unblurred video so the single open tap also
          // starts playback (no second tap). It matters for authenticity too:
          // the silent reaction records from this same tap, so the video must
          // be playing — otherwise the reaction captures a frozen first frame.
          if (widget.fileType == 'video') {
            _playVideoOnUnblur();
          }

          // Stash the routing so the (possibly deferred) capture can run the
          // upload against the right conversation.
          _pendingMessageId = messageId;
          _pendingMarkViewedAt = markViewedAt;

          // Phase-1 trigger re-anchor (flag read once, here): when on, defer
          // the recording to the first painted frame (fired from
          // _onMediaVisible's post-frame) with a fallback timeout so it never
          // hangs; when off, keep the original immediate capture. Either way
          // _fireReactionCapture runs exactly once.
          _triggerOnPaint = FeatureFlags.instance.isEnabled(
            Flags.reactionTriggerOnPaint,
          );
          if (_triggerOnPaint) {
            _triggerTimeout = Timer(
              _paintTriggerTimeout,
              () => _fireReactionCapture(reason: 'timeout'),
            );
          } else {
            _fireReactionCapture(reason: 'immediate');
          }
        });
      },
      // Only the drawing lives in SealedMediaCard: an opaque card that never
      // shows any of the media. The tap above is untouched by it.
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Dimmed at once, so the tap is seen to have landed.
          AnimatedOpacity(
            opacity: _opening ? 0.6 : 1,
            duration: const Duration(milliseconds: 80),
            child: SealedMediaCard(
              mediaKind: widget.fileType ?? widget.messageType,
              oneTime: widget.oneTime,
              firstName: widget.firstName,
              showName: widget.isGroup && widget.startsRun,
              time: widget.time,
            ),
          ),
          if (_opening) const LateSpinner(key: Key('sealed-opening')),
        ],
      ),
    );
  }
}

/// Whether a reaction circle plays by itself, muted, in a loop (WhatsApp's
/// round videos): an ordinary reaction, already open, while nothing else
/// plays (one at a time). Never a one-time reaction: it plays once, by the
/// viewer's own tap.
bool shouldAutoplayReaction({
  required String? messageType,
  required bool oneTime,
  required bool sealed,
  required bool somethingPlaying,
}) => messageType == 'reaction' && !oneTime && !sealed && !somethingPlaying;

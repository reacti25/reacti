import 'dart:io';

import 'package:reacti_app/gen/colors.gen.dart';
import 'package:flick_video_player/flick_video_player.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:swipe_to/swipe_to.dart';
import 'package:video_player/video_player.dart';

import '../../../../common_widget/inbox_custom_network_image.dart';
import '../../../../constants/app_constants.dart';
import '../../../../constants/text_font_style.dart';
import 'package:showcaseview/showcaseview.dart' show TooltipPosition;

import '../../../tour/first_run_tour.dart';
import '../../../../helpers/feature_flags.dart';
import '../../../../helpers/video_controller_cache.dart';
import 'chat_bubble_layout.dart';
import 'custom_video_controls.dart';
import 'face_framed_video.dart';
import '../full_screen_image_viewer.dart';
import '../full_screen_video_viewer.dart';
import '../watch_together_screen.dart';
import 'forwarded_label.dart';
import 'media_meta_chip.dart';
import 'message_action_menu.dart';
import 'message_status_ticks.dart';
import 'one_time_notice.dart';
import 'quoted_video_tile.dart';
import 'returned_reaction_bubble.dart';
import 'sealed_status_tracker.dart';
import 'sender_reply_quote.dart';
import 'sender_text_bubble.dart';

/// Chat bubble for an outgoing (sent) message in a one-to-one or group
/// conversation.
///
/// Renders the optional quoted reply, the message media or reaction video,
/// and the text bubble with timestamp. For locally-pending messages it also
/// overlays an upload-progress indicator. Used by [InboxScreen] and
/// [GroupInboxScreen] for messages whose sender is the current user.
class SenderMessageWidget extends StatefulWidget {
  /// Creates a sent-message bubble.
  ///
  /// [message] is the text body and [time] its timestamp. [file] and
  /// [mediaType] describe an optional attachment, while [messageType] selects
  /// the reaction layout when it equals `reaction`. [messageId] identifies
  /// the message and [receiverId] the peer. [isLocal], [localPath] and
  /// [uploadProgress] drive optimistic rendering of an in-flight upload.
  /// [onLongPress] opens the message action menu at the press position,
  /// [onReply] handles swipe-to-reply, and [replyTo]/[onTapReply] drive the
  /// quoted preview.
  /// [isBlocked]/[isBlur] carry block and blur state, and [isHighlighted]
  /// tints the bubble when it is the target of a reply jump.
  const SenderMessageWidget({
    super.key,
    required this.message,
    this.time,
    this.file,
    this.mediaType,
    this.isBlocked,
    required this.messageId,
    this.receiverId,
    required this.onLongPress,
    required this.onReply,
    this.isLocal = false,
    this.sendFailed = false,
    this.localPath,
    this.uploadProgress,
    this.replyTo,
    this.watchTogether,
    this.onTapReply,
    this.messageType,
    this.isBlur,
    this.isHighlighted = false,
    this.isSeen = false,
    this.isDelivered = false,
    this.readReceiptsEnabled = true,
    this.isEdited = false,
    this.isForwarded = false,
    this.closeToNext = false,
    this.oneTimeLabel,
    this.sealStep,
    this.sealLabel,
  });

  /// Where this sealed photo or video stands for its recipient, shown as a
  /// small tracker under the media. Null shows no tracker (text, reactions,
  /// one-time tiles, and media still uploading).
  final SealStep? sealStep;

  /// The tracker's word when the step's own does not fit, e.g. a group's
  /// "1 of 2 reactions back".
  final String? sealLabel;

  /// Whether the sender has edited this message (shows an "edited" label).
  final bool isEdited;

  /// Set when this is the user's own one-time media or one-time reaction: the
  /// tile text shown instead of the media (e.g. "One-time photo", "Opened").
  /// The sender never sees a one-timer again after sending it, so nothing is
  /// loaded. Null for every ordinary message.
  final String? oneTimeLabel;

  /// Whether this message was forwarded (shows a "Forwarded" label above it).
  final bool isForwarded;

  /// Whether the next message in the thread is from the same person on the
  /// same day. The bubble then sits close to it, so a run of messages reads
  /// as one group.
  final bool closeToNext;

  /// Whether the recipient has seen this message. Drives the text double-check
  /// and the reaction "watched" dot; ignored for plain media bubbles.
  final bool isSeen;

  /// Whether the friend's phone has received this text (two grey ticks).
  final bool isDelivered;

  /// Whether the local user keeps read receipts on; when off, "seen" state is
  /// never rendered (reciprocal).
  final bool readReceiptsEnabled;

  /// Whether the bubble is the current target of a reply jump (tinted).
  final bool isHighlighted;

  /// Blur state of the message media; loosely typed to tolerate API variation.
  final dynamic isBlur;

  /// The quoted message this bubble replies to; loosely typed.
  final dynamic replyTo;

  /// The pair "Watch together" plays for this reaction, built by the screen
  /// with [WatchTogetherPair.forReaction]; null hides the button.
  final WatchTogetherPair? watchTogether;

  /// Invoked with a message id when the quoted-reply preview is tapped.
  final Function(int)? onTapReply;

  /// Server-side message kind; `reaction` selects the reaction bubble layout.
  final String? messageType;

  /// Whether the message is an optimistic local entry still being uploaded.
  final bool isLocal;

  /// Whether sending this message failed; the host shows "Not sent" under it.
  final bool sendFailed;

  /// Filesystem path of the local media while [isLocal] is true.
  final String? localPath;

  /// Upload progress in the range 0.0–1.0 for an in-flight local message.
  final double? uploadProgress;

  /// Identifier of this message.
  final int messageId;

  /// Identifier of the peer receiving the message.
  final int? receiverId;

  /// Whether the conversation is blocked.
  final bool? isBlocked;

  /// Text body of the sent message.
  final String message;

  /// Human-readable timestamp shown beneath the message.
  final String? time;

  /// URL or local path of the attached media file, if any.
  final String? file;

  /// Media kind of [file] (`image`, `video`, `reaction`).
  final String? mediaType;

  /// Invoked on long-press with the global press position, so the parent can
  /// open the message action menu anchored there.
  final void Function(Offset globalPosition) onLongPress;

  /// Invoked on swipe-to-reply so the parent can stage a reply to this bubble.
  final VoidCallback onReply;

  /// Creates the mutable state that manages video playback.
  @override
  State<SenderMessageWidget> createState() => _SenderMessageWidgetState();
}

/// State for [SenderMessageWidget].
///
/// Owns the video controller, deciding between a per-message file-backed
/// controller (for local uploads) and a shared cached network controller,
/// and rebuilds the controller when the logical video source changes.
class _SenderMessageWidgetState extends State<SenderMessageWidget>
    with AutomaticKeepAliveClientMixin
    implements MessageMenuExtras {
  /// Keeps this list item alive while off-screen to preserve playback state.
  @override
  bool get wantKeepAlive => true;

  /// Whether the message carries a non-empty text body.
  bool get hasMessage => widget.message.trim().isNotEmpty;

  /// Whether the message carries a non-empty media file.
  bool get hasFile => widget.file != null && widget.file!.isNotEmpty;

  /// The one-time tile's text: the upload percentage while the file is still
  /// going up (the tile replaces the media, so its progress ring is gone too),
  /// then [SenderMessageWidget.oneTimeLabel].
  String get _oneTimeText {
    final progress = widget.uploadProgress;
    return widget.isLocal && progress != null && progress < 1.0
        ? 'Sending ${(progress * 100).toInt()}%'
        : widget.oneTimeLabel!;
  }

  /// Whether [SenderMessageWidget.file] is a remote (http) URL rather than a
  /// local filesystem path.
  ///
  /// A just-sent image keeps a local path in `file` until the server URL
  /// replaces it. The image source must therefore be chosen by the path's
  /// nature, not by [SenderMessageWidget.isLocal] — that flag flips to false on
  /// send success *before* the server URL is known, and rendering a local path
  /// through a network image loader made sent photos vanish (the loader fails
  /// the bogus "URL" and shows the error placeholder) until a re-fetch supplied
  /// the real URL.
  bool get _fileIsRemote =>
      widget.file != null && widget.file!.startsWith('http');

  /// Controller for an attached video; file-backed when local, cached
  /// otherwise.
  FlickManager? _flickManager;

  /// Sets up the video controller for the initial media source.
  @override
  void initState() {
    super.initState();
    _initializeVideo();
  }

  /// Rebuilds the video controller when the logical video source changes —
  /// e.g. the media type changed, or the message flipped between a local
  /// file and a network URL — disposing the old file-backed controller first.
  @override
  void didUpdateWidget(SenderMessageWidget oldWidget) {
    super.didUpdateWidget(oldWidget);

    // The chat list rebuilds every bubble on each arriving message. Nothing
    // below can differ when the media inputs are the same, so skip the disk
    // checks (they block the UI thread).
    if (oldWidget.mediaType == widget.mediaType &&
        oldWidget.isLocal == widget.isLocal &&
        oldWidget.localPath == widget.localPath &&
        oldWidget.file == widget.file) {
      return;
    }

    final oldIsLocalFile =
        oldWidget.isLocal ||
        (oldWidget.localPath != null &&
            File(oldWidget.localPath!).existsSync());
    final newIsLocalFile =
        widget.isLocal ||
        (widget.localPath != null && File(widget.localPath!).existsSync());

    final oldPath = oldWidget.localPath ?? oldWidget.file;
    final newPath = widget.localPath ?? widget.file;

    // If the logical video source (local or network) or media type changed
    if (oldWidget.mediaType != widget.mediaType ||
        oldIsLocalFile != newIsLocalFile ||
        (!newIsLocalFile && oldPath != newPath)) {
      if (_flickManager != null) {
        final controller =
            _flickManager!.flickVideoManager?.videoPlayerController;
        if (controller != null &&
            controller.dataSourceType == DataSourceType.file) {
          _flickManager?.dispose();
        }
        _flickManager = null;
      }
      _initializeVideo();
    }
  }

  /// Creates [_flickManager] for a video or reaction attachment.
  ///
  /// When the message is local (or a local file exists at [SenderMessageWidget.localPath])
  /// a per-message [VideoPlayerController.file] is used so the in-progress
  /// upload can be previewed; otherwise the shared network controller from
  /// [VideoControllerCache] is reused. The playback listener is attached so
  /// only one video plays at a time.
  void _initializeVideo() {
    // A one-time message shows a tile, never a player.
    if (widget.oneTimeLabel != null) return;
    if ((widget.mediaType == 'video' ||
            widget.mediaType == 'reaction' ||
            widget.messageType == 'reaction') &&
        hasFile) {
      final localFile =
          widget.localPath != null ? File(widget.localPath!) : null;
      final isLocalFileAvailable = localFile != null && localFile.existsSync();

      if (widget.isLocal || isLocalFileAvailable) {
        final videoSource = localFile ?? File(widget.file!);
        _flickManager = FlickManager(
          videoPlayerController: VideoPlayerController.file(videoSource),
          autoPlay: false,
        );
      } else {
        _flickManager = VideoControllerCache.getFlickManager(widget.file!);
      }

      _flickManager?.flickVideoManager?.videoPlayerController?.addListener(
        _videoListener,
      );
    }
  }

  /// Listener that pauses every other cached video when this one starts
  /// playing. Skipped for local files since they are not in the cache.
  /// Swallows "used after disposed" errors from controller races.
  void _videoListener() {
    final controller = _flickManager?.flickVideoManager?.videoPlayerController;
    if (controller == null) return;

    try {
      if (controller.value.isInitialized && controller.value.isPlaying) {
        if (!widget.isLocal) {
          VideoControllerCache.pauseAllOtherVideos(widget.file!);
        }
      }
    } catch (_) {
      // Catch "used after disposed" errors in case of race conditions
    }
  }

  /// Detaches the playback listener and disposes the controller only when it
  /// is file-backed; cached network controllers are owned by
  /// [VideoControllerCache] and left intact.
  @override
  void dispose() {
    _flickManager?.flickVideoManager?.videoPlayerController?.removeListener(
      _videoListener,
    );
    final controller = _flickManager?.flickVideoManager?.videoPlayerController;
    if (controller != null &&
        controller.dataSourceType == DataSourceType.file) {
      _flickManager?.dispose();
    }
    super.dispose();
  }

  /// Builds the sent-message bubble: an animated highlight container wrapping
  /// a swipe-to-reply gesture, the optional quoted reply, the media (reaction
  /// bubble or image/video with upload overlay) and the text bubble.
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 500),
      decoration: BoxDecoration(
        color:
            widget.isHighlighted
                ? AppColors.allPrimaryColor.withValues(alpha: 0.15)
                : Colors.transparent,
      ),
      child: SwipeTo(
        onLeftSwipe: (details) {
          widget.onReply();
        },
        child: Align(
          alignment: Alignment.centerRight,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.75,
            ),
            child: Padding(
              padding: EdgeInsets.only(bottom: widget.closeToNext ? 2.h : 10.h),
              child: GestureDetector(
                onLongPressStart:
                    (details) => widget.onLongPress(details.globalPosition),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (widget.isForwarded)
                      ForwardedLabel(
                        color: Theme.of(
                          context,
                        ).colorScheme.onSurface.withValues(alpha: 0.5),
                      ),
                    // My reaction pins the media it answers in its own
                    // corner, so the quote tile would show it twice.
                    if (widget.replyTo != null && !_reactionShowsOriginal)
                      SenderReplyQuote(
                        replyTo: widget.replyTo,
                        onTapReply: widget.onTapReply,
                      ),
                    if (widget.oneTimeLabel != null)
                      Padding(
                        padding: EdgeInsets.only(right: 3.w, bottom: 10.h),
                        child: OneTimeNotice(
                          key: const Key('one-time-sent'),
                          // A caption bubble under it shows the time instead.
                          time: hasMessage ? null : widget.time,
                          label: _oneTimeText,
                        ),
                      )
                    else if (hasFile)
                      widget.messageType == 'reaction'
                          ? _buildReactionBubble()
                          : _withSentMediaTourMark(
                            Padding(
                              padding: EdgeInsets.only(
                                right: 3.w,
                                // The status line under it brings its own gap.
                                bottom:
                                    widget.sealStep != null && !hasMessage
                                        ? 4.h
                                        : 10.h,
                              ),
                              child: ClipRRect(
                                // The corners of a text bubble, so a sent
                                // photo or video reads as a message.
                                borderRadius: chatBubbleRadius(outgoing: true),
                                child: Stack(
                                  children: [
                                    ConstrainedBox(
                                      constraints: BoxConstraints(
                                        maxHeight: 200.h,
                                      ),
                                      child:
                                          widget.mediaType == 'image'
                                              ? !_fileIsRemote
                                                  ? Image.file(
                                                    File(widget.file!),
                                                    semanticLabel: 'Photo',
                                                    fit: BoxFit.cover,
                                                    width: double.infinity,
                                                    // A camera photo is many
                                                    // megapixels; decode it no
                                                    // larger than the screen.
                                                    cacheWidth:
                                                        InboxCustomNetworkImage.decodeWidthOf(
                                                          context,
                                                        ),
                                                  )
                                                  : Semantics(
                                                    button: true,
                                                    label:
                                                        'Photo. Opens full screen.',
                                                    child: GestureDetector(
                                                      onTap:
                                                          () => Navigator.of(
                                                            context,
                                                          ).push(
                                                            MaterialPageRoute(
                                                              builder:
                                                                  (
                                                                    _,
                                                                  ) => FullScreenImageViewer(
                                                                    url:
                                                                        widget
                                                                            .file!,
                                                                  ),
                                                            ),
                                                          ),
                                                      child:
                                                          InboxCustomNetworkImage(
                                                            urls: widget.file!,
                                                            localPath:
                                                                widget
                                                                    .localPath,
                                                            width:
                                                                double.infinity,
                                                            fit: BoxFit.cover,
                                                          ),
                                                    ),
                                                  )
                                              : _flickManager != null
                                              ? ValueListenableBuilder(
                                                valueListenable:
                                                    _flickManager!
                                                        .flickVideoManager!
                                                        .videoPlayerController!,
                                                builder: (
                                                  context,
                                                  value,
                                                  child,
                                                ) {
                                                  return RepaintBoundary(
                                                    child: AspectRatio(
                                                      aspectRatio:
                                                          value.isInitialized
                                                              ? value
                                                                  .aspectRatio
                                                              : 16 / 9,
                                                      child: FlickVideoPlayer(
                                                        key: ValueKey(
                                                          _flickManager,
                                                        ),
                                                        flickManager:
                                                            _flickManager!,
                                                        flickVideoWithControls:
                                                            const FlickVideoWithControls(
                                                              videoFit:
                                                                  BoxFit.cover,
                                                              controls:
                                                                  CustomFlickPortraitControls(),
                                                            ),
                                                      ),
                                                    ),
                                                  );
                                                },
                                              )
                                              : Container(
                                                height: 100.h,
                                                width: double.infinity,
                                                alignment: Alignment.center,
                                                child:
                                                    const CircularProgressIndicator(),
                                              ),
                                    ),
                                    if (widget.isLocal &&
                                        widget.uploadProgress != null &&
                                        widget.uploadProgress! < 1.0)
                                      Positioned.fill(
                                        child: Container(
                                          color: Colors.black54,
                                          child: Center(
                                            child: Stack(
                                              alignment: Alignment.center,
                                              children: [
                                                SizedBox(
                                                  height: 40.sp,
                                                  width: 40.sp,
                                                  child:
                                                      CircularProgressIndicator(
                                                        value:
                                                            widget
                                                                .uploadProgress,
                                                        color: Colors.white,
                                                        strokeWidth: 3.w,
                                                      ),
                                                ),
                                                Text(
                                                  "${(widget.uploadProgress! * 100).toInt()}%",
                                                  style: TextFontStyle
                                                      .headline12w400CFFFFFFPoppins
                                                      .copyWith(
                                                        fontSize: 11.sp,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                      ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    if (!_uploading)
                                      mediaCorner(
                                        isVideo: widget.mediaType == 'video',
                                        child: _buildMediaCorner(),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                    if (hasMessage)
                      SenderTextBubble(
                        message: widget.message,
                        time: widget.time,
                        isLocal: widget.isLocal,
                        sendFailed: widget.sendFailed,
                        isSeen: widget.isSeen,
                        isDelivered: widget.isDelivered,
                        readReceiptsEnabled: widget.readReceiptsEnabled,
                        isEdited: widget.isEdited,
                      ),
                    if (_buildSealStatus() case final status?) status,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Whether the media is still going up (its progress ring covers it).
  bool get _uploading {
    final progress = widget.uploadProgress;
    return widget.isLocal && progress != null && progress < 1.0;
  }

  /// The time in the corner of my sent photo or video, as WhatsApp prints
  /// it on a photo. A captioned photo leaves the time to its caption bubble;
  /// then the corner stays empty. Where it stands for the recipient is the
  /// line under it ([_buildSealStatus]), not in here: a narrow photo had no
  /// room for both.
  Widget _buildMediaCorner() {
    final time = hasMessage ? null : widget.time;
    if (time == null || time.isEmpty) return const SizedBox.shrink();
    return MediaMetaChip(text: time);
  }

  /// "Sealed", "Opened" or "Reaction back" under my sent photo or video (and
  /// under its caption, when it has one), or nothing for any other message.
  Widget? _buildSealStatus() {
    final step = widget.sealStep;
    if (step == null ||
        !hasFile ||
        widget.oneTimeLabel != null ||
        widget.messageType == 'reaction') {
      return null;
    }
    return Padding(
      padding: EdgeInsets.only(right: 8.w, bottom: 10.h),
      child: SealedStatusTracker(step: step, label: widget.sealLabel),
    );
  }

  /// Puts the one-time coach mark on [media], the first thing this install
  /// ever sends.
  ///
  /// The sender side needs its own lesson: nothing on screen tells you that
  /// what you just sent is hidden until the other person opens it, or that
  /// their face is coming back into this same thread. Fires right after the
  /// send, while the user is still looking at what they did.
  Widget _withSentMediaTourMark(Widget media) {
    // Only a bubble that is *being sent right now* may claim this. Without the
    // gate the tip landed on whichever of the user's photos happened to be
    // newest in the thread — Achia got it on one sent 20 hours earlier — and it
    // fired in the same frame as the composer's "Send a Reacti" tip, starting a
    // second showcase that swallowed the first.
    if (!FirstRunTour.claimMark(
      kKeyTourSentMediaSeen,
      widget.messageId,
      eligible: widget.isLocal,
    )) {
      return media;
    }

    return TourMark(
      markKey: FirstRunTour.sentMediaKey,
      showOnceKey: kKeyTourSentMediaSeen,
      // Forced below the bubble: the reaction arrives as the next message in
      // the thread, so the tooltip sits in the space it will land in and the
      // arrow points back up at what was just sent.
      tooltipPosition: TooltipPosition.bottom,
      title: "Sent & sealed 🔒",
      description:
          "They reveal it when they open it and their reaction comes back "
          "right here.",
      child: media,
    );
  }

  /// Builds my own reaction the way a friend's reaction is drawn (see
  /// [ReturnedReactionBubble]): the face filling a photo-shaped bubble
  /// against the right edge, the media it answers pinned in its corner, and
  /// in its bottom corner the time and the quiet "watched" dot (a spinner
  /// while the reaction is still uploading).
  ///
  /// A tap opens it big ([_openReaction]); Replay and Full screen are in the
  /// press-and-hold menu ([menuExtras]). Drawing only: the clip is the same
  /// cached player, and how the reaction is recorded and uploaded is
  /// untouched.
  Widget _buildReactionBubble() {
    return Padding(
      padding: EdgeInsets.only(right: 3.w, bottom: 10.h),
      child: ReturnedReactionBubble(
        outgoing: true,
        meta: widget.time ?? '',
        original: _buildOriginalThumbnail(),
        onOriginalTap: () {
          final id = widget.replyTo?.id;
          if (id is int) widget.onTapReply?.call(id);
        },
        // The reaction is the app's only "did they see my reaction" signal:
        // a hollow ring that fills once the recipient watches it.
        trailing:
            widget.isLocal
                ? const MessageStatusTicks(
                  status: MessageTickStatus.sending,
                  // White, for the dark corner chip.
                  spinnerColor: Colors.white,
                  size: 9,
                )
                : ReactionSeenDot(
                  seen: widget.isSeen && widget.readReceiptsEnabled,
                ),
        video: _buildReactionVideo(),
        onTap: _openReaction,
      ),
    );
  }

  /// Whether this is my reaction with the media it answers pinned in its
  /// corner (see [_buildOriginalThumbnail]).
  bool get _reactionShowsOriginal =>
      widget.messageType == 'reaction' && _buildOriginalThumbnail() != null;

  /// A tiny thumbnail of the media my reaction answers, or null: the photo,
  /// or a dark tile with a play mark for a video (no still of a video is
  /// stored). I opened that media to react to it, so showing it reveals
  /// nothing sealed, and the quote tile it replaces showed the same picture.
  /// A quote the server still marks sealed is left to the quote tile, which
  /// draws it sealed, and so is a one-time reaction (drawn as a notice).
  Widget? _buildOriginalThumbnail() {
    final original = widget.replyTo;
    if (original == null ||
        widget.oneTimeLabel != null ||
        quoteIsSealed(original.isBlurred)) {
      return null;
    }
    final String? file = original.file is String ? original.file : null;
    if (file == null || !file.startsWith('http')) return null;
    return switch (original.mediaType) {
      'image' => InboxCustomNetworkImage(urls: file, fit: BoxFit.cover),
      'video' => const QuotedVideoTile(),
      _ => null,
    };
  }

  /// What a tap on my reaction does: "Watch together" where it is offered,
  /// else the reaction alone full screen; null while there is no player.
  VoidCallback? get _openReaction {
    if (widget.watchTogether != null) return _openWatchTogether;
    if (_flickManager != null) return _openFullScreen;
    return null;
  }

  /// Opens "Watch together" for this reaction.
  void _openWatchTogether() {
    final pair = widget.watchTogether;
    if (pair != null) WatchTogetherScreen.open(context, pair);
  }

  /// Opens the reaction alone, full screen, in its own player.
  void _openFullScreen() {
    final manager = _flickManager;
    if (manager == null) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FullScreenVideoViewer(flickManager: manager),
      ),
    );
  }

  /// My reaction's own rows in the press-and-hold menu: "Watch together",
  /// "Full screen" and "Replay", where each applies. Nothing for any other
  /// message, a one-time tile, or while there is no player.
  @override
  List<MessageAction> get menuExtras {
    final manager = _flickManager;
    if (widget.messageType != 'reaction' ||
        widget.oneTimeLabel != null ||
        manager == null) {
      return const [];
    }
    return [
      if (widget.watchTogether != null)
        MessageAction(
          icon: Icons.splitscreen_rounded,
          label: 'Watch together',
          onTap: _openWatchTogether,
        ),
      MessageAction(
        icon: Icons.open_in_full_rounded,
        label: 'Full screen',
        onTap: _openFullScreen,
      ),
      MessageAction(
        icon: Icons.replay_rounded,
        label: 'Replay',
        onTap: () => manager.flickControlManager?.replay(),
      ),
    ];
  }

  /// The reaction clip filling its bubble, under the upload-progress ring
  /// while it is still being sent. The player's own full-screen toggle is
  /// dropped: full screen is a tap away (or in the press-and-hold menu).
  Widget _buildReactionVideo() {
    final manager = _flickManager;
    final progress = widget.uploadProgress;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (manager == null)
          const Center(child: CircularProgressIndicator())
        else
          FlickVideoPlayer(
            key: ValueKey(manager),
            flickManager: manager,
            // With the face framing switch on the picture is shown around
            // the face rather than its middle. (My own one-time reaction is
            // a tile and never gets here.)
            flickVideoWithControls:
                FeatureFlags.instance.isEnabled(Flags.faceFraming)
                    ? FaceFramedFlick(
                      controller:
                          manager.flickVideoManager!.videoPlayerController!,
                      controls: const CustomFlickPortraitControls(
                        showFullscreenToggle: false,
                      ),
                    )
                    : const FlickVideoWithControls(
                      videoFit: BoxFit.cover,
                      controls: CustomFlickPortraitControls(
                        showFullscreenToggle: false,
                      ),
                    ),
          ),
        if (widget.isLocal && progress != null && progress < 1.0)
          ColoredBox(
            color: Colors.black54,
            child: Center(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox.square(
                    dimension: 40.sp,
                    child: CircularProgressIndicator(
                      value: progress,
                      color: Colors.white,
                      strokeWidth: 3.w,
                    ),
                  ),
                  Text(
                    "${(progress * 100).toInt()}%",
                    style: TextStyle(
                      fontSize: 11.sp,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

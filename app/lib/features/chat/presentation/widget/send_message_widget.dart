import 'dart:async';
import 'dart:io';

import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/constants/text_font_style.dart';
import 'package:reacti_app/features/chat/logic/video_send_compressor.dart';
import 'package:reacti_app/helpers/feedback_service.dart';
import 'package:reacti_app/gen/colors.gen.dart';
import 'package:reacti_app/theme/app_theme.dart';
import 'package:reacti_app/theme/reacti_scale.dart';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:reacti_app/helpers/text_direction.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../networks/api_access.dart';
import 'package:reacti_app/features/tour/first_run_tour.dart';
import 'one_time_notice.dart';

/// Message composer pinned to the bottom of an inbox screen.
///
/// Renders an optional selected-media preview, a multiline text field, an
/// attachment button and a send button. On send it notifies the parent via
/// [onSend] (for optimistic insertion) and then dispatches the message
/// through `sendGroupMessageRx` or `sendMessageRx` depending on [isGroup],
/// forwarding upload progress through [onProgress] and completion through
/// [onSuccess]. Used by [InboxScreen] and [GroupInboxScreen].
///
/// Laid out as WhatsApp's current iPhone bar: a round "+" (attach), a
/// pill-shaped field, and one round lime button at the end: the camera
/// while there is nothing to send, the send arrow once there is.
///
/// The staged-media preview lives *inside* the composer container, on its
/// own card above the input row, not floating over the thread, so a
/// picked-but-unsent image can't be mistaken for an already-sent message.
class SendMessageWidget extends StatefulWidget {
  /// Creates the message composer.
  ///
  /// [id] is the conversation target (peer id or group id) and
  /// [messageController] backs the text field. [image] / [mediaType] are the
  /// shared notifiers holding the currently selected attachment, while
  /// [onTapMedia] opens the attachment picker. [replyToId] links the
  /// outgoing message to a quoted message. [isGroup] selects the group vs.
  /// one-to-one send path. [onSend], [onProgress] and [onSuccess] report the
  /// optimistic send, upload progress and final result to the parent.
  /// [blockSendWhenViolated], [file] and [type] are accepted for
  /// compatibility but not central to the send flow.
  const SendMessageWidget({
    super.key,
    required this.id,
    required this.messageController,
    this.blockSendWhenViolated = false,
    this.file,
    this.onTapMedia,
    this.onTapCamera,
    this.showAttachTourMark = false,
    this.type,
    this.image,
    this.mediaType,
    this.replyToId,
    this.oneTime,
    required this.isGroup,
    this.onSend,
    this.onProgress,
    this.onSuccess,
  });

  /// A pre-selected attachment file, if any.
  final XFile? file;

  /// Identifier of the conversation target (peer user id or group id).
  final int id;

  /// Controller backing the message text field.
  final TextEditingController messageController;

  /// Whether sending should be blocked after a policy violation.
  final bool blockSendWhenViolated;

  /// Invoked when the attachment button is tapped.
  final VoidCallback? onTapMedia;

  /// Invoked by the round lime camera button at the end of the bar, which
  /// opens the camera straight away (the attach sheet still offers it too).
  /// Null hides the shortcut.
  final VoidCallback? onTapCamera;

  /// Whether the attachment button carries the first-run coach mark.
  ///
  /// Only the 1:1 inbox passes `true`, and only while the mark is still
  /// unseen. The mark's target is a static [GlobalKey], so two composers
  /// alive at once — a push transition between two chat screens — would be a
  /// duplicate-key crash. Restricting it to one screen, for the handful of
  /// launches before it is consumed, keeps that window closed.
  final bool showAttachTourMark;

  /// Optional message-type hint supplied by the parent.
  final String? type;

  /// Shared notifier holding the currently selected attachment.
  final ValueNotifier<XFile?>? image;

  /// Shared notifier holding the media kind of the selected attachment.
  final ValueNotifier<String?>? mediaType;

  /// Identifier of the message being replied to, if this is a reply.
  final int? replyToId;

  /// Whether the composer targets a group conversation.
  final bool isGroup;

  /// The chat's one-time choice, or null when the chat does not offer
  /// one-time media. With a photo or video staged, a "1" button in the text
  /// field flips it; when on, the staged media is sent as one-time. The send
  /// (or removing the staged media) clears it.
  final ValueNotifier<bool>? oneTime;

  /// Called when the user sends, so the parent can insert an optimistic
  /// message keyed by `tempId` before the network request completes.
  final Function(String text, XFile? file, String mediaType, int tempId)?
  onSend;

  /// Called repeatedly with the upload progress (0.0–1.0) of the message.
  final Function(int tempId, double progress)? onProgress;

  /// Called when the send finishes, reporting success or failure.
  final Function(int tempId, bool success)? onSuccess;

  /// Creates the mutable state for the composer.
  @override
  State<SendMessageWidget> createState() => _SendMessageWidgetState();
}

/// State for [SendMessageWidget]; builds the composer UI and handles the
/// send action.
class _SendMessageWidgetState extends State<SendMessageWidget> {
  /// Builds the composer container: an optional staged-attachment card
  /// directly above the input row (attachment button, text field, send
  /// button).
  ///
  /// Rebuilt via a merged [Listenable] on the text controller and the shared
  /// attachment notifiers, so the preview and the send button's lit/resting
  /// state stay in sync with what is currently staged.
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: 16.h,
        left: 16.w,
        right: 16.w,
        top: 12.h,
      ),
      child: ListenableBuilder(
        listenable: Listenable.merge([
          widget.messageController,
          widget.image,
          widget.mediaType,
          widget.oneTime,
        ]),
        builder: (context, _) {
          final stagedFile = widget.image?.value;
          final isVideo = widget.mediaType?.value == 'video';
          final hasText = widget.messageController.text.trim().isNotEmpty;
          final canSend = stagedFile != null || hasText;

          return Container(
            key: const Key('composer_container'),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (stagedFile != null)
                  _buildStagedCard(stagedFile, isVideo: isVideo),
                _buildInputRow(
                  canSend: canSend,
                  offerOneTime: stagedFile != null,
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// The staged attachment on its own card above the input row, with the
  /// one-time notice under it when the "1" is lit.
  Widget _buildStagedCard(XFile stagedFile, {required bool isVideo}) {
    return Container(
      margin: EdgeInsets.only(bottom: 8.h),
      padding: EdgeInsets.all(6.sp),
      decoration: BoxDecoration(
        color: context.reacti.card,
        borderRadius: BorderRadius.circular(ReactiRadius.large.r),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _StagedAttachmentPreview(
            file: stagedFile,
            isVideo: isVideo,
            onRemove: _clearAttachment,
          ),
          // Says in words what the lit "1" button means.
          if (widget.oneTime?.value ?? false)
            Padding(
              padding: EdgeInsets.only(left: 6.w, bottom: 4.h),
              child: const OneTimeNotice(
                key: Key('one-time-staged'),
                label: 'Will be sent as one-time',
              ),
            ),
        ],
      ),
    );
  }

  /// The input row, laid out as WhatsApp's current iPhone bar: a round "+"
  /// (attach), the multiline text field, and one round lime button at the
  /// end: the camera while there is nothing to send, the send arrow once
  /// [canSend]. Sending a photo for a reaction is Reacti's main action, so
  /// the camera is the one lime thing on the chat screen.
  /// [offerOneTime] puts the "1" button in the text field (media is staged).
  Widget _buildInputRow({required bool canSend, required bool offerOneTime}) {
    return Row(
      spacing: 8.w,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        _buildAttachmentButton(),
        Expanded(child: _buildTextField(offerOneTime: offerOneTime)),
        _buildEndButton(canSend: canSend),
      ],
    );
  }

  /// The circular attachment (media picker) button.
  ///
  /// Carries the first-run coach mark when [SendMessageWidget.showAttachTourMark]
  /// is set — this is the control that starts a Reacti, and nothing else in the
  /// app points at it.
  Widget _buildAttachmentButton() {
    final button = _buildAttachmentIcon();

    return Padding(
      padding: EdgeInsets.symmetric(vertical: 2.h),
      child:
          widget.showAttachTourMark
              ? TourMark(
                markKey: FirstRunTour.attachKey,
                // The composer only exists once the thread has loaded, so the
                // mark has to fire itself; the screen's initState runs while
                // the thread is still a skeleton.
                showOnceKey: kKeyTourAttachSeen,
                title: "Send a Reacti",
                description:
                    "Send a photo or video and get their real reaction back.",
                child: button,
              )
              : button,
    );
  }

  /// The attachment button itself, without any coach-mark wrapping: a "+"
  /// in a round on the field's colour, 44 pt, as WhatsApp's bar has it.
  Widget _buildAttachmentIcon() {
    return Semantics(
      button: true,
      label: 'Attach a photo or video',
      child: GestureDetector(
        onTap: widget.onTapMedia,
        // Opaque, so the whole 44 pt square takes the tap, not only the
        // icon's lines.
        behavior: HitTestBehavior.opaque,
        child: Container(
          key: const Key('composer_attach_button'),
          width: 44.w,
          height: 44.w,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: context.reacti.card,
          ),
          child: Icon(
            Icons.add_rounded,
            size: 26.sp,
            color: context.reacti.iconPrimary,
          ),
        ),
      ),
    );
  }

  /// The multiline message text field: a borderless pill on the card colour.
  /// Its end holds the one-time "1" button when [offerOneTime] and the chat
  /// offers one-time media.
  Widget _buildTextField({required bool offerOneTime}) {
    // Every state's border is set explicitly: the theme's enabledBorder
    // would otherwise draw a hairline around the pill.
    final pill = OutlineInputBorder(
      borderRadius: BorderRadius.circular(ReactiRadius.pill),
      borderSide: BorderSide.none,
    );
    // Rebuilt as the text changes, so Hebrew typed into the box starts on
    // the right from its first letter.
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: widget.messageController,
      builder:
          (context, value, _) => TextFormField(
            controller: widget.messageController,
            textDirection: directionOfText(value.text),
            decoration: InputDecoration(
              filled: true,
              fillColor: context.reacti.card,
              suffixIcon: _buildFieldEnd(offerOneTime: offerOneTime),
              contentPadding: EdgeInsets.symmetric(
                horizontal: 16.w,
                vertical: 12.h,
              ),
              hintText: "Message",
              hintStyle: ReactiType.chatBody.copyWith(
                color: context.reacti.textSecondary,
              ),
              border: pill,
              enabledBorder: pill,
              focusedBorder: pill,
            ),
            maxLines: 3,
            minLines: 1,
            textInputAction: TextInputAction.newline,
            style: ReactiType.chatBody.copyWith(
              color: context.reacti.textPrimary,
            ),
          ),
    );
  }

  /// What sits at the end of the text field: the one-time "1" toggle while
  /// media is staged ([offerOneTime]) and the chat offers it, else nothing.
  Widget? _buildFieldEnd({required bool offerOneTime}) {
    final oneTime = widget.oneTime;
    if (!offerOneTime || oneTime == null) return null;
    return OneTimeToggle(
      armed: oneTime,
      tourKey: FirstRunTour.oneTimeComposerKey,
    );
  }

  /// The round lime button at the end of the bar: send when [canSend]
  /// (something staged or typed), otherwise the camera, when the screen
  /// gives a camera handler. The two swap with a fade only, no grow, so a
  /// tap right after typing never misses.
  Widget _buildEndButton({required bool canSend}) {
    final Widget button;
    if (canSend) {
      button = _buildLitSendButton();
    } else if (widget.onTapCamera != null) {
      button = _buildCameraButton();
    } else {
      button = const SizedBox.shrink();
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 150),
      child: button,
    );
  }

  /// The camera button: opens the camera straight away (the attach sheet
  /// still offers it too).
  Widget _buildCameraButton() {
    return _limeRound(
      key: const Key('composer_camera_button'),
      label: 'Camera',
      onTap: widget.onTapCamera!,
      icon: Icons.photo_camera_outlined,
    );
  }

  /// The send button: an up arrow.
  Widget _buildLitSendButton() {
    return _limeRound(
      key: const Key('composer_send_button'),
      label: 'Send',
      onTap: _handleSend,
      icon: Icons.arrow_upward_rounded,
    );
  }

  /// A 44 pt round lime button showing [icon], keyed [key] for tests and
  /// read as [label] by screen readers.
  Widget _limeRound({
    required Key key,
    required String label,
    required VoidCallback onTap,
    required IconData icon,
  }) {
    return Padding(
      // Keyed on the padding so the switcher fades between the two buttons.
      key: ValueKey('end-$label'),
      padding: EdgeInsets.symmetric(vertical: 2.h),
      child: Semantics(
        button: true,
        label: label,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Container(
            key: key,
            width: 44.w,
            height: 44.w,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: context.reacti.brandFill,
            ),
            child: Icon(icon, size: 22.sp, color: context.reacti.onBrandFill),
          ),
        ),
      ),
    );
  }

  /// Clears the staged attachment (and its media-type) from the shared
  /// notifiers, hiding the preview.
  void _clearAttachment() {
    widget.image?.value = null;
    widget.mediaType?.value = null;
    widget.oneTime?.value = false;
  }

  /// Validates, optimistically reports the send to the parent, clears the
  /// composer, then dispatches the message through the appropriate rx data
  /// source — group or one-to-one — wiring progress and completion callbacks.
  ///
  /// Behaviour is unchanged from before the in-composer layout change: an
  /// empty composer (no text and no attachment) is a no-op, and the
  /// `type: "normal"` payload / optimistic-insert contract are preserved.
  void _handleSend() {
    final messageText = widget.messageController.text.trim();
    final messageFile = widget.image?.value;
    final mediaType = widget.mediaType?.value ?? 'text';

    if (messageText.isEmpty && messageFile == null) {
      return; // Prevent sending if the message is empty
    }

    // Temporary id correlating the optimistic message with the later
    // progress/success callbacks.
    final tempId = DateTime.now().millisecondsSinceEpoch;

    // Read before onSend (the host reads the same switch for its optimistic
    // bubble) and cleared right after, so it applies to this message only.
    final oneTime = messageFile != null && (widget.oneTime?.value ?? false);

    if (widget.onSend != null) {
      widget.onSend!(messageText, messageFile, mediaType, tempId);
    }
    widget.oneTime?.value = false;

    // Light haptic on send (1:1 and group both route through here).
    FeedbackService.messageSent();

    widget.messageController.clear();
    if (widget.image != null) widget.image!.value = null;
    if (widget.mediaType != null) widget.mediaType!.value = null;

    // Compress a video (if any) then upload. Done AFTER the optimistic echo
    // above so the composer stays instant — the sender sees their message
    // immediately while the smaller file uploads in the background.
    unawaited(
      _compressThenSend(
        messageText,
        messageFile,
        mediaType,
        tempId,
        oneTime: oneTime,
      ),
    );
  }

  /// Builds the upload-progress callback for the message [tempId]: it passes
  /// progress on to [SendMessageWidget.onProgress] once per whole percent.
  ///
  /// The network layer reports every chunk it sends, many times a second, and
  /// the chat screen rebuilds its whole message list on each report. The
  /// bubble only shows whole percents, so anything finer is a rebuild nobody
  /// sees. An unknown total (-1, or 0) reports nothing.
  void Function(int sent, int total) _progressReporter(int tempId) {
    var lastPercent = -1;
    return (sent, total) {
      if (total <= 0) return;
      final percent = sent * 100 ~/ total;
      if (percent == lastPercent) return;
      lastPercent = percent;
      widget.onProgress?.call(tempId, sent / total);
    };
  }

  /// Prepares [messageFile] for upload — compressing it when it is a video so
  /// the recipient's playback is fast and freeze-free — then dispatches the
  /// message through the group or 1:1 rx data source.
  ///
  /// Compression is fail-safe: [prepareMediaForSend] returns the original file
  /// on any error, so a send is never blocked or lost.
  Future<void> _compressThenSend(
    String messageText,
    XFile? messageFile,
    String mediaType,
    int tempId, {
    bool oneTime = false,
  }) async {
    final fileToSend = await prepareMediaForSend(messageFile, mediaType);

    if (widget.isGroup) {
      sendGroupMessageRx
          .sendMessage(
            id: widget.id,
            message: messageText,
            file: fileToSend,
            type: "normal",
            replyToId: widget.replyToId,
            onSendProgress: _progressReporter(tempId),
            oneTime: oneTime,
          )
          .then((success) {
            if (widget.onSuccess != null) {
              widget.onSuccess!(tempId, success);
            }
            if (success) {
              getAllChatRx.getAllChat();
            }
          });
      return;
    }
    sendMessageRx
        .sendMessage(
          id: widget.id,
          message: messageText,
          file: fileToSend,
          type: "normal",
          replyToId: widget.replyToId,
          onSendProgress: _progressReporter(tempId),
          oneTime: oneTime,
        )
        .then((success) {
          if (widget.onSuccess != null) {
            widget.onSuccess!(tempId, success);
          }
          if (success) {
            getAllChatRx.getAllChat();
          }
        });
  }
}

/// The staged-attachment chip shown inside the composer: a compact thumbnail
/// with a corner × remove control and a short "ready to send" label, so a
/// picked image/video clearly reads as *about to be sent*, not already sent.
class _StagedAttachmentPreview extends StatelessWidget {
  /// Creates the staged-attachment preview.
  ///
  /// [file] is the staged attachment, [isVideo] selects the video placeholder
  /// vs. an image thumbnail, and [onRemove] un-stages it.
  const _StagedAttachmentPreview({
    required this.file,
    required this.isVideo,
    required this.onRemove,
  });

  /// The currently staged attachment.
  final XFile file;

  /// Whether the staged attachment is a video (shows a placeholder instead of
  /// decoding a frame).
  final bool isVideo;

  /// Called when the × control is tapped to un-stage the attachment.
  final VoidCallback onRemove;

  /// Side of the thumbnail, before `.w`/`.h` scaling.
  static const double _thumb = 56;

  /// Side of the round × mark, before `.sp` scaling (a 16 icon plus 2 each
  /// side).
  static const double _mark = 20;

  /// The × mark's tap area: the 48 dp minimum, whatever the screen size.
  static const double _hitArea = 48;

  @override
  Widget build(BuildContext context) {
    // The × keeps its old place and size on the thumbnail's corner, but takes
    // taps across 48x48. It sits in this outer Stack rather than on the
    // thumbnail itself because a Stack only passes on taps inside its own
    // box, and the thumbnail alone is too small to hold that area.
    final markEnd = 6.w + _thumb.w + 6.w;
    return Stack(
      key: const Key('staged_attachment_preview'),
      clipBehavior: Clip.none,
      children: [
        _buildRow(context),
        PositionedDirectional(
          start: markEnd - _mark.sp / 2 - _hitArea / 2,
          top: 0,
          child: _buildRemoveButton(),
        ),
      ],
    );
  }

  /// The thumbnail followed by the "ready to send" line.
  Widget _buildRow(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(left: 6.w, right: 6.w, top: 6.h, bottom: 10.h),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10.r),
            child: SizedBox(
              height: _thumb.h,
              width: _thumb.w,
              child:
                  isVideo
                      ? Container(
                        color: AppColors.c000000,
                        child: Icon(
                          Icons.videocam_rounded,
                          color: AppColors.cFFFFFF,
                          size: 24.sp,
                        ),
                      )
                      : Image.file(
                        File(file.path),
                        fit: BoxFit.cover,
                        // A missing/undecodable staged file shows a neutral
                        // placeholder rather than crashing the composer.
                        errorBuilder:
                            (context, error, stackTrace) => Container(
                              color: AppColors.c333333,
                              child: Icon(
                                Icons.image_outlined,
                                color: AppColors.cFFFFFF,
                                size: 24.sp,
                              ),
                            ),
                      ),
            ),
          ),
          SizedBox(width: 12.w),
          Flexible(
            child: Text(
              isVideo ? '1 video ready to send' : '1 photo ready to send',
              style: TextFontStyle.headline14w500CFFFFFFPoppins.copyWith(
                color: context.reacti.textPrimary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  /// The round × that un-stages the attachment, drawn at its old size at the
  /// top of a 48x48 tap area.
  Widget _buildRemoveButton() {
    return Semantics(
      button: true,
      label: 'Remove attachment',
      child: GestureDetector(
        key: const Key('remove_staged_attachment'),
        behavior: HitTestBehavior.opaque,
        onTap: onRemove,
        child: SizedBox(
          width: _hitArea,
          height: _hitArea,
          child: Align(
            alignment: Alignment.topCenter,
            child: Container(
              padding: EdgeInsets.all(2.sp),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.c000000,
              ),
              child: Icon(
                Icons.close_rounded,
                size: 16.sp,
                color: AppColors.cFFFFFF,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

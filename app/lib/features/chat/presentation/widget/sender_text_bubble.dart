import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../theme/app_theme.dart';
import 'chat_bubble_layout.dart';
import 'message_status_ticks.dart';

/// The text portion of an outgoing (sent) chat bubble.
///
/// Renders [message] in the sent-bubble colour with its [time] and a sent
/// indicator tucked in at the bottom right (see [ChatBubbleText]): a small
/// spinner while the message is still uploading ([isLocal] true) or a check
/// mark once it is delivered. Extracted from `SenderMessageWidget` so the bubble's
/// presentation can be unit-tested in isolation.
class SenderTextBubble extends StatelessWidget {
  /// Creates the sent-message text bubble.
  ///
  /// [message] is the text body, [time] the human-readable timestamp, and
  /// [isLocal] whether the message is still an optimistic, in-flight entry
  /// (which shows a spinner instead of the delivered check mark).
  const SenderTextBubble({
    super.key,
    required this.message,
    required this.isLocal,
    this.time,
    this.isSeen = false,
    this.readReceiptsEnabled = true,
    this.isEdited = false,
    this.sendFailed = false,
  });

  /// Whether sending this message failed (shows a red mark, not a spinner).
  final bool sendFailed;

  /// Whether the sender has edited this message (shows an "edited" label).
  final bool isEdited;

  /// Text body of the sent message.
  final String message;

  /// Human-readable timestamp shown beneath the message.
  final String? time;

  /// Whether the message is an optimistic local entry still being uploaded.
  final bool isLocal;

  /// Whether the recipient has seen this message (drives the double check).
  final bool isSeen;

  /// Whether the local user keeps read receipts on; when off, "seen" is never
  /// rendered (reciprocal).
  final bool readReceiptsEnabled;

  @override
  Widget build(BuildContext context) {
    final onBubble = context.reacti.onBubbleOut;
    return Padding(
      padding: EdgeInsets.only(right: 3.w),
      child: Container(
        padding: EdgeInsets.fromLTRB(14.w, 8.h, 12.w, 7.h),
        decoration: BoxDecoration(
          color: context.reacti.bubbleOut,
          borderRadius: chatBubbleRadius(outgoing: true),
        ),
        child: ChatBubbleText(
          message: message,
          textColor: onBubble,
          meta: ChatBubbleMeta(
            time: time,
            isEdited: isEdited,
            color: onBubble.withValues(alpha: 0.6),
            status: MessageStatusTicks(
              status:
                  sendFailed
                      ? MessageTickStatus.failed
                      : tickStatusFor(
                        isLocal: isLocal,
                        isSeen: isSeen,
                        readReceiptsEnabled: readReceiptsEnabled,
                      ),
              // brandAccent: lime on the dark olive bubble, dark olive on the
              // light lime one, so the ticks read in both modes.
              checkColor: context.reacti.brandAccent,
              spinnerColor: onBubble,
              size: 14,
            ),
          ),
        ),
      ),
    );
  }
}

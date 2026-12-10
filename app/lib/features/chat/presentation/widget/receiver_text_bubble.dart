import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../theme/app_theme.dart';
import 'chat_bubble_layout.dart';

/// The text portion of an incoming (received) chat bubble.
///
/// Renders [message] in the received-bubble colour with its [time] tucked in
/// at the bottom right (see [ChatBubbleText]). [hasFile] reflects whether media follows below the
/// text — it drives the bottom margin so the text sits snug against the
/// media when present. Extracted from `ReceiverMessageWidget` so the
/// bubble's presentation can be unit-tested in isolation.
class ReceiverTextBubble extends StatelessWidget {
  /// Creates the received-message text bubble.
  ///
  /// [message] is the text body, [time] the human-readable timestamp, and
  /// [hasFile] whether the bubble also carries a media attachment below.
  const ReceiverTextBubble({
    super.key,
    required this.message,
    required this.hasFile,
    this.time,
    this.isEdited = false,
    this.senderName,
  });

  /// Whether the sender has edited this message (shows an "edited" label).
  final bool isEdited;

  /// The sender's name, drawn above the text in the accent colour. Given on
  /// the bubble that opens a run of messages in a group, as WhatsApp names
  /// the sender there; null everywhere else.
  final String? senderName;

  /// Text body of the received message.
  final String message;

  /// Human-readable timestamp shown beneath the message.
  final String? time;

  /// Whether this text is a caption sitting under media (drives the gap above
  /// it). The media renders first, so the spacing belongs on top.
  final bool hasFile;

  @override
  Widget build(BuildContext context) {
    final onBubble = context.reacti.onBubbleIn;
    return Container(
      margin: EdgeInsets.only(top: hasFile ? 6.h : 0),
      padding: EdgeInsets.fromLTRB(14.w, 8.h, 12.w, 7.h),
      decoration: BoxDecoration(
        color: context.reacti.bubbleIn,
        borderRadius: chatBubbleRadius(outgoing: false),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (senderName != null && senderName!.trim().isNotEmpty)
            Padding(
              padding: EdgeInsets.only(bottom: 2.h),
              child: Text(
                senderName!.trim(),
                key: const Key('bubble-sender-name'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5.sp,
                  fontWeight: FontWeight.w600,
                  color: context.reacti.brandAccent,
                ),
              ),
            ),
          ChatBubbleText(
            message: message,
            textColor: onBubble,
            meta: ChatBubbleMeta(
              time: time,
              isEdited: isEdited,
              color: onBubble.withValues(alpha: 0.6),
            ),
          ),
        ],
      ),
    );
  }
}

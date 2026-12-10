/// The shared shape and text layout of the refreshed chat bubbles.
///
/// Both text bubbles (sent and received) and the sealed-media card draw
/// from here, so a corner or a gap is changed in one place.
library;

import 'package:flutter/material.dart';
import 'package:reacti_app/helpers/text_direction.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../theme/reacti_scale.dart';

/// The corner radius of a chat bubble: [ReactiRadius.large] on three corners
/// and a small 6 px "tail" corner at the bottom on the sender's side
/// (bottom-right when [outgoing], bottom-left otherwise).
///
/// ponytail: every bubble keeps its tail corner. A run of messages from one
/// person is grouped by spacing only (see [closesRun]); squaring the corners
/// the bubbles share, WhatsApp-style, is the upgrade if runs still read as
/// separate messages.
BorderRadius chatBubbleRadius({required bool outgoing}) {
  final round = Radius.circular(ReactiRadius.large.r);
  final tail = Radius.circular(ReactiRadius.small.r);
  return BorderRadius.only(
    topLeft: round,
    topRight: round,
    bottomLeft: outgoing ? round : tail,
    bottomRight: outgoing ? tail : round,
  );
}

/// The inside of a text bubble: [message] in the 16 pt chat style, with
/// [meta] (time, and ticks on sent messages) tucked in at the bottom right.
///
/// A short message keeps [meta] on its own line's end; a longer one wraps
/// and [meta] drops to the right end of a new line, as in WhatsApp and
/// iMessage. Pure layout: colours come from the caller.
class ChatBubbleText extends StatelessWidget {
  /// Creates the text-and-meta layout.
  ///
  /// [message] is the body, [textColor] its colour, and [meta] the small
  /// trailing row (see [ChatBubbleMeta]).
  const ChatBubbleText({
    super.key,
    required this.message,
    required this.textColor,
    required this.meta,
  });

  /// The message body.
  final String message;

  /// Colour of [message].
  final Color textColor;

  /// The trailing time (and ticks) row.
  final Widget meta;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.end,
      spacing: 8.w,
      runSpacing: 2.h,
      children: [
        // A Hebrew message reads right-to-left even though the app is
        // English: punctuation and line starts follow the message.
        Text(
          message,
          textDirection: directionOfText(message),
          style: ReactiType.chatBody.copyWith(color: textColor),
        ),
        // Nudged down a hair so the time sits on the text's baseline rather
        // than floating at its centre.
        Padding(padding: EdgeInsets.only(bottom: 1.h), child: meta),
      ],
    );
  }
}

/// The small trailing row of a text bubble: an optional "Edited" label, the
/// [time], and an optional [status] widget (the sent ticks).
class ChatBubbleMeta extends StatelessWidget {
  /// Creates the meta row. [color] tints the time and label.
  const ChatBubbleMeta({
    super.key,
    required this.time,
    required this.color,
    this.isEdited = false,
    this.status,
  });

  /// Human-readable timestamp; null shows an empty string.
  final String? time;

  /// Colour of the time and the "Edited" label.
  final Color color;

  /// Whether to show the "Edited" label before the time.
  final bool isEdited;

  /// Trailing status indicator (sent bubbles only).
  final Widget? status;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontSize: 11.sp, color: color, height: 1.2);
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 3.w,
      children: [
        if (isEdited) Text("Edited", style: style),
        Text(time ?? "", style: style),
        if (status != null) status!,
      ],
    );
  }
}

/// Whether a message sits in the same run as the [newer] message right after
/// it: both from the same sender ([senderId] equals [newerSenderId]) and sent
/// on the same local day.
///
/// The one-to-one thread draws such a message close to the next one. A
/// missing sender or send time never groups.
bool closesRun({
  required int? senderId,
  required DateTime? sentAt,
  required int? newerSenderId,
  required DateTime? newerSentAt,
}) {
  if (senderId == null || senderId != newerSenderId) return false;
  if (sentAt == null || newerSentAt == null) return false;
  return DateUtils.isSameDay(sentAt.toLocal(), newerSentAt.toLocal());
}

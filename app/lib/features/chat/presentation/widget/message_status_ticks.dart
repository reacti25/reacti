import 'package:reacti_app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

/// The delivery states shown beside an outgoing text message, as in
/// WhatsApp: sent (one tick), delivered (two ticks), seen (two lit ticks).
enum MessageTickStatus { sending, sent, delivered, seen, failed }

/// Maps raw message flags to a [MessageTickStatus].
///
/// An in-flight optimistic message ([isLocal]) is [MessageTickStatus.sending].
/// Otherwise it is [MessageTickStatus.seen] only when the recipient has seen it
/// AND the local user keeps read receipts on (receipts are reciprocal, so a
/// user who turns them off stops seeing others' seen state too); a seen
/// message then shows as delivered, as WhatsApp does. [isDelivered] (the
/// friend's phone has it) gives two ticks; everything else is one.
MessageTickStatus tickStatusFor({
  required bool isLocal,
  required bool isSeen,
  required bool readReceiptsEnabled,
  bool isDelivered = false,
}) {
  if (isLocal) return MessageTickStatus.sending;
  if (isSeen && readReceiptsEnabled) return MessageTickStatus.seen;
  if (isSeen || isDelivered) return MessageTickStatus.delivered;
  return MessageTickStatus.sent;
}

/// Sent-message status indicator: spinner (sending) → one tick (sent) → two
/// ticks (delivered) → two ticks in [seenColor] (seen).
///
/// Centralised so the text-bubble call sites render the three states
/// identically and the widget can be unit-tested in isolation. Media bubbles
/// deliberately show no tick (the reaction itself is the "seen" proof), and
/// reaction bubbles use a separate grey→green dot.
class MessageStatusTicks extends StatelessWidget {
  /// Creates the status indicator for the given [status].
  const MessageStatusTicks({
    super.key,
    required this.status,
    this.checkColor,
    this.seenColor,
    this.spinnerColor,
    this.size,
  });

  /// Which of the three states to render.
  final MessageTickStatus status;

  /// Colour of the tick(s) before the message is seen.
  final Color? checkColor;

  /// Colour of the two ticks once seen; defaults to [checkColor]. The
  /// chat bubble lights them lime, the brand's "read" colour.
  final Color? seenColor;

  /// Colour of the in-flight spinner; defaults to [checkColor].
  final Color? spinnerColor;

  /// Icon / spinner size in sp; defaults to 12.
  final double? size;

  /// What a screen reader says for [status]. The ticks differ only by count
  /// and colour, which a screen reader cannot convey on its own.
  static String semanticLabelFor(MessageTickStatus status) => switch (status) {
    MessageTickStatus.sending => 'Sending',
    MessageTickStatus.sent => 'Sent',
    MessageTickStatus.delivered => 'Delivered',
    MessageTickStatus.seen => 'Read',
    MessageTickStatus.failed => 'Not sent',
  };

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticLabelFor(status),
      excludeSemantics: true,
      child: _buildMark(context),
    );
  }

  /// The spinner, tick(s) or failure mark for [status].
  Widget _buildMark(BuildContext context) {
    final tint = checkColor ?? Colors.blueAccent;
    final s = (size ?? 12).sp;

    switch (status) {
      case MessageTickStatus.sending:
        return SizedBox(
          height: s * 0.7,
          width: s * 0.7,
          child: CircularProgressIndicator(
            color: spinnerColor ?? tint,
            strokeWidth: 1.5.w,
          ),
        );
      case MessageTickStatus.failed:
        // The send failed: a red mark instead of a spinner that never ends.
        // ponytail: always the bright red, because the only bubble that shows
        // it is dark in both modes; take a colour if a light one ever does.
        return Icon(
          Icons.error_outline_rounded,
          size: s,
          color: ReactiColors.dark.error,
        );
      case MessageTickStatus.sent:
        return Icon(Icons.check_rounded, size: s, color: tint);
      case MessageTickStatus.delivered:
        return Icon(Icons.done_all, size: s, color: tint);
      case MessageTickStatus.seen:
        return Icon(Icons.done_all, size: s, color: seenColor ?? tint);
    }
  }
}

/// Small status dot for an outgoing reaction: a hollow white ring until the
/// recipient has watched it, then a filled lime dot.
///
/// It sits in the dark corner chip on the reaction ([MediaMetaChip]), so it
/// is drawn for a dark ground in both modes. Reactions are the app's only
/// "did they see my reaction" signal, so the dot is intentionally quiet.
/// Honours the reciprocal read-receipts setting: [seen] is only passed
/// `true` when the local user keeps receipts on.
class ReactionSeenDot extends StatelessWidget {
  /// Creates the reaction status dot.
  const ReactionSeenDot({super.key, required this.seen, this.size});

  /// Whether the recipient has watched the reaction (and receipts are on).
  final bool seen;

  /// Diameter in sp; defaults to 8.
  final double? size;

  @override
  Widget build(BuildContext context) {
    final d = (size ?? 8).sp;
    return Semantics(
      label: seen ? 'Watched' : 'Not watched yet',
      child: _buildDot(context, d),
    );
  }

  /// The [d]-wide dot: filled once watched, a hollow ring before.
  Widget _buildDot(BuildContext context, double d) {
    return Container(
      height: d,
      width: d,
      // Watched is a filled dot, not yet watched a hollow ring: the two
      // differ by shape as well as colour, and both read on a light page.
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        // The brand lime fill, which reads on the chip's black in light and
        // dark mode alike (brandAccent turns olive in light mode).
        color: seen ? context.reacti.brandFill : null,
        border: seen ? null : Border.all(color: Colors.white70, width: 1.5),
      ),
    );
  }
}

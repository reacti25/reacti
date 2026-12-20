import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

/// The small dark pill in the bottom corner of a photo, video or reaction:
/// the [text] (usually the time) and an optional [trailing] mark, white on
/// a see-through black, as WhatsApp prints the time on a photo.
///
/// The words sit on the media instead of in a row under it, so a picture in
/// the chat is one object. The see-through black keeps white readable on a
/// bright photo as well as a dark one, in light and dark mode alike.
class MediaMetaChip extends StatelessWidget {
  /// Creates the chip. [text] may be empty when only [trailing] is shown.
  const MediaMetaChip({super.key, required this.text, this.trailing});

  /// The chip's words, e.g. "18:41" or "Maya · 18:41".
  final String text;

  /// A small mark after [text]: a status icon, the "watched" dot, a spinner.
  final Widget? trailing;

  /// The chip's background: black at about 45%, dark enough for white text
  /// (4.5:1 and more) over the brightest part of a photo.
  static const Color background = Color(0x73000000);

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('media-meta-chip'),
      padding: EdgeInsets.symmetric(horizontal: 7.w, vertical: 2.h),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10.r),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4.w,
        children: [
          if (text.isNotEmpty)
            // Flexible: a long name in a narrow grid cell is cut with "…"
            // instead of spilling out of the bubble.
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.sp,
                  height: 1.3,
                  color: Colors.white,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Places [child] (a [MediaMetaChip]) in its corner of a photo or video: the
/// bottom right of a photo, as WhatsApp does, and the top right of a video,
/// whose own play bar and full-screen button take the bottom edge when they
/// show. It never takes a tap: taps go to the media under it.
///
/// For a [Stack] that fills the media.
Widget mediaCorner({required bool isVideo, required Widget child}) {
  final inset = 8.w;
  // Bounded on both sides, so a chip wider than a narrow photo is cut at its
  // end with "…" instead of losing its start (the time) past the edge.
  return Positioned(
    left: inset,
    right: inset,
    top: isVideo ? inset : null,
    bottom: isVideo ? null : inset,
    child: IgnorePointer(
      child: Align(alignment: Alignment.centerRight, child: child),
    ),
  );
}

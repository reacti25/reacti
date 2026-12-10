import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import 'sealed_media_card.dart';

/// The media preview of a quoted video: a dark tile with a play icon.
///
/// Shown in the quote above a reply or a reaction ([SenderReplyQuote],
/// [ReceiverReplyQuote]) when the quoted message is a video. A video has no
/// still picture to show (none is stored), and handing its link to an image
/// widget ended in the "no image available" placeholder.
// ponytail: no real frame of the video. Add one when a still is made at
// send time and stored with the message.
class QuotedVideoTile extends StatelessWidget {
  /// Creates the tile.
  const QuotedVideoTile({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 64.w,
      height: 40.h,
      color: Colors.black87,
      alignment: Alignment.center,
      child: Icon(Icons.play_circle_outline, color: Colors.white, size: 24.sp),
    );
  }
}

/// Whether a quoted message is still sealed. The server sends the flag as a
/// number, a boolean or a string depending on the endpoint.
bool quoteIsSealed(dynamic isBlurred) =>
    isBlurred == 1 ||
    isBlurred == true ||
    isBlurred == '1' ||
    isBlurred == 'true';

/// The media preview of a quoted photo or video that is still sealed: a dark
/// tile with the seal mark.
///
/// It carries nothing of the media. A blurred copy of the real picture used
/// to stand here, which gave away colours and shapes of something the chat
/// itself shows as fully sealed.
class QuotedSealedTile extends StatelessWidget {
  /// Creates the tile.
  const QuotedSealedTile({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 64.w,
      height: 40.h,
      color: const Color(0xFF14160F),
      alignment: Alignment.center,
      child: const SealGlyph(size: 22),
    );
  }
}

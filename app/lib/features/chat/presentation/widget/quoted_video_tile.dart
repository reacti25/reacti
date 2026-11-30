import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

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

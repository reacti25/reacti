import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../theme/app_theme.dart';
import '../../../../theme/reacti_scale.dart';

/// The react-to-unlock footer of a group cluster: "3 reactions waiting".
///
/// Shown under a received original while other members' reactions to it are
/// still withheld (Feature 6). A short stack of lock discs stands in for the
/// waiting reactions, then the count and a line saying how to see them.
///
/// **It never shows any image of locked content.** The discs carry a lock
/// glyph only; the server sends a count, not who reacted, and a reaction's
/// picture stays hidden until the viewer has reacted themselves.
///
/// Pure drawing. Opening the sealed media above it is what unlocks the
/// reactions; this strip has no tap of its own.
///
/// Example: `ReactionsWaitingStrip(waiting: 3, mediaType: 'image')`.
class ReactionsWaitingStrip extends StatelessWidget {
  /// Creates the strip for [waiting] hidden reactions to a [mediaType] media.
  const ReactionsWaitingStrip({
    super.key,
    required this.waiting,
    this.mediaType,
  });

  /// How many reactions are waiting; at least 1 when the strip is shown.
  final int waiting;

  /// The original's media type (`'video'` or `'image'`), for the hint's noun.
  final String? mediaType;

  /// Most lock discs drawn, however many reactions wait: the count says the
  /// rest, and a long row of identical discs would say nothing more.
  static const int maxDiscs = 3;

  /// The headline: "1 reaction waiting" or "N reactions waiting".
  static String countLabel(int waiting) =>
      '$waiting reaction${waiting == 1 ? '' : 's'} waiting';

  /// The hint under the headline, naming the media the viewer has to open.
  static String hintLabel(String? mediaType) =>
      'Open the ${mediaType == 'video' ? 'video' : 'photo'} '
      'to see how everyone reacted';

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    return Padding(
      padding: EdgeInsets.fromLTRB(2.w, 10.h, 2.w, 2.h),
      child: Row(
        children: [
          _LockStack(count: waiting.clamp(1, maxDiscs)),
          SizedBox(width: 12.w),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  countLabel(waiting),
                  style: TextStyle(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w600,
                    color: reacti.textPrimary,
                  ),
                ),
                SizedBox(height: 1.h),
                Text(
                  hintLabel(mediaType),
                  style: ReactiType.meta.copyWith(color: reacti.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// [count] overlapping discs, each a small lime lock on a grey fill.
///
/// Every disc gets a ring in the card colour so the overlap reads as cut
/// out, the way stacked avatars do.
class _LockStack extends StatelessWidget {
  const _LockStack({required this.count});

  /// How many discs to draw (1 to [ReactionsWaitingStrip.maxDiscs]).
  final int count;

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    final size = 38.r;
    // Each disc after the first tucks 12px under the one before it.
    final step = size - 12.r;
    return SizedBox(
      width: size + step * (count - 1),
      height: size,
      child: Stack(
        children: [
          for (var i = 0; i < count; i++)
            Positioned(
              left: step * i,
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: reacti.surfaceVariant,
                  border: Border.all(color: reacti.card, width: 2),
                ),
                child: Icon(
                  Icons.lock_rounded,
                  size: 16.r,
                  color: reacti.brandAccent,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

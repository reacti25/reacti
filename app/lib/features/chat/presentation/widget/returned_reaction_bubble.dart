import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../theme/app_theme.dart';
import '../../../../theme/reacti_scale.dart';

/// A reaction, drawn as the moment the app is built for: a header ("Maya's
/// reaction", or "Your reaction" for the one I sent), the clip in a large
/// circle with a lime ring and glow, and a lime "Replay" button.
///
/// Both sides of a chat use it, so my own reaction looks like the one I get
/// back: a friend's sits on the left, mine ([outgoing]) on the right.
///
/// Pure layout. The message bubble passes in the [video] (its existing
/// player, already clipped to fit), the optional [original] thumbnail, and
/// the callbacks; how reactions are uploaded, received, watched or erased is
/// not touched here.
class ReturnedReactionBubble extends StatelessWidget {
  /// Creates the reaction layout.
  ///
  /// [name] is the reactor's first name (null or empty shows "Reaction"),
  /// [subtitle] the small line under it (time, or "Plays once"), [video] the
  /// clip shown inside the ring, [original] an optional tiny thumbnail of the
  /// media it answers, [onReplay] restarts the clip (null hides the button),
  /// and [onFullScreen] opens the clip full screen (null hides that button).
  /// [onWatchTogether] opens the clip beside the media it answers (null
  /// hides that button).
  /// [outgoing] marks my own reaction: titled "Your reaction" and laid out
  /// against the right edge. [onOriginalTap] runs when the [original]
  /// thumbnail is tapped (jump to that message), and [trailing] is a small
  /// mark after the subtitle (the sender's "watched" dot).
  const ReturnedReactionBubble({
    super.key,
    required this.name,
    required this.subtitle,
    required this.video,
    this.original,
    this.onReplay,
    this.onFullScreen,
    this.onWatchTogether,
    this.outgoing = false,
    this.onOriginalTap,
    this.trailing,
  });

  /// Largest diameter of the circle, before `.w` scaling. The reaction is
  /// the point of the app, so it fills the bubble column of a one-to-one
  /// chat; where the column is narrower (a group's reaction cluster) the
  /// circle shrinks to fit and stays round.
  static const double circleSize = 232;

  /// The reactor's first name.
  final String? name;

  /// The small line under the title.
  final String subtitle;

  /// The clip, drawn inside the ring and clipped to a circle here.
  final Widget video;

  /// Tiny thumbnail of the media this reaction answers, if known.
  final Widget? original;

  /// Restarts the clip; null hides "Replay".
  final VoidCallback? onReplay;

  /// Opens the clip full screen; null hides the button.
  final VoidCallback? onFullScreen;

  /// Opens "Watch together": this reaction beside the media it answers,
  /// played in step. Null hides the button.
  final VoidCallback? onWatchTogether;

  /// Whether this is my own reaction rather than one sent back to me.
  final bool outgoing;

  /// Runs when the [original] thumbnail is tapped; null leaves it inert.
  final VoidCallback? onOriginalTap;

  /// A small mark shown after the subtitle, if any.
  final Widget? trailing;

  /// "Your reaction" for my own; otherwise "Maya's reaction", or "Reaction"
  /// without a name.
  String get title {
    if (outgoing) return 'Your reaction';
    final n = name?.trim() ?? '';
    return n.isEmpty ? 'Reaction' : "$n's reaction";
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: 2.h, bottom: 2.h),
      child: Column(
        crossAxisAlignment:
            outgoing ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildHeader(context),
          SizedBox(height: 10.h),
          _RingedCircle(child: video),
          if (onReplay != null ||
              onFullScreen != null ||
              onWatchTogether != null) ...[
            SizedBox(height: 10.h),
            _buildActions(context),
          ],
        ],
      ),
    );
  }

  /// Thumbnail of the original (if any), then the title and subtitle.
  Widget _buildHeader(BuildContext context) {
    final reacti = context.reacti;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (original != null) ...[
          GestureDetector(
            key: const Key('reaction-original'),
            onTap: onOriginalTap,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(ReactiRadius.small.r),
              child: SizedBox(width: 32.w, height: 32.w, child: original),
            ),
          ),
          SizedBox(width: 10.w),
        ],
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6.w,
                children: [
                  Icon(
                    Icons.videocam_outlined,
                    size: 16.sp,
                    color: reacti.brandAccent,
                  ),
                  Flexible(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w600,
                        color: reacti.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 4.w,
                children: [
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12.sp,
                      color: reacti.textSecondary,
                    ),
                  ),
                  if (trailing != null) trailing!,
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// The lime "Replay" pill, the full-screen button and "Watch together".
  /// They wrap onto a second line where the column is narrow (a group's
  /// reaction cluster).
  Widget _buildActions(BuildContext context) {
    final reacti = context.reacti;
    return Wrap(
      spacing: 8.w,
      runSpacing: 8.h,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: outgoing ? WrapAlignment.end : WrapAlignment.start,
      children: [
        if (onReplay != null)
          Material(
            color: reacti.brandFill,
            shape: const StadiumBorder(),
            child: InkWell(
              key: const Key('reaction-replay'),
              customBorder: const StadiumBorder(),
              onTap: onReplay,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 9.h),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6.w,
                  children: [
                    Icon(
                      Icons.replay_rounded,
                      size: 18.sp,
                      color: reacti.onBrandFill,
                    ),
                    Text(
                      'Replay',
                      style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w600,
                        color: reacti.onBrandFill,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (onFullScreen != null)
          Material(
            color: reacti.card,
            shape: const CircleBorder(),
            child: IconButton(
              key: const Key('reaction-full-screen'),
              tooltip: 'Full screen',
              onPressed: onFullScreen,
              icon: Icon(
                Icons.open_in_full_rounded,
                size: 18.sp,
                color: reacti.iconPrimary,
              ),
            ),
          ),
        if (onWatchTogether != null)
          Material(
            color: reacti.card,
            shape: const StadiumBorder(),
            child: InkWell(
              key: const Key('reaction-watch-together'),
              customBorder: const StadiumBorder(),
              onTap: onWatchTogether,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 14.w, vertical: 9.h),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 6.w,
                  children: [
                    Icon(
                      Icons.vertical_split_rounded,
                      size: 18.sp,
                      color: reacti.iconPrimary,
                    ),
                    Text(
                      'Watch together',
                      style: TextStyle(
                        fontSize: 15.sp,
                        fontWeight: FontWeight.w600,
                        color: reacti.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// [child] clipped to a circle inside a thin gap and a brand-coloured ring
/// with a soft glow, as in the mockup.
class _RingedCircle extends StatelessWidget {
  const _RingedCircle({required this.child});

  /// What the circle shows.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    // brandAccent: the lime ring on dark, a dark olive ring on light, where
    // lime would vanish into the pale canvas.
    final ring = reacti.brandAccent;
    return Container(
      key: const Key('reaction-ring'),
      padding: EdgeInsets.all(3.w),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: reacti.chatBackground,
        border: Border.all(color: ring, width: 3.w),
        boxShadow: [
          BoxShadow(
            color: ring.withValues(alpha: 0.18),
            blurRadius: 28,
            spreadRadius: 4,
          ),
        ],
      ),
      child: ClipOval(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: ReturnedReactionBubble.circleSize.w,
          ),
          child: AspectRatio(aspectRatio: 1, child: child),
        ),
      ),
    );
  }
}

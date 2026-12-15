import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../theme/app_theme.dart';
import '../../../../theme/reacti_scale.dart';

/// A reaction, drawn as the moment the app is built for: a header ("Maya's
/// reaction", or "Your reaction" for the one I sent), the clip in a large
/// circle with a lime ring and glow, and one line of actions under it.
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
  /// hides that button); where it is offered it is the lime pill, and
  /// "Replay" becomes a small round button.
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
          Semantics(
            button: onOriginalTap != null,
            label: 'Your photo this reaction answers',
            // The picture's own label is left out, and the tap with it: say
            // the tap here so a screen reader can still open the photo.
            excludeSemantics: true,
            onTap: onOriginalTap,
            child: GestureDetector(
              key: const Key('reaction-original'),
              onTap: onOriginalTap,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(ReactiRadius.small.r),
                child: SizedBox(width: 32.w, height: 32.w, child: original),
              ),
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

  /// The actions under the circle, on one line: one lime pill for the best
  /// thing to do with this reaction, then small round buttons for the rest.
  ///
  /// The pill is "Watch together" where the reaction offers it; "Replay"
  /// then steps back to a round button. Otherwise the pill is "Replay". The
  /// line shrinks a little rather than wrap where the column is narrow (a
  /// group's reaction cluster).
  Widget _buildActions(BuildContext context) {
    final together = onWatchTogether;
    final replay = onReplay;
    final fullScreen = onFullScreen;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: outgoing ? Alignment.centerRight : Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8.w,
        children: [
          if (together != null)
            _MainAction(
              key: const Key('reaction-watch-together'),
              label: 'Watch together',
              onTap: together,
              icon: const _PairGlyph(),
            )
          else if (replay != null)
            _MainAction(
              key: const Key('reaction-replay'),
              label: 'Replay',
              onTap: replay,
              icon: Icon(
                Icons.replay_rounded,
                size: 18.sp,
                color: context.reacti.onBrandFill,
              ),
            ),
          if (together != null && replay != null)
            _QuietAction(
              key: const Key('reaction-replay'),
              tooltip: 'Replay',
              icon: Icons.replay_rounded,
              onTap: replay,
            ),
          if (fullScreen != null)
            _QuietAction(
              key: const Key('reaction-full-screen'),
              tooltip: 'Full screen',
              icon: Icons.open_in_full_rounded,
              onTap: fullScreen,
            ),
        ],
      ),
    );
  }
}

/// The one lime pill under a reaction: [icon], then [label].
class _MainAction extends StatelessWidget {
  const _MainAction({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
  });

  /// What the pill says.
  final String label;

  /// The small picture before the label.
  final Widget icon;

  /// Runs the action.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    return Material(
      color: reacti.brandFill,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 9.h),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 7.w,
            children: [
              icon,
              Text(
                label,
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
    );
  }
}

/// A small round button beside the pill. Its thin edge keeps it visible on
/// a white card (a group) as well as on the chat's own background.
class _QuietAction extends StatelessWidget {
  const _QuietAction({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onTap,
  });

  /// What a long press and a screen reader say.
  final String tooltip;

  /// The picture in the circle.
  final IconData icon;

  /// Runs the action.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    return Material(
      color: reacti.card,
      shape: CircleBorder(side: BorderSide(color: reacti.hairline)),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onTap,
        constraints: BoxConstraints.tightFor(width: 38.w, height: 38.w),
        padding: EdgeInsets.zero,
        icon: Icon(icon, size: 18.sp, color: reacti.iconPrimary),
      ),
    );
  }
}

/// The mark of "Watch together": a tall picture beside a round face, the
/// two things the screen it opens plays side by side.
class _PairGlyph extends StatelessWidget {
  const _PairGlyph();

  @override
  Widget build(BuildContext context) {
    final color = context.reacti.onBrandFill;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 2.sp,
      children: [
        Container(
          width: 8.sp,
          height: 13.sp,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2.5.sp),
          ),
        ),
        Container(
          width: 10.sp,
          height: 10.sp,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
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

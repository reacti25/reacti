import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../theme/app_theme.dart';
import '../../../../theme/reacti_scale.dart';

/// A media message and the reactions it collected, framed as one block.
///
/// Separates each media from its reactions in a group thread: a rounded card
/// on the theme's card grey, the [original] bubble on top and its reactions
/// beneath it, two to a row like the photos of a WhatsApp album, so three
/// faces take the height of two instead of three. [footer] is the
/// react-to-unlock strip shown while other members' reactions are still
/// withheld. Pure layout: the bubbles keep their own tap, long-press and
/// reaction wiring.
class GroupReactionCluster extends StatelessWidget {
  /// Creates the cluster frame.
  const GroupReactionCluster({
    super.key,
    required this.original,
    required this.reactions,
    this.footer,
  });

  /// The media message bubble that heads the cluster.
  final Widget original;

  /// Reaction bubbles answering [original], oldest-first.
  final List<Widget> reactions;

  /// The gap between two reactions in the grid, before `.w` scaling.
  static const double gap = 6;

  /// Optional strip under the reactions (the lock notice).
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    return Container(
      margin: EdgeInsets.only(bottom: 10.h),
      padding: EdgeInsets.fromLTRB(8.w, 8.h, 8.w, 10.h),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        // The card itself is the frame: no accent rail and no outline, so the
        // only lime in the cluster is what the bubbles draw.
        color: reacti.card,
        borderRadius: BorderRadius.circular(ReactiRadius.large.r),
        boxShadow: reacti.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          original,
          for (var i = 0; i < reactions.length; i += 2)
            _buildRow(
              reactions[i],
              i + 1 < reactions.length ? reactions[i + 1] : null,
            ),
          if (footer != null) footer!,
        ],
      ),
    );
  }

  /// One row of the grid: [left], and [right] beside it when there is one.
  /// A row with one reaction keeps it at half width, so every face in the
  /// card is the same size.
  Widget _buildRow(Widget left, Widget? right) {
    return Padding(
      padding: EdgeInsets.only(top: gap.h),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: gap.w,
        children: [
          Expanded(child: left),
          Expanded(child: right ?? const SizedBox.shrink()),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../theme/app_theme.dart';
import '../../../../theme/reacti_scale.dart';

/// A media message and the reactions it collected, framed as one block.
///
/// Separates each media from its reactions in a group thread: a rounded card
/// on the theme's card grey, the [original] bubble on top and every reaction
/// bubble indented beneath it. [footer] is the react-to-unlock strip shown
/// while other members' reactions are still withheld. Pure layout: the
/// bubbles keep their own tap, long-press and reaction wiring.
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
          for (final reaction in reactions)
            Padding(padding: EdgeInsets.only(left: 16.w), child: reaction),
          if (footer != null) footer!,
        ],
      ),
    );
  }
}

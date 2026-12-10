import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../theme/app_theme.dart';

/// One filter pill above the chat list (All, 1:1, Groups, Unseen).
///
/// Selected is the lime fill with black text; unselected is the card grey
/// with primary text. A positive [count] follows the label ("Unseen 3"), in
/// the label's colour when selected and in grey otherwise, so the lime stays
/// on the one pill that is active.
///
/// Example: `ChatFilterPill(label: 'Groups', selected: false, onTap: show)`.
class ChatFilterPill extends StatelessWidget {
  /// Creates a filter pill.
  const ChatFilterPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.count = 0,
  });

  /// The filter's name.
  final String label;

  /// Whether this is the active filter.
  final bool selected;

  /// Selects this filter.
  final VoidCallback onTap;

  /// A number shown after the label; zero or less shows none.
  final int count;

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    final ink = selected ? reacti.onBrandFill : reacti.textPrimary;
    final style = TextStyle(
      fontSize: 15.sp,
      // A clear weight step, so the state does not rest on the lime alone.
      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
      color: ink,
      height: 1,
    );
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? reacti.brandFill : reacti.card,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            height: 32.r,
            padding: EdgeInsets.symmetric(horizontal: 14.r),
            alignment: Alignment.center,
            // Two Texts, not one rich text, so `find.text('Unseen')` still
            // matches the label when a count follows it.
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label, style: style),
                if (count > 0) ...[
                  SizedBox(width: 6.r),
                  Text(
                    '$count',
                    style: style.copyWith(
                      color: selected ? ink : reacti.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../theme/app_theme.dart';

/// A compact, fully rounded text button for the trailing end of a list row.
///
/// Two looks, picked by constructor so a call site reads as what it is:
/// [PillButton.primary] is the lime "do it" action (Accept, Add friend,
/// Invite) with black text in both themes; [PillButton.quiet] is the grey
/// "not now" action (Decline, Cancel) that should never compete with it.
///
/// Example: `PillButton.primary(label: 'Accept', onPressed: accept)`.
class PillButton extends StatelessWidget {
  /// The lime action: `brandFill` with `onBrandFill` text.
  const PillButton.primary({
    super.key,
    required this.label,
    required this.onPressed,
  }) : _quiet = false;

  /// The grey secondary action: `surfaceVariant` with secondary text.
  const PillButton.quiet({
    super.key,
    required this.label,
    required this.onPressed,
  }) : _quiet = true;

  /// The button's text; also what tests and screen readers find it by.
  final String label;

  /// Called on tap. Null draws the button but ignores taps.
  final VoidCallback? onPressed;

  /// Which of the two looks this is; set only by the named constructors.
  final bool _quiet;

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    final fill = _quiet ? reacti.surfaceVariant : reacti.brandFill;
    final ink = _quiet ? reacti.textSecondary : reacti.onBrandFill;
    // The pill is drawn 34 high, but a tap anywhere in a 48-high band around
    // it counts, the minimum tap size for a finger. The outer detector is left
    // out of semantics so a screen reader sees one button, not two.
    return Semantics(
      button: true,
      child: GestureDetector(
        onTap: onPressed,
        behavior: HitTestBehavior.translucent,
        excludeFromSemantics: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: _buildPill(fill, ink),
          ),
        ),
      ),
    );
  }

  /// The visible pill in [fill] with its label in [ink].
  Widget _buildPill(Color fill, Color ink) {
    return Material(
      color: fill,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: Container(
          height: 34.r,
          padding: EdgeInsets.symmetric(horizontal: 14.r),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(
              fontSize: 14.sp,
              fontWeight: FontWeight.w600,
              color: ink,
              height: 1,
            ),
          ),
        ),
      ),
    );
  }
}

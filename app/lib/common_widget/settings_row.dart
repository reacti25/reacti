import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../theme/app_theme.dart';

/// One tappable row of a [SettingsGroup]: icon, title, current value,
/// chevron.
///
/// The icon is a plain grey glyph, no coloured tile: a screen keeps lime for
/// its one main action, and eight lime tiles made lime mean nothing (design
/// review 2026-12-20, item 7; this replaces the lime tiles of 2026-12-06).
/// [value] shows the row's current choice ("On", "System"), as iPhone
/// Settings does, so it can be read without opening the row. Pass either an
/// SVG asset path as [icon] or a Material [materialIcon].
class SettingsRow extends StatelessWidget {
  /// Creates a settings row; give exactly one of [icon] or [materialIcon].
  const SettingsRow({
    super.key,
    required this.title,
    required this.onTap,
    this.icon,
    this.materialIcon,
    this.value,
  }) : assert(
         icon != null || materialIcon != null,
         'Provide icon or materialIcon',
       );

  /// The row's label; also what tests and screen readers find it by.
  final String title;

  /// Called when the row is tapped.
  final VoidCallback onTap;

  /// Asset path of an SVG icon (used when [materialIcon] is null).
  final String? icon;

  /// A Material icon drawn instead of an SVG [icon].
  final IconData? materialIcon;

  /// The row's current choice, shown grey before the chevron; null for none.
  final String? value;

  /// The icon's box, before scaling: the title lines up across rows.
  static const double tileSize = 30;

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    final current = value;
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: BoxConstraints(minHeight: 52.r),
        padding: EdgeInsets.symmetric(horizontal: 14.w),
        child: Row(
          children: [
            SizedBox(
              width: tileSize.r,
              height: tileSize.r,
              child: Center(child: _icon(reacti.textSecondary)),
            ),
            SizedBox(width: 12.w),
            Expanded(
              child: Text(
                title,
                style: TextStyle(fontSize: 17.sp, color: reacti.textPrimary),
              ),
            ),
            if (current != null)
              Padding(
                padding: EdgeInsets.only(left: 8.w),
                child: Text(
                  current,
                  key: const Key('settings-row-value'),
                  style: TextStyle(
                    fontSize: 15.sp,
                    color: reacti.textSecondary,
                  ),
                ),
              ),
            Icon(
              Icons.chevron_right_rounded,
              color: reacti.textTertiary,
              size: 22.r,
            ),
          ],
        ),
      ),
    );
  }

  /// The tile's glyph in [color]: the Material icon, else the SVG.
  Widget _icon(Color color) {
    final material = materialIcon;
    if (material != null) return Icon(material, size: 22.r, color: color);
    return SvgPicture.asset(
      icon!,
      width: 20.r,
      height: 20.r,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    );
  }
}

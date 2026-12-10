import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../theme/app_theme.dart';

/// One tappable row of a [SettingsGroup]: icon tile, title, chevron.
///
/// The icon sits on a small rounded tile. Dark: a grey tile with a lime
/// glyph. Light: a lime tile with a black glyph, because lime as a line on
/// white is about 1.2:1 and vanishes, while lime as a fill with black on top
/// keeps the brand visible (Achia, 2026-12-06). Pass either an SVG asset
/// path as [icon] or a Material [materialIcon].
class SettingsRow extends StatelessWidget {
  /// Creates a settings row; give exactly one of [icon] or [materialIcon].
  const SettingsRow({
    super.key,
    required this.title,
    required this.onTap,
    this.icon,
    this.materialIcon,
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

  /// The icon tile's side, before scaling.
  static const double tileSize = 30;

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: BoxConstraints(minHeight: 52.r),
        padding: EdgeInsets.symmetric(horizontal: 14.w),
        child: Row(
          children: [
            Container(
              width: tileSize.r,
              height: tileSize.r,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isDark ? reacti.surfaceVariant : reacti.brandFill,
                borderRadius: BorderRadius.circular(8.r),
              ),
              child: _icon(isDark ? reacti.brandAccent : reacti.onBrandFill),
            ),
            SizedBox(width: 12.w),
            Expanded(
              child: Text(
                title,
                style: TextStyle(fontSize: 17.sp, color: reacti.textPrimary),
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
    if (material != null) return Icon(material, size: 18.r, color: color);
    return SvgPicture.asset(
      icon!,
      width: 18.r,
      height: 18.r,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    );
  }
}

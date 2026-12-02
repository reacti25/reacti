import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../theme/app_theme.dart';
import '../theme/reacti_scale.dart';
import 'settings_row.dart';

/// A titled block of settings rows on one rounded card, iOS Settings style.
///
/// The optional [title] sits above the card in small grey capitals; the
/// [children] (usually [SettingsRow]s) share the card, with a hairline
/// between neighbours that starts after the icon tile, so the rows read as
/// one group instead of a stack of separate cards.
///
/// Example:
/// ```dart
/// SettingsGroup(title: 'PRIVACY', children: [
///   SettingsRow(title: 'Read Receipts', materialIcon: Icons.done_all,
///       onTap: openReadReceipts),
/// ])
/// ```
class SettingsGroup extends StatelessWidget {
  /// Creates a settings group.
  const SettingsGroup({super.key, this.title, required this.children});

  /// The small capitals label above the card; null for none.
  final String? title;

  /// The rows on the card, top to bottom.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    final title = this.title;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null)
          Padding(
            padding: EdgeInsets.fromLTRB(4.w, 22.h, 4.w, 7.h),
            child: Text(
              title,
              style: TextStyle(
                fontSize: 13.sp,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.3,
                color: reacti.textSecondary,
              ),
            ),
          ),
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: reacti.card,
            borderRadius: BorderRadius.circular(ReactiRadius.medium.r),
            boxShadow: reacti.cardShadow,
          ),
          child: Column(
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    thickness: 1,
                    // Starts where the row text does: tile inset + tile + gap.
                    indent: (14 + SettingsRow.tileSize + 12).w,
                    color: reacti.hairline,
                  ),
                children[i],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

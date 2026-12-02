import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../theme/app_theme.dart';
import '../theme/reacti_scale.dart';
import 'avatar_circle.dart';

/// One person in a list: avatar, name, a grey second line, and an action.
///
/// The shared row of the Friends, Contacts and Requests lists in the visual
/// refresh: flat on the canvas (no card per row), a 52px [AvatarCircle]
/// (the photo, or the name's initial on its own colour), the name in
/// the 17 semibold list style, the handle in the 15 regular grey preview
/// style, and a hairline under the text that starts after the avatar, the way
/// iOS lists separate rows.
///
/// Example:
/// ```dart
/// PersonRow(
///   avatarUrl: friend.avatar,
///   name: friend.name ?? '',
///   handle: friend.username,
///   trailing: PillButton.primary(label: 'Accept', onPressed: accept),
/// )
/// ```
class PersonRow extends StatelessWidget {
  /// Creates a person row.
  const PersonRow({
    super.key,
    required this.name,
    this.avatarUrl,
    this.handle,
    this.trailing,
    this.onTap,
    this.showDivider = true,
  });

  /// Avatar diameter before `.r` scaling, from the refresh's list spec.
  static const double avatarSize = 52;

  /// The avatar photo's URL; null or empty shows the name's initial instead.
  final String? avatarUrl;

  /// The person's display name.
  final String name;

  /// The grey line under the name (username, phone number); hidden when null.
  final String? handle;

  /// The action at the row's end (a pill button or a menu), if any.
  final Widget? trailing;

  /// Called when the row itself is tapped; null makes the row inert.
  final VoidCallback? onTap;

  /// Whether to draw the hairline under the row; off for the last row.
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    final handle = this.handle;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.only(left: 16.w),
        child: Row(
          children: [
            AvatarCircle(size: avatarSize.r, url: avatarUrl, firstName: name),
            SizedBox(width: 12.w),
            Expanded(
              child: Container(
                constraints: BoxConstraints(minHeight: 68.r),
                padding: EdgeInsets.only(right: 12.w),
                decoration: BoxDecoration(
                  border:
                      showDivider
                          ? Border(bottom: BorderSide(color: reacti.hairline))
                          : null,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ReactiType.listName.copyWith(
                              color: reacti.textPrimary,
                            ),
                          ),
                          if (handle != null && handle.isNotEmpty)
                            Text(
                              handle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ReactiType.preview.copyWith(
                                color: reacti.textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (trailing != null) ...[SizedBox(width: 8.w), trailing!],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

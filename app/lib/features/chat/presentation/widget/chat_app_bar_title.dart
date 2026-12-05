import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../common_widget/custom_network_image.dart';
import '../../../../common_widget/group_avatar.dart';
import '../../../../constants/text_font_style.dart';
import '../../../../theme/app_theme.dart';

/// The conversation app-bar title: a circular avatar beside the chat name.
///
/// Used as the `AppBar.title` of both `InboxScreen` and `GroupInboxScreen`,
/// which carried a byte-identical inline copy. `GroupInboxScreen` still
/// wraps this in its own `GestureDetector` to open the group details, so
/// this widget stays purely presentational and carries no tap behaviour.
class ChatAppBarTitle extends StatelessWidget {
  /// Creates the app-bar title.
  ///
  /// [name] is the conversation/group name; [imageUrl] is the avatar URL.
  const ChatAppBarTitle({
    super.key,
    required this.name,
    required this.imageUrl,
    this.isGroup = false,
    this.onAvatarTap,
    this.subtitle,
  });

  /// Display name shown next to the avatar.
  final String name;

  /// Avatar image URL loaded into the leading circle.
  final String imageUrl;

  /// A small second line under the name: a group's member names, as WhatsApp
  /// shows them. Null or empty draws the name alone.
  final String? subtitle;

  /// Whether this is a group conversation — a group with no image shows the
  /// people-icon fallback (matching the chat list), rather than a blank circle.
  final bool isGroup;

  /// Optional tap handler for the avatar (e.g. enlarge the photo). When null
  /// the avatar is non-interactive, so the group screen's own wrapping tap
  /// (which opens group details) is preserved.
  final VoidCallback? onAvatarTap;

  @override
  Widget build(BuildContext context) {
    final avatar =
        isGroup
            ? GroupAvatar(url: imageUrl, size: 36.w)
            : ClipOval(
              child: CustomNetworkImage(
                width: 36.w,
                height: 36.h,
                urls: imageUrl,
              ),
            );
    return Row(
      spacing: 14.w,
      children: [
        onAvatarTap == null
            ? avatar
            : GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onAvatarTap,
              child: avatar,
            ),
        // Flexible: a long name or member line is cut with "…" instead of
        // running under the app bar's buttons.
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextFontStyle.headline16w500CFFFFFFPoppins.copyWith(
                  color: context.reacti.textPrimary,
                ),
              ),
              if (subtitle != null && subtitle!.isNotEmpty)
                Text(
                  subtitle!,
                  key: const Key('chat-title-subtitle'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.sp,
                    color: context.reacti.textSecondary,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The member line under a group's title: the other members' first names,
/// then "You", comma-separated ("Abi, Dana, You"), as WhatsApp lists them.
///
/// [members] is each member's user id and first name; [myId] is the signed-in
/// user. Members without a name are skipped. Returns null when there is
/// nobody to list, so the title shows the name alone.
String? groupMemberLine(
  Iterable<({int? id, String? firstName})> members, {
  required int? myId,
}) {
  final names = [
    for (final m in members)
      if (m.id != myId && (m.firstName?.trim().isNotEmpty ?? false))
        m.firstName!.trim(),
    if (members.any((m) => m.id == myId)) 'You',
  ];
  return names.isEmpty ? null : names.join(', ');
}

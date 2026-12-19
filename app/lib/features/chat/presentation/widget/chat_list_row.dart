import 'package:reacti_app/features/chat/logic/chat_list_logic.dart';
import 'package:flutter/material.dart';
import 'package:reacti_app/helpers/text_direction.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:reacti_app/common_widget/avatar_circle.dart';
import 'package:reacti_app/common_widget/count_badge.dart';
import 'package:reacti_app/common_widget/group_avatar.dart';
import 'package:reacti_app/features/chat/model/chat_list_response.dart';
import 'package:reacti_app/theme/app_theme.dart';
import 'package:reacti_app/theme/reacti_scale.dart';
import 'package:shimmer/shimmer.dart';
import 'package:reacti_app/features/chat/presentation/widget/day_pill.dart';

/// One conversation in the Chats list: avatar, name, time, preview and an
/// unread count.
///
/// A flat row on the canvas (no card) about 72 px tall, with a 52 px round
/// avatar and a hairline under the text column, the way iOS and WhatsApp
/// lists read. When [chat] has unseen items the name turns bold, the time
/// turns brand-lime and a lime [CountBadge] shows `unreadCount`, the number
/// the server already sends per conversation.
///
/// The row only draws; what a tap or long-press does stays with the screen.
class ChatListRow extends StatelessWidget {
  /// Creates a row for [chat].
  const ChatListRow({
    super.key,
    required this.chat,
    required this.onTap,
    this.onLongPress,
    this.typing,
  });

  /// "typing…" (or "Dana is typing…") in place of the last message while
  /// someone is writing here, as WhatsApp shows it; null otherwise.
  final String? typing;

  /// The conversation this row shows.
  final Chat chat;

  /// Opens the conversation.
  final VoidCallback onTap;

  /// Optional long-press action (delete for 1:1 chats); null disables it.
  final VoidCallback? onLongPress;

  /// Avatar diameter, before `.r` scaling.
  static const double avatarSize = 52;

  /// Minimum row height, before `.h` scaling. A minimum, not a fixed height,
  /// so large accessibility text grows the row instead of clipping it.
  static const double minHeight = 72;

  /// Shown when a conversation has no messages yet.
  static const String emptyPreview = 'Start Conversation...';

  @override
  Widget build(BuildContext context) {
    final unread = isUnread(chat);
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: EdgeInsetsDirectional.only(start: 16.w),
        child: Row(
          spacing: 12.w,
          children: [
            _ChatAvatar(chat: chat),
            Expanded(
              child: _RowText(chat: chat, unread: unread, typing: typing),
            ),
          ],
        ),
      ),
    );
  }
}

/// The round avatar: the group picture (or people icon) for groups; for a
/// 1:1 chat the person's photo, or their initials on a soft colour when they
/// have none.
class _ChatAvatar extends StatelessWidget {
  /// Creates the avatar for [chat].
  const _ChatAvatar({required this.chat});

  /// The conversation whose picture is shown.
  final Chat chat;

  @override
  Widget build(BuildContext context) {
    final size = ChatListRow.avatarSize.r;
    if (chat.type == "group") {
      return GroupAvatar(url: chat.avatar, size: size);
    }
    // The list only carries the full display name, so its first word gives
    // the first initial and its last word the second.
    final words = (chat.name ?? '').trim().split(RegExp(r'\s+'));
    return AvatarCircle(
      url: chat.avatar,
      firstName: words.first,
      lastName: words.length > 1 ? words.last : null,
      size: size,
    );
  }
}

/// The text column: name and time on top, preview and badge below, with a
/// hairline under it (the separator starts at the text, not the screen edge).
class _RowText extends StatelessWidget {
  /// Creates the text column for [chat]; [unread] switches on the emphasis.
  const _RowText({required this.chat, required this.unread, this.typing});

  /// Shown in the brand colour instead of the preview while set.
  final String? typing;

  /// The conversation whose name, time and preview are shown.
  final Chat chat;

  /// Whether the conversation has unseen items.
  final bool unread;

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    return Container(
      constraints: BoxConstraints(minHeight: ChatListRow.minHeight.h),
      padding: EdgeInsetsDirectional.only(end: 16.w, top: 8.h, bottom: 8.h),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: reacti.hairline, width: 0.5)),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 3.h,
        children: [
          Row(
            spacing: 8.w,
            children: [
              Expanded(
                child: Text(
                  chat.name ?? "",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ReactiType.listName.copyWith(
                    color: reacti.textPrimary,
                    fontWeight: unread ? FontWeight.w700 : FontWeight.w600,
                  ),
                ),
              ),
              Text(
                chat.lastMessageAt == null
                    ? chat.lastMessageTime ?? ""
                    : chatListTime(context, chat.lastMessageAt!),
                style: ReactiType.meta.copyWith(
                  // Unread time: lime on dark; bold black on light, where
                  // lime text would vanish and the lime count badge already
                  // carries the brand.
                  color:
                      !unread
                          ? reacti.textSecondary
                          : reacti.brightness == Brightness.dark
                          ? reacti.brandAccent
                          : reacti.textPrimary,
                  fontWeight: unread ? FontWeight.w700 : FontWeight.w400,
                ),
              ),
            ],
          ),
          Row(
            spacing: 6.w,
            children: [
              Expanded(
                child:
                    typing != null
                        ? Text(
                          typing!,
                          key: const Key('chat-row-typing'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ReactiType.preview.copyWith(
                            color: reacti.brandAccent,
                          ),
                        )
                        : Text(
                          chat.lastMessage ?? ChatListRow.emptyPreview,
                          // Hebrew reads right-to-left but the line stays on the
                          // left under the name, as WhatsApp keeps it.
                          textDirection: directionOfText(
                            chat.lastMessage ?? '',
                          ),
                          textAlign: TextAlign.left,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ReactiType.preview.copyWith(
                            // Unread previews read a step brighter, like the name.
                            color:
                                unread
                                    ? reacti.textPrimary
                                    : reacti.textSecondary,
                          ),
                        ),
              ),
              if (chat.muted)
                Icon(
                  Icons.volume_off_rounded,
                  key: const Key('chat-row-muted'),
                  size: 16.r,
                  color: reacti.textTertiary,
                ),
              CountBadge(
                key: const ValueKey('chat-row-unread-badge'),
                count: chat.unreadCount,
                muted: chat.muted,
              ),
              // Marked as unread with nothing new: WhatsApp's plain dot.
              if (chat.markedUnread && chat.unreadCount == 0)
                Container(
                  key: const Key('chat-row-marked-unread'),
                  width: 12.r,
                  height: 12.r,
                  decoration: BoxDecoration(
                    color: chat.muted ? reacti.textTertiary : reacti.brandFill,
                    shape: BoxShape.circle,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A shimmering placeholder with the same shape as [ChatListRow], shown while
/// the chat list loads so the rows do not jump when the data lands.
class ChatListRowSkeleton extends StatelessWidget {
  /// Creates one placeholder row.
  const ChatListRowSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    return Shimmer.fromColors(
      baseColor: reacti.surfaceVariant,
      highlightColor: reacti.outline,
      child: SizedBox(
        height: ChatListRow.minHeight.h,
        child: Padding(
          padding: EdgeInsetsDirectional.only(start: 16.w, end: 16.w),
          child: Row(
            spacing: 12.w,
            children: [
              _bar(reacti, ChatListRow.avatarSize.r, ChatListRow.avatarSize.r),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8.h,
                  children: [
                    _bar(reacti, 140.w, 16.h),
                    _bar(reacti, 200.w, 13.h),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// A fully rounded grey block of [width] x [height]: a circle when square
  /// (the avatar), a pill otherwise (a line of text).
  Widget _bar(ReactiColors reacti, double width, double height) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: reacti.surfaceVariant,
      borderRadius: BorderRadius.circular(ReactiRadius.pill),
    ),
  );
}

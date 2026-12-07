import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:reacti_app/theme/app_theme.dart';

/// The oldest of the [count] newest messages from others in [newestFirst]:
/// WhatsApp's "N unread messages" line goes above it. Null when there is
/// nothing unread or not enough loaded to reach it.
int? firstUnreadId<T>(
  List<T> newestFirst,
  int count, {
  required bool Function(T message) fromOthers,
  required int? Function(T message) idOf,
}) {
  if (count <= 0) return null;
  var seen = 0;
  for (final m in newestFirst) {
    if (!fromOthers(m)) continue;
    seen++;
    if (seen == count) return idOf(m);
  }
  return null;
}

/// "3 unread messages", shown once where the unread part starts when a
/// chat is opened, as in WhatsApp.
class UnreadDivider extends StatelessWidget {
  /// Creates the line for [count] unread messages.
  const UnreadDivider({super.key, required this.count});

  /// How many messages were unread when the chat opened.
  final int count;

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    return Container(
      key: const Key('unread-divider'),
      margin: EdgeInsets.symmetric(vertical: 8.h),
      padding: EdgeInsets.symmetric(vertical: 6.h),
      color: reacti.surfaceVariant,
      alignment: Alignment.center,
      child: Text(
        count == 1 ? '1 unread message' : '$count unread messages',
        style: TextStyle(
          fontSize: 12.sp,
          fontWeight: FontWeight.w600,
          color: reacti.textSecondary,
        ),
      ),
    );
  }
}

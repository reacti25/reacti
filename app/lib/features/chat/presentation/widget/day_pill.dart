import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../theme/app_theme.dart';
import '../../../../theme/reacti_scale.dart';

/// Short month names for [dayLabel]. The app is English-only, so a fixed
/// list avoids pulling in a date-formatting package for one label.
const List<String> _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// Weekday names for [dayLabel], Monday first like [DateTime.weekday].
const List<String> _weekdays = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', //
  'Friday', 'Saturday', 'Sunday',
];

/// How a calendar [day] reads on a pill, seen from [now], the way WhatsApp
/// names days: "Today", "Yesterday", the weekday name for the rest of the
/// past week, then "12 Nov" within this year and "12 Nov 2025" otherwise.
///
/// Both are compared as local dates, the way the reader's own calendar
/// counts days.
String dayLabel(DateTime day, {required DateTime now}) {
  final d = DateUtils.dateOnly(day.toLocal());
  final today = DateUtils.dateOnly(now.toLocal());
  final daysAgo = today.difference(d).inDays;
  if (daysAgo == 0) return 'Today';
  if (daysAgo == 1) return 'Yesterday';
  if (daysAgo > 1 && daysAgo < 7) return _weekdays[d.weekday - 1];
  final date = '${d.day} ${_months[d.month - 1]}';
  return d.year == today.year ? date : '$date ${d.year}';
}

/// The clock time a message sent at [sentAt] shows in its corner ("13:05" or
/// "1:05 PM", following the phone's 12 or 24 hour setting), as WhatsApp does,
/// instead of a "53 minutes ago" that goes stale while the chat is open.
///
/// [fallback] is shown for a message that carries no send time (one still
/// being sent, or one from a server that does not send times).
String clockTime(
  BuildContext context,
  DateTime? sentAt, {
  String fallback = '',
}) {
  if (sentAt == null) return fallback;
  return TimeOfDay.fromDateTime(sentAt.toLocal()).format(context);
}

/// The time a chat shows in the Chats list for its last message at [at],
/// as WhatsApp does: the clock time today ([clockTime]), then the day's
/// name as the pills write it ([dayLabel]: "Yesterday", "Friday", "12 Nov").
String chatListTime(BuildContext context, DateTime at, {DateTime? now}) {
  final label = dayLabel(at, now: now ?? DateTime.now());
  return label == 'Today' ? clockTime(context, at) : label;
}

/// The label of the pill to draw above a message sent at [current], or null
/// when it needs none.
///
/// A pill opens every new day: it is drawn when the message before it in the
/// thread ([older]) was sent on another local day, and above the oldest
/// loaded message (no [older]). A message without a send time gets none, so
/// a thread from a server that does not send times simply has no pills.
String? dayPillLabel({
  required DateTime? current,
  required DateTime? older,
  DateTime? now,
}) {
  if (current == null) return null;
  if (older != null &&
      DateUtils.isSameDay(current.toLocal(), older.toLocal())) {
    return null;
  }
  return dayLabel(current, now: now ?? DateTime.now());
}

/// [bubble] with a [DayPill] above it when it is the first message of its
/// day (see [dayPillLabel]), and [under] (the "N unread messages" line)
/// between the pill and the bubble; otherwise [bubble] itself, untouched.
///
/// The unread line goes under the day's name, as in WhatsApp: "Today" names
/// the day, then the line marks where the unread part of it starts.
Widget withDayPill(
  Widget bubble, {
  required DateTime? current,
  required DateTime? older,
  Widget? under,
}) {
  final label = dayPillLabel(current: current, older: older);
  if (label == null && under == null) return bubble;
  return Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (label != null) Center(child: DayPill(label: label)),
      if (under != null) under,
      bubble,
    ],
  );
}

/// The small centred capsule that names a day between messages ("Today",
/// "Yesterday", "12 Nov"), as chat apps do, so a long thread can be read by
/// day instead of by the "3 days ago" on each bubble.
class DayPill extends StatelessWidget {
  /// Creates a pill showing [label].
  const DayPill({super.key, required this.label});

  /// The day's name.
  final String label;

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    return Container(
      key: const Key('day-pill'),
      margin: EdgeInsets.only(top: 6.h, bottom: 12.h),
      padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 4.h),
      decoration: BoxDecoration(
        color: reacti.card,
        borderRadius: BorderRadius.circular(ReactiRadius.pill),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12.sp,
          fontWeight: FontWeight.w500,
          color: reacti.textSecondary,
        ),
      ),
    );
  }
}

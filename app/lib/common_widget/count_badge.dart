import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:reacti_app/theme/app_theme.dart';
import 'package:reacti_app/theme/reacti_scale.dart';

/// A lime pill holding a count, e.g. unread messages or pending requests.
///
/// Draws `brandFill` with `onBrandFill` text in both themes. Renders nothing
/// when [count] is zero or less, so callers can place it unconditionally.
/// Counts above 99 read "99+" so the pill never grows past three characters.
///
/// Example: `CountBadge(count: chat.unreadCount)`.
class CountBadge extends StatelessWidget {
  /// Creates a badge for [count]; [borderColor] draws a 2px ring around it.
  const CountBadge({
    super.key,
    required this.count,
    this.borderColor,
    this.muted = false,
  });

  /// Grey instead of lime, for a muted chat (as WhatsApp greys it).
  final bool muted;

  /// The number to show; zero or less hides the badge.
  final int count;

  /// Optional ring colour, used when the badge overlaps an icon so it reads
  /// as cut out of the surface behind it (the nav bar). Null means no ring.
  final Color? borderColor;

  /// The text shown for [count]: the number itself, capped at "99+".
  static String label(int count) => count > 99 ? '99+' : '$count';

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    final reacti = context.reacti;
    final ring = borderColor;
    return Container(
      constraints: BoxConstraints(minWidth: 20.r, minHeight: 20.r),
      padding: EdgeInsets.symmetric(horizontal: 6.r),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: muted ? reacti.textTertiary : reacti.brandFill,
        borderRadius: BorderRadius.circular(ReactiRadius.pill),
        border: ring == null ? null : Border.all(color: ring, width: 2),
      ),
      child: Text(
        label(count),
        style: ReactiType.badge.copyWith(
          color: muted ? reacti.chatBackground : reacti.onBrandFill,
        ),
      ),
    );
  }
}

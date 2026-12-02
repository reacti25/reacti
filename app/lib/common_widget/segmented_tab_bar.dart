import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../theme/app_theme.dart';

/// An iOS-style segmented control drawn over a [TabBar].
///
/// A grey track with a raised thumb under the selected segment, the label
/// bright on the thumb and grey elsewhere. It stays a [TabBar] underneath so
/// it keeps swiping in step with its [TabBarView] and works with either an
/// explicit [controller] or a surrounding [DefaultTabController].
///
/// Example: `SegmentedTabBar(controller: tabs, labels: ['Friends', 'Contacts'])`.
class SegmentedTabBar extends StatelessWidget {
  /// Creates a segmented control with one segment per entry of [labels].
  const SegmentedTabBar({super.key, required this.labels, this.controller});

  /// The segment titles, in order.
  final List<String> labels;

  /// The tab controller; null uses the nearest [DefaultTabController].
  final TabController? controller;

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    // Dark lifts the thumb one grey step above a card-grey track; light does
    // the reverse (a white thumb on a sunken track), as iOS does.
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final track = isDark ? reacti.card : reacti.surfaceVariant;
    final thumb = isDark ? reacti.outline : reacti.card;
    return Container(
      height: 36.r,
      padding: EdgeInsets.all(3.r),
      decoration: BoxDecoration(
        color: track,
        borderRadius: BorderRadius.circular(10.r),
      ),
      child: TabBar(
        controller: controller,
        indicator: BoxDecoration(
          color: thumb,
          borderRadius: BorderRadius.circular(8.r),
          boxShadow: reacti.cardShadow,
        ),
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: Colors.transparent,
        labelPadding: EdgeInsets.zero,
        labelColor: reacti.textPrimary,
        unselectedLabelColor: reacti.textSecondary,
        labelStyle: TextStyle(fontSize: 14.sp, fontWeight: FontWeight.w600),
        unselectedLabelStyle: TextStyle(
          fontSize: 14.sp,
          fontWeight: FontWeight.w500,
        ),
        tabs: [for (final label in labels) Tab(text: label, height: 30.r)],
      ),
    );
  }
}

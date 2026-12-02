import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:reacti_app/theme/app_theme.dart';
import 'package:reacti_app/theme/reacti_scale.dart';

/// The bottom navigation bar of the refresh: a rounded, slightly translucent
/// pill that floats above the content with a blur behind it.
///
/// Lays [children] (the tab items) out in a row inside a `card`-coloured
/// pill at 85% opacity over a backdrop blur, inset 16 from the sides and
/// lifted off the bottom safe area. Meant for `Scaffold.bottomNavigationBar`
/// with `extendBody: true`, so content can scroll under it and show through
/// the blur.
class FloatingNavBar extends StatelessWidget {
  /// Creates the bar around [children], usually one [Expanded] per tab.
  const FloatingNavBar({super.key, required this.children});

  /// The tab items, laid out left to right (mirrored in RTL).
  final List<Widget> children;

  /// Minimum bar height, before `.h` scaling; grows with large text.
  static const double minHeight = 64;

  /// How opaque the bar's `card` fill is: enough to read the labels over any
  /// content, translucent enough that the blur reads as glass.
  static const double fillOpacity = 0.85;

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final shape = BorderRadius.circular(ReactiRadius.pill);
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16.w, 0, 16.w, 8.h),
        child: DecoratedBox(
          // The shadow sits outside the clip, or the blur clip would cut it.
          decoration: BoxDecoration(
            borderRadius: shape,
            boxShadow: isDark ? _darkShadow : reacti.cardShadow,
          ),
          child: ClipRRect(
            borderRadius: shape,
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: Container(
                key: const ValueKey('floating-nav-bar-fill'),
                constraints: BoxConstraints(minHeight: minHeight.h),
                padding: EdgeInsets.all(6.r),
                decoration: BoxDecoration(
                  color: reacti.card.withValues(alpha: fillOpacity),
                  borderRadius: shape,
                  // A faint rim separates the bar from dark content behind it.
                  border: Border.all(
                    color:
                        isDark
                            ? Colors.white.withValues(alpha: 0.09)
                            : reacti.hairline,
                  ),
                ),
                // Tab items use InkWell, which needs a Material to draw on.
                child: Material(
                  type: MaterialType.transparency,
                  child: Row(spacing: 4.w, children: children),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// A deep shadow that lifts the bar off black content in dark mode.
  static const List<BoxShadow> _darkShadow = [
    BoxShadow(color: Color(0x8C000000), blurRadius: 30, offset: Offset(0, 10)),
  ];
}

/// The shared corner-radius and type scales of the visual refresh.
///
/// Colour lives in `ReactiColors` (`app_theme.dart`); this file holds the two
/// other scales every screen should draw from, so a new widget picks a step
/// instead of inventing a size. Screens move onto these as they are
/// refreshed; older screens keep their own values until then.
library;

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

/// Corner radii, in logical pixels before `.r` scaling.
///
/// Four steps plus a pill, matching the mockups: small for tiny chips and
/// thumbnails, medium for cards and inputs, large for chat bubbles, extra
/// large for sheets and the floating nav bar.
///
/// Example: `BorderRadius.circular(ReactiRadius.medium.r)`.
abstract final class ReactiRadius {
  /// 6: thumbnails, small tags.
  static const double small = 6;

  /// 12: cards, inputs, list tiles that need a shape.
  static const double medium = 12;

  /// 18: chat bubbles.
  static const double large = 18;

  /// 24: bottom sheets, dialogs.
  static const double extraLarge = 24;

  /// Fully rounded ends (badges, chips, the nav bar). Any value at least half
  /// the shape's height gives a stadium; 999 is simply "big enough".
  static const double pill = 999;
}

/// The type scale, as colourless [TextStyle]s sized with `.sp`.
///
/// Callers add colour (from `context.reacti`) with `copyWith`. No style sets a
/// `fontFamily`: the app uses the platform system font on purpose (SF Pro on
/// iOS, Roboto on Android). Getters rather than constants because `.sp`
/// needs `ScreenUtil` to be initialised first.
///
/// Example: `ReactiType.listName.copyWith(color: context.reacti.textPrimary)`.
abstract final class ReactiType {
  /// 16 regular: chat message text.
  static TextStyle get chatBody =>
      TextStyle(fontSize: 16.sp, fontWeight: FontWeight.w400, height: 1.3);

  /// 17 semibold: a person's or group's name in a list row.
  static TextStyle get listName =>
      TextStyle(fontSize: 17.sp, fontWeight: FontWeight.w600);

  /// 15 regular: the one-line preview under a list name.
  static TextStyle get preview =>
      TextStyle(fontSize: 15.sp, fontWeight: FontWeight.w400);

  /// 13 regular: timestamps and other small metadata.
  static TextStyle get meta =>
      TextStyle(fontSize: 13.sp, fontWeight: FontWeight.w400);

  /// 12 bold: the number inside a count badge.
  static TextStyle get badge =>
      TextStyle(fontSize: 12.sp, fontWeight: FontWeight.w700, height: 1);

  /// 11 semibold: bottom-navigation tab labels.
  static TextStyle get tabLabel =>
      TextStyle(fontSize: 11.sp, fontWeight: FontWeight.w600);
}

import 'package:reacti_app/gen/colors.gen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

/// Namespace of reusable [TextStyle] presets for the app's typography.
///
/// Each constant is named by its size, weight, and colour so screens share
/// consistent text styling instead of redefining [TextStyle]s inline. Sizes
/// use `flutter_screenutil`'s `.sp` for responsive scaling.
///
/// No preset sets a `fontFamily`: the app renders the platform system font
/// (SF Pro on iOS, Roboto on Android) on purpose. The `Poppins` suffix in the
/// names is historical; these presets used to point at a Poppins file path
/// that never resolved, so the system font was already what users saw.
class TextFontStyle {
  /// Private constructor — this class is never instantiated.
  TextFontStyle._();

  /// 32sp, weight 600, colour `#242424`.
  static final headline32w600C242424Poppins = TextStyle(
    color: AppColors.c242424,
    fontSize: 32.sp,
    fontWeight: FontWeight.w600,
  );

  /// 18sp, weight 400, colour `#FFFFFF`.
  static final headline18w400CFFFFFFPoppins = TextStyle(
    color: AppColors.cFFFFFF,
    fontSize: 18.sp,
    fontWeight: FontWeight.w400,
  );

  /// 10sp, weight 400, colour `#F7F7F7`.
  static final headline10w400CF7F7F7Poppins = TextStyle(
    color: AppColors.cF7F7F7,
    fontSize: 10.sp,
    fontWeight: FontWeight.w400,
  );

  /// 16sp, weight 500, colour `#F7F7F7`.
  static final headline16w500CF7F7F7Poppins = TextStyle(
    color: AppColors.cF7F7F7,
    fontSize: 16.sp,
    fontWeight: FontWeight.w500,
  );

  /// 12sp, weight 400, colour `#DDDDDD`.
  static final headline12w400CDDDDDDPoppins = TextStyle(
    color: AppColors.cDDDDDD,
    fontSize: 12.sp,
    fontWeight: FontWeight.w400,
  );

  /// 14sp, weight 600, colour `#333333`.
  static final headline14w600C333333Poppins = TextStyle(
    color: AppColors.c333333,
    fontSize: 14.sp,
    fontWeight: FontWeight.w600,
  );

  /// 14sp, weight 400, colour `#666666` — used for hint text.
  static final headline14w400C666666Poppins = TextStyle(
    // for hint text
    color: AppColors.c666666,
    fontSize: 14.sp,
    fontWeight: FontWeight.w400,
  );

  /// 14sp, weight 400, colour `#CCCCCC`.
  static final headline14w400CCCCCCCPoppins = TextStyle(
    color: AppColors.cCCCCCC,
    fontSize: 14.sp,
    fontWeight: FontWeight.w400,
  );

  /// 12sp, weight 400, colour `#FFFFFF`.
  static final headline12w400CFFFFFFPoppins = TextStyle(
    color: AppColors.cFFFFFF,
    fontSize: 12.sp,
    fontWeight: FontWeight.w400,
  );

  /// 16sp, weight 500, colour `#FFFFFF`.
  static final headline16w500CFFFFFFPoppins = TextStyle(
    color: AppColors.cFFFFFF,
    fontSize: 16.sp,
    fontWeight: FontWeight.w500,
  );

  /// 14sp, weight 500, colour `#FFFFFF`.
  static final headline14w500CFFFFFFPoppins = TextStyle(
    color: AppColors.cFFFFFF,
    fontSize: 14.sp,
    fontWeight: FontWeight.w500,
  );

  /// 16sp, weight 400, colour `#FFFFFF` — used for login/password titles.
  static final headline16w400CFFFFFFPoppins = TextStyle(
    //Login/Password title
    color: AppColors.cFFFFFF,
    fontSize: 16.sp,
    fontWeight: FontWeight.w400,
  );

  /// 16sp, weight 400, colour `#CCCCCC` — used for login/password titles.
  static final headline16w400CCCCCCCPoppins = TextStyle(
    //Login/Password title
    color: AppColors.cCCCCCC,
    fontSize: 16.sp,
    fontWeight: FontWeight.w400,
  );

  /// 12sp, weight 600, colour `#DCFC53` (brand).
  static final headline12w600CDCFC53Poppins = TextStyle(
    color: AppColors.cDCFC53,
    fontSize: 12.sp,
    fontWeight: FontWeight.w600,
  );

  /// 12sp, weight 400, colour `#DCFC53` (brand).
  static final headline12w400CDCFC53Poppins = TextStyle(
    color: AppColors.cDCFC53,
    fontSize: 12.sp,
    fontWeight: FontWeight.w400,
  );

  /// 20sp, weight 600, colour `#FFFFFF`.
  static final headline20w600CFFFFFFPoppins = TextStyle(
    color: AppColors.cFFFFFF,
    fontSize: 20.sp,
    fontWeight: FontWeight.w600,
  );

  /// 16sp, weight 500, colour `#333333` — used for login/password titles.
  static final headline16w500C333333Poppins = TextStyle(
    //Login/Password title
    color: AppColors.c333333,
    fontSize: 16.sp,
    fontWeight: FontWeight.w500,
  );
}

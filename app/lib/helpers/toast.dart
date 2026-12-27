import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:get/get.dart';

import '../theme/app_theme.dart';
import '../theme/reacti_scale.dart';

/// Static utility for the app's short pop-up messages, via GetX.
///
/// One look for every message: a small dark capsule at the top of the screen
/// with an icon and a single sentence. No "Warning!" or "Successful!" title:
/// the icon says which kind it is (a red mark for a problem, a lime tick for
/// success) and the sentence says the rest. The capsule is dark in both light
/// and dark mode, like the system's own banners, so the text always reads.
final class ToastUtil {
  /// Private constructor: this class is a static-only utility.
  ToastUtil._();

  /// The capsule's fill, the same grey as raised surfaces in dark mode.
  static const Color _surface = Color(0xFF2C2C2E);

  /// The red of the problem icon, light enough to read on [_surface].
  static const Color _errorInk = Color(0xFFFF6B6B);

  /// Shows [message] as a problem (validation and request failures).
  static void showErrorMessage(String message) =>
      _show(message, Icons.error_outline_rounded, _errorInk);

  /// Shows [message] as a confirmation that an action completed.
  static void showSuccessMessage(String message) =>
      _show(message, Icons.check_circle_rounded, ReactiColors.dark.brandFill);

  /// The sentence asked for last, so the same one is not queued twice.
  static String? _lastMessage;

  /// Shows the capsule with [message], led by [icon] in [iconColor].
  static void _show(String message, IconData icon, Color iconColor) {
    // Capsules queue up and play one after another. A request failing again
    // and again would replay its sentence for a long time, on every screen.
    if (Get.isSnackbarOpen && message == _lastMessage) return;
    _lastMessage = message;
    Get.rawSnackbar(
      messageText: Text(
        message,
        style: TextStyle(
          fontSize: 14.sp,
          fontWeight: FontWeight.w500,
          color: Colors.white,
        ),
      ),
      icon: Icon(icon, color: iconColor, size: 22.sp),
      shouldIconPulse: false,
      backgroundColor: _surface,
      borderRadius: ReactiRadius.large.r,
      margin: EdgeInsets.symmetric(horizontal: 16.w, vertical: 8.h),
      padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 12.h),
      snackPosition: SnackPosition.TOP,
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../constants/text_font_style.dart';
import '../../../../theme/app_theme.dart';

/// The notice shown in `InboxScreen` in place of the composer when messages
/// cannot be sent: the peer has blocked the current user (the default
/// [message]), or the two are no longer friends.
///
/// Purely presentational.
class InboxBlockedNotice extends StatelessWidget {
  /// Creates the notice; [message] says why nothing can be sent.
  const InboxBlockedNotice({
    super.key,
    this.message = "You can't send messages here. This person has blocked you.",
  });

  /// Why the composer is gone.
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: EdgeInsets.symmetric(horizontal: 20.w),
      padding: EdgeInsets.symmetric(vertical: 12.h, horizontal: 14.w),
      width: double.maxFinite,
      decoration: BoxDecoration(
        border: Border.all(color: context.reacti.outline),
        borderRadius: BorderRadius.circular(44.r),
      ),
      child: Text(
        message,
        style: TextFontStyle.headline14w500CFFFFFFPoppins.copyWith(
          fontWeight: FontWeight.w300,
          color: context.reacti.textSecondary,
          fontSize: 12.sp,
        ),
        textAlign: TextAlign.center,
      ),
    );
  }
}

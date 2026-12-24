import 'dart:async';

import 'package:reacti_app/helpers/helpers_method.dart';
import 'package:reacti_app/helpers/loading_helper.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/svg.dart';
import 'package:pinput/pinput.dart';

import '../../../../common_widget/custom_button.dart';
import '../../../../constants/app_constants.dart';
import '../../../../constants/text_font_style.dart';
import '../../../../gen/assets.gen.dart';
import '../../../../theme/app_theme.dart';
import '../../../../helpers/all_routes.dart';
import '../../../../helpers/di.dart';
import '../../../../helpers/navigation_service.dart';
import '../../../../helpers/ui_helpers.dart';
import '../../../../networks/api_access.dart';
import '../../data/resend_signup_code_api.dart';
import '../../logic/signup_username.dart';

/// OTP-confirmation step that completes account registration.
///
/// Renders a 4-digit input for the code emailed after signup. Typing the
/// fourth digit, or tapping "Continue", calls [verifySignupOtpRx] and, on
/// success, opens the "Your @name" screen (or, on a server without the free
/// first pick, replaces the stack with the main navigation screen). A new
/// code can be asked for once [resendWait] has passed.
class SignupVerifyOtpScreen extends StatefulWidget {
  /// Email of the account being verified; the OTP was sent to this address.
  final String email;

  /// The data source a new code is asked through; tests pass a fake.
  final ResendSignupCodeApi resendApi;

  /// How long "Resend code" stays off after the screen opens and after each
  /// resend, so the first email has time to arrive.
  static const Duration resendWait = Duration(seconds: 30);

  /// Creates the signup OTP-verification screen for the given [email].
  const SignupVerifyOtpScreen({
    super.key,
    required this.email,
    this.resendApi = const ResendSignupCodeApi(),
  });

  @override
  State<SignupVerifyOtpScreen> createState() => _SignupVerifyOtpScreenState();
}

/// Mutable state for [SignupVerifyOtpScreen]; owns the OTP controller and key.
class _SignupVerifyOtpScreenState extends State<SignupVerifyOtpScreen> {
  /// Controller for the OTP pin input.
  final _otpController = TextEditingController();

  /// Key used to validate the OTP [Form].
  final _formKey = GlobalKey<FormState>();

  /// Seconds left before "Resend code" can be tapped; 0 when it can.
  int _resendIn = SignupVerifyOtpScreen.resendWait.inSeconds;

  /// Ticks [_resendIn] down once a second; null when it is not counting.
  Timer? _resendTimer;

  /// What the last resend led to, shown under the button; null before one.
  String? _resendNote;

  @override
  void initState() {
    super.initState();
    _startResendWait();
  }

  /// Disposes the OTP controller and stops the countdown.
  @override
  void dispose() {
    _resendTimer?.cancel();
    _otpController.dispose();
    super.dispose();
  }

  /// Starts (or restarts) the wait before a new code can be asked for.
  void _startResendWait() {
    _resendTimer?.cancel();
    _resendIn = SignupVerifyOtpScreen.resendWait.inSeconds;
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return timer.cancel();
      setState(() => _resendIn--);
      if (_resendIn <= 0) timer.cancel();
    });
  }

  /// Asks for a new code, clears the old digits and says what happened.
  Future<void> _resend() async {
    _otpController.clear();
    setState(_startResendWait);
    final sent = await widget.resendApi.resend(widget.email);
    if (!mounted) return;
    setState(
      () =>
          _resendNote =
              sent
                  ? 'We sent you a new code.'
                  : "Couldn't send a new code. Go back and sign up again.",
    );
  }

  /// Checks the typed code with the server and enters the app on success.
  void _verify() {
    if (!_formKey.currentState!.validate()) return;
    verifySignupOtpRx
        .verifySignupOtp(otp: _otpController.text.trim(), email: widget.email)
        .waitingForSuccess()
        .then((success) {
          if (success) {
            // Mark this as a fresh sign-up so the first entry to
            // the app offers the one-time appearance picker.
            appData.write(kKeyJustSignedUp, true);
            _leave();
          }
        });
  }

  /// Moves on after a good code: to the "Your @name" screen when the server
  /// offers the free first pick, else straight into the app (older server).
  void _leave() {
    final name = usernameToOffer(verifySignupOtpRx.dataFetcher.valueOrNull);
    if (name == null) {
      NavigationService.navigateToReplacementUntil(Routes.navigationScreen);
      return;
    }
    NavigationService.navigateToWithArgs(Routes.signupUsernameRoute, {
      'suggested': name,
    });
  }

  /// Builds the OTP form and the "Continue" submit button.
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // backgroundColor: AppColors.scaffoldColor,
      appBar: AppBar(
        title: Text(
          "Enter the code",
          style: TextFontStyle.headline16w500CF7F7F7Poppins.copyWith(
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: 20.w),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              UIHelper.verticalSpace(24.h),
              SvgPicture.asset(
                Theme.of(context).brightness == Brightness.light
                    ? Assets.icons.appLogoLight
                    : Assets.icons.appLogo,
                height: 120.h,
              ),
              UIHelper.verticalSpace(36.h),
              Align(
                alignment: Alignment.center,
                child: Text(
                  "Verification Code",
                  style: TextFontStyle.headline16w400CFFFFFFPoppins.copyWith(
                    color: context.reacti.textPrimary,
                  ),
                ),
              ),
              UIHelper.verticalSpace(8.h),
              // FUTURE: when paid SMS/WhatsApp OTP channels are added, this line
              // becomes a channel picker (Email vs SMS vs WhatsApp). Email is
              // the free default and only channel today.
              Text(
                "We emailed a 4-digit code to ${maskEmail(widget.email)}",
                textAlign: TextAlign.center,
                style: TextFontStyle.headline14w400C666666Poppins.copyWith(
                  color: context.reacti.textSecondary,
                ),
              ),
              UIHelper.verticalSpace(16.h),
              _otpFieldWidget(),
              UIHelper.verticalSpace(24.h),
              CustomButton(onTap: _verify, btnName: 'Continue'),
              UIHelper.verticalSpace(12.h),
              TextButton(
                key: const Key('resend-code'),
                onPressed: _resendIn > 0 ? null : _resend,
                child: Text(
                  _resendIn > 0 ? 'Resend code in $_resendIn s' : 'Resend code',
                ),
              ),
              if (_resendNote != null)
                Text(
                  _resendNote!,
                  key: const Key('resend-note'),
                  textAlign: TextAlign.center,
                  style: TextFontStyle.headline14w400C666666Poppins.copyWith(
                    color: context.reacti.textSecondary,
                  ),
                ),
              UIHelper.verticalSpace(24.h),
              UIHelper.verticalSpace(100.h),
            ],
          ),
        ),
      ),
    );
  }

  /// Builds the 4-digit [Pinput] OTP field, validated as non-empty.
  Widget _otpFieldWidget() {
    return Pinput(
      controller: _otpController,
      length: 4,
      validator: (value) {
        if (value == null || value.isEmpty) {
          return "Enter the 4-digit code";
        }
        return null;
      },
      defaultPinTheme: PinTheme(
        width: 50.w,
        height: 45.h,
        margin: EdgeInsets.symmetric(horizontal: 8.w),
        textStyle: TextFontStyle.headline16w400CFFFFFFPoppins.copyWith(
          color: context.reacti.textPrimary,
        ),
        decoration: BoxDecoration(
          // Light: a white cell with a clear outline so the empty boxes read
          // on the canvas. Dark: transparent + hairline (unchanged).
          color:
              Theme.of(context).brightness == Brightness.dark
                  ? Colors.transparent
                  : context.reacti.card,
          borderRadius: BorderRadius.circular(6.r),
          border: Border.all(
            width: 1.w,
            color:
                Theme.of(context).brightness == Brightness.dark
                    ? context.reacti.hairline
                    : context.reacti.outline,
          ),
        ),
      ),
      submittedPinTheme: PinTheme(
        width: 50.w,
        height: 45.h,
        margin: EdgeInsets.symmetric(horizontal: 8.w),
        textStyle: TextFontStyle.headline16w400CFFFFFFPoppins.copyWith(
          color: context.reacti.brandAccent, // change text color if you want
        ),
        decoration: BoxDecoration(
          color:
              Theme.of(context).brightness == Brightness.dark
                  ? Colors
                      .transparent // color for filled cells
                  : context.reacti.card,
          borderRadius: BorderRadius.circular(6.r),
          border: Border.all(width: 1.w, color: context.reacti.brandAccent),
        ),
      ),

      //
      // The fourth digit is the last thing to type: continue without a tap.
      onCompleted: (_) => _verify(),
    );
  }
}

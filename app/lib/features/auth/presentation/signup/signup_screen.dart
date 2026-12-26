import 'package:reacti_app/common_widget/password_visibility_toggle.dart';
import 'package:reacti_app/common_widget/custom_button.dart';
import 'package:reacti_app/common_widget/custom_form_field.dart';
import 'package:reacti_app/constants/text_font_style.dart';
import 'package:reacti_app/gen/assets.gen.dart';
import 'package:reacti_app/theme/app_theme.dart';
import 'package:reacti_app/helpers/all_routes.dart';
import 'package:reacti_app/helpers/helpers_method.dart';
import 'package:reacti_app/helpers/loading_helper.dart';
import 'package:reacti_app/helpers/navigation_service.dart';
import 'package:reacti_app/helpers/toast.dart';
import 'package:reacti_app/helpers/ui_helpers.dart';
import 'package:reacti_app/provider/auth_provider.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/svg.dart';
import 'package:provider/provider.dart';

import '../widget/date_of_birth_field.dart';
import '../widget/social_sign_in_buttons.dart';
import '../widget/terms_row.dart';
import '../../../../analytics/analytics_locator.dart';
import '../../../../analytics/events.dart';
import '../../../../helpers/signup_device_id.dart';
import '../../../../networks/api_access.dart';

/// Account-registration screen of the auth flow.
///
/// Renders a short form collecting first/last name, email, date of birth and
/// one password, plus a terms-and-conditions checkbox. On a valid submission
/// it calls [signupRx] and, on success, routes to the signup OTP-verification
/// screen, passing the entered email as an argument.
class SignupScreen extends StatefulWidget {
  /// Creates the signup screen.
  const SignupScreen({super.key});

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

/// Mutable state for [SignupScreen]; owns the form controllers and key.
class _SignupScreenState extends State<SignupScreen> {
  /// Controller for the first-name input field.
  final _fNameController = TextEditingController();

  /// Controller for the last-name input field.
  final _lNameController = TextEditingController();

  /// Controller for the email input field.
  final _emailController = TextEditingController();

  /// Controller for the password input field.
  final _passController = TextEditingController();

  /// The birthdate chosen in the picker, or null until one is picked.
  DateTime? _dob;

  /// The first rule that failed in the current validation pass, for the
  /// `signup_form_blocked` event. Fields validate top to bottom, so this is
  /// the topmost problem the user sees.
  String? _blockedBy;

  /// Key used to validate the signup [Form].
  final _formKey = GlobalKey<FormState>();

  /// Disposes the text controllers to release their resources.
  @override
  void dispose() {
    _fNameController.dispose();
    _lNameController.dispose();
    _emailController.dispose();
    _passController.dispose();
    super.dispose();
  }

  /// Builds the scrollable registration form wrapped in an [AuthProvider]
  /// consumer.
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          "Registration",
          style: TextFontStyle.headline20w600CFFFFFFPoppins.copyWith(
            color: context.reacti.textPrimary,
          ),
        ),
      ),
      body: SingleChildScrollView(
        physics: BouncingScrollPhysics(),
        padding: EdgeInsets.symmetric(horizontal: 20.w),
        child: Consumer<AuthProvider>(
          builder: (context, provider, child) {
            return Form(
              key: _formKey,
              child: Column(
                children: [
                  UIHelper.verticalSpace(24.h),
                  SvgPicture.asset(
                    Theme.of(context).brightness == Brightness.light
                        ? Assets.icons.appLogoLight
                        : Assets.icons.appLogo,
                    height: 120.h,
                  ),
                  UIHelper.verticalSpace(16.h),

                  Text(
                    "Register",
                    style: TextFontStyle.headline16w500CFFFFFFPoppins.copyWith(
                      color: context.reacti.textPrimary,
                    ),
                  ),
                  UIHelper.verticalSpace(6.h),
                  Text(
                    "Sign up or login to continue",
                    style: TextFontStyle.headline12w400CDDDDDDPoppins.copyWith(
                      color: context.reacti.textSecondary,
                    ),
                  ),
                  UIHelper.verticalSpace(36.h),
                  const SocialSignInButtons(),

                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      "First Name",
                      style: TextFontStyle.headline16w400CFFFFFFPoppins
                          .copyWith(color: context.reacti.textPrimary),
                    ),
                  ),
                  UIHelper.verticalSpace(8.h),
                  _firstNameSection(),

                  UIHelper.verticalSpace(16.h),

                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      "Last Name (optional)",
                      style: TextFontStyle.headline16w400CFFFFFFPoppins
                          .copyWith(color: context.reacti.textPrimary),
                    ),
                  ),
                  UIHelper.verticalSpace(8.h),
                  _lastNameSection(),

                  UIHelper.verticalSpace(16.h),

                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      "Email",
                      style: TextFontStyle.headline16w400CFFFFFFPoppins
                          .copyWith(color: context.reacti.textPrimary),
                    ),
                  ),
                  UIHelper.verticalSpace(8.h),
                  _emailSection(),
                  UIHelper.verticalSpace(16.h),

                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      "Date of Birth",
                      style: TextFontStyle.headline16w400CFFFFFFPoppins
                          .copyWith(color: context.reacti.textPrimary),
                    ),
                  ),
                  UIHelper.verticalSpace(8.h),
                  DateOfBirthField(
                    onPicked: (date) => _dob = date,
                    onInvalid: (rule) => _blockedBy ??= rule,
                  ),
                  UIHelper.verticalSpace(16.h),

                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      "Password",
                      style: TextFontStyle.headline16w400CFFFFFFPoppins
                          .copyWith(color: context.reacti.textPrimary),
                    ),
                  ),
                  UIHelper.verticalSpace(8.h),
                  _passwordWidget(provider),
                  UIHelper.verticalSpace(16.h),
                  TermsRow(
                    accepted: provider.isAccept,
                    onToggle: provider.toggleIsAccept,
                  ),
                  UIHelper.verticalSpace(25.h),

                  CustomButton(
                    onTap: () => _submit(provider),
                    btnName: "Sign Up",
                  ),
                  UIHelper.verticalSpace(16.h),

                  _noAccountWidget(),

                  UIHelper.verticalSpace(32.h),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  /// Builds the first-name field, validated as non-empty.
  CustomFormField _firstNameSection() {
    return CustomFormField(
      hintText: "First Name",
      autofillHints: const [AutofillHints.givenName],
      controller: _fNameController,
      textInputAction: TextInputAction.next,
      inputType: TextInputType.name,
      validator: (value) {
        if (value == null || value.isEmpty) {
          return _fail('first_name_missing', "First name required");
        }

        return null;
      },
    );
  }

  /// Builds the optional last-name field (the server wants 2 letters or
  /// more when one is given).
  CustomFormField _lastNameSection() {
    return CustomFormField(
      hintText: "Last Name",
      autofillHints: const [AutofillHints.familyName],
      controller: _lNameController,
      textInputAction: TextInputAction.next,
      inputType: TextInputType.name,
      validator: (value) {
        final v = value?.trim() ?? '';
        if (v.isNotEmpty && v.length < 2) {
          return _fail(
            'last_name_short',
            "At least 2 letters, or leave it empty",
          );
        }
        return null;
      },
    );
  }

  /// Builds the email field, validated as non-empty and matching [emailRegex].
  CustomFormField _emailSection() {
    return CustomFormField(
      hintText: "Email Address",
      autofillHints: const [AutofillHints.email],
      controller: _emailController,
      textInputAction: TextInputAction.next,
      inputType: TextInputType.emailAddress,
      validator: (value) {
        if (value == null || value.isEmpty) {
          return _fail('email_missing', "Email Required");
        }
        if (!emailRegex.hasMatch(value)) {
          return _fail('email_invalid', "Please enter a valid email address");
        }
        return null;
      },
    );
  }

  /// Builds the password field.
  ///
  /// [provider] supplies the obscure-text toggle state. Validates that the
  /// password is non-empty and at least 8 characters. It is the last field,
  /// so the keyboard's done key submits the form.
  Widget _passwordWidget(AuthProvider provider) {
    return CustomFormField(
      hintText: "New password",
      autofillHints: const [AutofillHints.newPassword],
      controller: _passController,
      textInputAction: TextInputAction.done,
      onFieldSubmitted: (_) => _submit(provider),
      isPass: true,
      isObsecure: provider.isResetNewPassVisible,
      validator: (value) {
        if (value == null || value.isEmpty) {
          return _fail('password_missing', "Enter a password");
        }
        if (value.length < 8) {
          return _fail('password_short', "Minimum password length is 8");
        }
        return null;
      },
      suffixIcon: PasswordVisibilityToggle(
        hidden: provider.isResetNewPassVisible,
        onTap: provider.toggleResetNewPass,
      ),
    );
  }

  /// Returns [message] for a field validator and remembers [rule] as the
  /// reason the form was stopped, unless an earlier field already failed.
  String _fail(String rule, String message) {
    _blockedBy ??= rule;
    return message;
  }

  /// Records that the form was not sent because of [rule]. Only the rule's
  /// name goes out, never what the person typed.
  void _trackBlocked(String? rule) {
    analytics.track(Events.signupFormBlocked, {Props.reason: rule});
  }

  /// Sends the form to the server when it is valid and the terms are
  /// accepted, then opens the email-code screen.
  ///
  /// Shared by the "Sign Up" button and the keyboard's done key on the
  /// password field, so both paths behave the same.
  Future<void> _submit(AuthProvider provider) async {
    _blockedBy = null;
    if (!_formKey.currentState!.validate()) {
      _trackBlocked(_blockedBy);
      return;
    }
    if (!provider.isAccept) {
      _trackBlocked('terms');
      ToastUtil.showErrorMessage(
        "You must accept the terms and conditions to proceed.",
      );
      return;
    }

    final email = _emailController.text.trim();
    // Null when the phone gives no id; the server then skips the per-phone
    // account limit for this sign-up.
    final deviceId = await signupDeviceId();
    signupRx
        .signup(
          fName: _fNameController.text.trim(),
          lName: _lNameController.text.trim(),
          email: email,
          // Non-null: the field's validator has already passed, which
          // requires a picked date.
          dateOfBirth: formatDob(_dob!),
          password: _passController.text.trim(),
          deviceId: deviceId,
        )
        .waitingForSuccess()
        .then((success) {
          if (success) {
            NavigationService.navigateToWithArgs(Routes.signupVerifyOtpRoute, {
              'email': email,
            });
          }
        });
  }

  /// Builds the "Already have an account? Sign in" rich-text link that routes
  /// to the login screen.
  Widget _noAccountWidget() {
    return RichText(
      text: TextSpan(
        children: [
          TextSpan(
            text: "Already have an account? ",
            style: TextFontStyle.headline12w400CFFFFFFPoppins.copyWith(
              color: context.reacti.textSecondary,
            ),
          ),
          TextSpan(
            text: "Sign in",
            style: TextFontStyle.headline12w600CDCFC53Poppins.copyWith(
              color: context.reacti.brandAccent,
            ),
            recognizer:
                TapGestureRecognizer()
                  ..onTap = () {
                    NavigationService.navigateTo(Routes.loginScreen);
                  },
          ),
        ],
      ),
    );
  }
}

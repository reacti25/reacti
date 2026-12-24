import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../common_widget/custom_button.dart';
import '../../../../common_widget/custom_form_field.dart';
import '../../../../constants/text_font_style.dart';
import '../../../../helpers/loading_helper.dart';
import '../../../../helpers/toast.dart';
import '../../../../helpers/ui_helpers.dart';
import '../../../../theme/app_theme.dart';
import '../../data/social_login.dart';
import '../../data/social_proof.dart';
import '../enter_new_account.dart';
import '../widget/date_of_birth_field.dart';
import '../widget/terms_row.dart';

/// Asks a new Google or Apple user for what the provider does not tell us.
///
/// A name (filled in when the provider shared it), a birthday for the minimum
/// age, and the terms. Continuing sends the same [proof] again, this time with
/// the details, which makes the account.
class SocialDetailsScreen extends StatefulWidget {
  /// Creates the screen; tests pass their own [login].
  const SocialDetailsScreen({
    super.key,
    required this.proof,
    this.firstName,
    this.lastName,
    this.login = socialLogin,
  });

  /// What the sign-in sheet handed back.
  final SocialProof proof;

  /// The first name to start with, if the provider shared one.
  final String? firstName;

  /// The last name to start with, if the provider shared one.
  final String? lastName;

  /// Sends the proof and the details to the server.
  final Future<SocialLoginResult> Function(
    SocialProof proof, {
    SocialDetails? details,
  })
  login;

  @override
  State<SocialDetailsScreen> createState() => _SocialDetailsScreenState();
}

/// Owns the form's fields and the submit.
class _SocialDetailsScreenState extends State<SocialDetailsScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _firstName = TextEditingController(text: widget.firstName);
  late final _lastName = TextEditingController(text: widget.lastName);

  /// The picked birthday, or null before the first pick.
  DateTime? _dob;

  /// Whether the terms are ticked.
  bool _accepted = false;

  @override
  void dispose() {
    _firstName.dispose();
    _lastName.dispose();
    super.dispose();
  }

  /// Makes the account and goes on to the "Your @name" screen.
  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_accepted) {
      ToastUtil.showErrorMessage(
        "You must accept the terms and conditions to proceed.",
      );
      return;
    }
    final lastName = _lastName.text.trim();
    // The loading dialog covers the button, so a second tap cannot get here.
    final SocialLoginResult result =
        await widget
            .login(
              widget.proof,
              details: SocialDetails(
                firstName: _firstName.text.trim(),
                lastName: lastName.isEmpty ? null : lastName,
                dateOfBirth: formatDob(_dob!),
              ),
            )
            .waitingForSuccess();
    switch (result) {
      case SocialSignedIn(:final response):
        enterNewAccount(response);
      case SocialLoginFailed(:final message):
        ToastUtil.showErrorMessage(message);
      case SocialNeedsDetails():
        // The details were just sent, so this is a server that did not take
        // them. Say so instead of leaving a dead button.
        ToastUtil.showErrorMessage("Something went wrong. Please try again.");
    }
  }

  /// The server wants 2 letters or more.
  String? _checkFirstName(String? value) {
    final name = value?.trim() ?? '';
    if (name.isEmpty) return "First name required";
    return name.length < 2 ? "At least 2 letters" : null;
  }

  /// The last name may stay empty.
  String? _checkLastName(String? value) =>
      value?.trim().length == 1
          ? "At least 2 letters, or leave it empty"
          : null;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          "Almost there",
          style: TextFontStyle.headline16w500CF7F7F7Poppins.copyWith(
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: 20.w),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                UIHelper.verticalSpace(24.h),
                const _Label("First Name"),
                CustomFormField(
                  key: const Key('social-first-name'),
                  hintText: "First Name",
                  autofillHints: const [AutofillHints.givenName],
                  controller: _firstName,
                  inputType: TextInputType.name,
                  validator: _checkFirstName,
                ),
                UIHelper.verticalSpace(16.h),
                const _Label("Last Name (optional)"),
                CustomFormField(
                  key: const Key('social-last-name'),
                  hintText: "Last Name",
                  autofillHints: const [AutofillHints.familyName],
                  controller: _lastName,
                  inputType: TextInputType.name,
                  textInputAction: TextInputAction.done,
                  validator: _checkLastName,
                ),
                UIHelper.verticalSpace(16.h),
                const _Label("Date of Birth"),
                DateOfBirthField(onPicked: (date) => _dob = date),
                UIHelper.verticalSpace(16.h),
                TermsRow(
                  accepted: _accepted,
                  onToggle: () => setState(() => _accepted = !_accepted),
                ),
                UIHelper.verticalSpace(24.h),
                CustomButton(
                  key: const Key('social-details-continue'),
                  onTap: _submit,
                  btnName: "Continue",
                ),
                UIHelper.verticalSpace(24.h),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The name above a field, in the sign-up form's style.
class _Label extends StatelessWidget {
  /// Creates a label that reads [text].
  const _Label(this.text);

  /// What the field is for.
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: 8.h),
      child: Text(
        text,
        style: TextFontStyle.headline16w400CFFFFFFPoppins.copyWith(
          color: context.reacti.textPrimary,
        ),
      ),
    );
  }
}

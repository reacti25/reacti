import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../analytics/analytics_locator.dart';
import '../../../../analytics/events.dart';
import '../../../../common_widget/custom_button.dart';
import '../../../../common_widget/custom_form_field.dart';
import '../../../../constants/text_font_style.dart';
import '../../../../helpers/loading_helper.dart';
import '../../../../helpers/toast.dart';
import '../../../../helpers/ui_helpers.dart';
import '../../../../theme/app_theme.dart';
import '../../../edit_profile/presentation/widget/choose_username_dialog.dart';
import '../../data/social_login.dart';
import '../../data/social_proof.dart';
import '../enter_new_account.dart';
import '../signup_username/signup_username_screen.dart';
import '../widget/date_of_birth_field.dart';
import '../widget/terms_row.dart';

/// The one screen between a new person's Google or Apple sheet and the app.
///
/// A birthday for the minimum age, an @name (the server's suggestion is filled
/// in) and the terms. The name is asked only when the provider did not share
/// one. Continuing sends the same [proof] again, this time with the details,
/// which makes the account.
class SocialDetailsScreen extends StatefulWidget {
  /// Creates the screen; tests pass their own [login].
  const SocialDetailsScreen({
    super.key,
    required this.proof,
    this.firstName,
    this.lastName,
    this.username,
    this.login = socialLogin,
  });

  /// What the sign-in sheet handed back.
  final SocialProof proof;

  /// The first name the provider shared, if any.
  final String? firstName;

  /// The last name the provider shared, if any.
  final String? lastName;

  /// The free @name the server suggests, without the @, if any.
  final String? username;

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
  late final _username = TextEditingController(text: widget.username);

  /// Whether the provider left the name out, so the form has to ask for it.
  late final bool _askName = (widget.firstName ?? '').trim().length < 2;

  /// The picked birthday, or null before the first pick.
  DateTime? _dob;

  /// Whether the terms are ticked.
  bool _accepted = false;

  @override
  void dispose() {
    _firstName.dispose();
    _lastName.dispose();
    _username.dispose();
    super.dispose();
  }

  /// The typed @name the way the server stores it: no @, small letters.
  String get _name => _username.text.trim().toLowerCase().replaceFirst('@', '');

  /// Makes the account and enters the app.
  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_accepted) {
      ToastUtil.showErrorMessage(
        "You must accept the terms and conditions to proceed.",
      );
      return;
    }
    final name = _name;
    final lastName = _lastName.text.trim();
    // The loading dialog covers the button, so a second tap cannot get here.
    final SocialLoginResult result =
        await widget
            .login(
              widget.proof,
              details: SocialDetails(
                firstName: _firstName.text.trim(),
                // The server refuses a one-letter last name; it is optional.
                lastName: lastName.length < 2 ? null : lastName,
                username: name,
                dateOfBirth: formatDob(_dob!),
              ),
            )
            .waitingForSuccess();
    switch (result) {
      case SocialSignedIn(:final response):
        analytics.track(Events.signupUsernamePicked, {
          Props.changed: name != widget.username,
        });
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

  /// The shape rule only; whether the name is free is the server's answer.
  String? _checkUsername(String? _) =>
      isGoodUsername(_name) ? null : SignupUsernameScreen.shapeHint;

  /// The two name fields, for a provider that shared no name.
  List<Widget> _nameFields() => [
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
      validator: _checkLastName,
    ),
    UIHelper.verticalSpace(16.h),
  ];

  /// The @name field, with the suggestion filled in and the @ in front.
  Widget _usernameField() => TextFormField(
    key: const Key('social-username'),
    controller: _username,
    autocorrect: false,
    enableSuggestions: false,
    textInputAction: TextInputAction.done,
    autovalidateMode: AutovalidateMode.onUserInteraction,
    validator: _checkUsername,
    decoration: const InputDecoration(
      prefixText: '@',
      helperText: SignupUsernameScreen.shapeHint,
    ),
  );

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
                if (_askName) ..._nameFields(),
                const _Label("Date of Birth"),
                DateOfBirthField(onPicked: (date) => _dob = date),
                UIHelper.verticalSpace(16.h),
                const _Label("Your @name"),
                _usernameField(),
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

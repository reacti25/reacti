// The "Your @name" screen: shown once, right after the sign-up code, with the
// suggested @name filled in. One tap keeps it; typing picks another.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../analytics/analytics_locator.dart';
import '../../../../analytics/events.dart';
import '../../../../common_widget/custom_button.dart';
import '../../../../constants/text_font_style.dart';
import '../../../../helpers/all_routes.dart';
import '../../../../helpers/navigation_service.dart';
import '../../../../helpers/ui_helpers.dart';
import '../../../../theme/app_theme.dart';
import '../../../edit_profile/presentation/widget/choose_username_dialog.dart';
import '../../data/username_check.dart';

/// Lets a brand-new user keep the suggested @name or pick their own.
///
/// The account already exists with [suggested], so "Continue" on an untouched
/// field calls nothing. A typed name is checked with [check] while typing and
/// stored with [save]; the server does not count this first pick as a change.
class SignupUsernameScreen extends StatefulWidget {
  /// Creates the screen with [suggested] (no @) filled in.
  const SignupUsernameScreen({
    super.key,
    required this.suggested,
    this.check = usernameProblem,
    this.save = saveUsername,
    this.onDone = _enterApp,
  });

  /// The @name the account was created with, without the @.
  final String suggested;

  /// Answers null when a name is free, else the reason to show.
  final Future<String?> Function(String name) check;

  /// Stores a name; answers null on success, else the reason to show.
  final Future<String?> Function(String name) save;

  /// Called once the user is done here; by default it enters the app.
  final VoidCallback onDone;

  /// How long the typing must pause before the free/taken check is asked.
  static const checkDelay = Duration(milliseconds: 400);

  /// The allowed shape, shown under the field and when a name breaks it.
  static const shapeHint = '3 to 20: small letters, numbers, . and _';

  @override
  State<SignupUsernameScreen> createState() => _SignupUsernameScreenState();
}

/// Replaces the sign-up screens with the main app.
void _enterApp() =>
    NavigationService.navigateToReplacementUntil(Routes.navigationScreen);

/// Holds the typed name, the live check's answer and the saving state.
class _SignupUsernameScreenState extends State<SignupUsernameScreen> {
  late final TextEditingController _field = TextEditingController(
    text: widget.suggested,
  );

  /// Waits for a pause in the typing before asking the server.
  Timer? _pause;

  /// Why the typed name cannot be used, or null.
  String? _problem;

  /// The typed name the server said is free, or null.
  String? _freeName;

  /// True while the name is being saved.
  bool _saving = false;

  /// The typed name the way the server stores it: no @, small letters.
  String get _name => _field.text.trim().toLowerCase().replaceFirst('@', '');

  @override
  void dispose() {
    _pause?.cancel();
    _field.dispose();
    super.dispose();
  }

  /// Clears the last answer and asks again once the typing pauses.
  void _onChanged(String _) {
    _pause?.cancel();
    setState(() {
      _problem = null;
      _freeName = null;
    });
    // The suggested name is already theirs, so there is nothing to ask.
    if (_name == widget.suggested) return;
    _pause = Timer(SignupUsernameScreen.checkDelay, _check);
  }

  /// Shows whether the typed name can be taken.
  Future<void> _check() async {
    final name = _name;
    final problem =
        isGoodUsername(name)
            ? await widget.check(name)
            : SignupUsernameScreen.shapeHint;
    // The user kept typing while the server answered: this answer is stale.
    if (!mounted || name != _name) return;
    setState(() {
      _problem = problem;
      _freeName = problem == null ? name : null;
    });
  }

  /// Keeps the suggested name, or saves the typed one, then moves on.
  Future<void> _continue() async {
    final name = _name;
    if (name == widget.suggested) return _finish(changed: false);
    if (!isGoodUsername(name)) {
      return setState(() => _problem = SignupUsernameScreen.shapeHint);
    }
    _pause?.cancel();
    setState(() => _saving = true);
    final problem = await widget.save(name);
    if (!mounted) return;
    if (problem == null) return _finish(changed: true);
    setState(() {
      _saving = false;
      _problem = problem;
      _freeName = null;
    });
  }

  /// Records the choice and leaves the screen.
  void _finish({required bool changed}) {
    analytics.track(Events.signupUsernamePicked, {Props.changed: changed});
    widget.onDone();
  }

  /// Builds the title, the @name field and the "Continue" button.
  @override
  Widget build(BuildContext context) {
    // No way back: the account exists and the code screen is spent.
    return PopScope(
      canPop: false,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: Text(
            'Your @name',
            style: TextFontStyle.headline16w500CF7F7F7Poppins.copyWith(
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
        body: SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: 20.w),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              UIHelper.verticalSpace(24.h),
              Text(
                'Friends find you by this name. Keep it or pick your own.',
                style: TextFontStyle.headline16w400CFFFFFFPoppins.copyWith(
                  color: context.reacti.textPrimary,
                ),
              ),
              UIHelper.verticalSpace(24.h),
              _nameField(),
              UIHelper.verticalSpace(32.h),
              CustomButton(
                key: const Key('signup-username-continue'),
                onTap: _saving ? null : _continue,
                btnName: 'Continue',
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The @name field with the shape hint, the problem or the "free" note.
  Widget _nameField() {
    final free = _freeName;
    return TextField(
      key: const Key('signup-username-field'),
      controller: _field,
      autocorrect: false,
      enableSuggestions: false,
      textInputAction: TextInputAction.done,
      onChanged: _onChanged,
      onSubmitted: (_) => _continue(),
      decoration: InputDecoration(
        prefixText: '@',
        helperText:
            free == null ? SignupUsernameScreen.shapeHint : '@$free is free',
        errorText: _problem,
      ),
    );
  }
}

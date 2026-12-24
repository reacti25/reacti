import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:reacti_app/common_widget/custom_form_field.dart';
import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/helpers/helpers_method.dart';
import 'package:reacti_app/theme/app_theme.dart';

/// Formats [date] as `yyyy-MM-dd`, the form the API expects.
String formatDob(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return "${date.year}-$month-$day";
}

/// The birthday field every sign-up form uses, minimum-age rule included.
///
/// The age rule here is a courtesy that saves a round trip; the backend refuses
/// anyone under `config('reacti.min_age')` regardless of what the app sends.
class DateOfBirthField extends StatefulWidget {
  /// Creates the field.
  const DateOfBirthField({super.key, required this.onPicked, this.onInvalid});

  /// Called with each date the person picks.
  final ValueChanged<DateTime> onPicked;

  /// Called with the rule that refused the form: `dob_missing` or `under_age`.
  final ValueChanged<String>? onInvalid;

  @override
  State<DateOfBirthField> createState() => _DateOfBirthFieldState();
}

/// Holds the picked date and shows it as text.
class _DateOfBirthFieldState extends State<DateOfBirthField> {
  /// Shows the picked date; never typed into.
  final _controller = TextEditingController();

  /// The picked date, or null before the first pick.
  DateTime? _dob;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Opens the calendar and keeps the picked date.
  ///
  /// The picker is deliberately allowed to reach today: capping it at the
  /// minimum-age cutoff would announce the threshold. The age check happens in
  /// the validator instead.
  Future<void> _pick() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      // A neutral starting point: opening on today would imply a newborn is a
      // sensible answer, and it is a long scroll back from there.
      initialDate: _dob ?? DateTime(now.year - 25, now.month, now.day),
      firstDate: DateTime(now.year - 120),
      lastDate: now,
      helpText: "Date of birth",
    );
    if (picked == null || !mounted) return;
    setState(() {
      _dob = picked;
      _controller.text = formatDob(picked);
    });
    widget.onPicked(picked);
    // Re-run validation so a previously-shown age error clears as soon as a
    // valid date is picked.
    Form.maybeOf(context)?.validate();
  }

  /// Returns the error to show, or null when the date is allowed.
  String? _validate(String? _) {
    final dob = _dob;
    if (dob == null) return _refuse('dob_missing', "Date of birth required");
    if (!isOldEnoughToSignUp(dob)) {
      return _refuse(
        'under_age',
        "You must be at least $kMinSignupAge to use Reacti",
      );
    }
    return null;
  }

  /// Reports [rule] and returns [message] for the field to show.
  String _refuse(String rule, String message) {
    widget.onInvalid?.call(rule);
    return message;
  }

  @override
  Widget build(BuildContext context) {
    // Merged so a screen reader finds one button that also reads out the date
    // or the error, instead of a text field nobody can type into.
    return MergeSemantics(
      child: Semantics(
        button: true,
        // AbsorbPointer stops the TextFormField swallowing the tap, and isRead
        // keeps the keyboard away.
        child: GestureDetector(
          onTap: _pick,
          child: AbsorbPointer(
            child: CustomFormField(
              hintText: "Date of Birth",
              controller: _controller,
              isRead: true,
              suffixIcon: Icon(
                Icons.calendar_today_outlined,
                size: 18.sp,
                color: context.reacti.textSecondary,
              ),
              validator: _validate,
            ),
          ),
        ),
      ),
    );
  }
}

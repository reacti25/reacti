import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:reacti_app/constants/text_font_style.dart';
import 'package:reacti_app/helpers/all_routes.dart';
import 'package:reacti_app/helpers/navigation_service.dart';
import 'package:reacti_app/theme/app_theme.dart';

/// The "I agree with Terms & Conditions" tick every sign-up form uses.
class TermsRow extends StatefulWidget {
  /// Creates the row.
  const TermsRow({super.key, required this.accepted, required this.onToggle});

  /// Whether the box is ticked.
  final bool accepted;

  /// Called when the person taps the box or the line.
  final VoidCallback onToggle;

  @override
  State<TermsRow> createState() => _TermsRowState();
}

/// Owns the tap on the words "Terms & Conditions", which must be disposed.
class _TermsRowState extends State<TermsRow> {
  /// Opens the terms.
  final _openTerms =
      TapGestureRecognizer()
        ..onTap = () => NavigationService.navigateTo(Routes.termsRoute);

  @override
  void dispose() {
    _openTerms.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = TextFontStyle.headline12w400CFFFFFFPoppins;
    // The whole row is the tick for a screen reader; the small box inside would
    // be a second, nameless one. The words "Terms & Conditions" stay a link.
    return Semantics(
      container: true,
      checked: widget.accepted,
      label: "I agree with Terms & Conditions",
      child: InkWell(
        onTap: widget.onToggle,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            spacing: 12.w,
            children: [
              SizedBox(
                height: 20.h,
                width: 20.h,
                child: ExcludeSemantics(
                  child: Checkbox(
                    checkColor: context.reacti.onBrandFill,
                    activeColor: context.reacti.brandFill,
                    side: BorderSide(color: context.reacti.brandAccent),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(4.r),
                    ),
                    value: widget.accepted,
                    onChanged: (_) => widget.onToggle(),
                  ),
                ),
              ),
              // Flexible lets the line wrap instead of overflowing when the text
              // is wider than the row (a narrow screen, a wide font).
              Flexible(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: "I agree with ",
                        style: style.copyWith(
                          color: context.reacti.textSecondary,
                        ),
                      ),
                      TextSpan(
                        text: "Terms & Conditions",
                        style: style.copyWith(
                          color: context.reacti.brandAccent,
                        ),
                        recognizer: _openTerms,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

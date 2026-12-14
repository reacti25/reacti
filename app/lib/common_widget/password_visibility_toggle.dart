import 'package:flutter/material.dart';

/// The eye at the end of a password field that shows or hides what was typed.
///
/// One widget for every password field, so each eye tells a screen reader
/// what it does ("Show password" / "Hide password"): an icon alone says
/// nothing to VoiceOver or TalkBack. The look is the one the fields already
/// had: an open eye while the text is hidden, a crossed-out eye while shown.
///
/// Example: `PasswordVisibilityToggle(hidden: obscured, onTap: toggle)`.
class PasswordVisibilityToggle extends StatelessWidget {
  /// Creates the eye for a field whose text is [hidden] right now; [onTap]
  /// flips it, and [color] tints the icon (the theme's when null).
  const PasswordVisibilityToggle({
    super.key,
    required this.hidden,
    required this.onTap,
    this.color,
  });

  /// Whether the password is hidden (obscured) right now.
  final bool hidden;

  /// Shows or hides the password.
  final VoidCallback onTap;

  /// The icon colour; null uses the field's default suffix colour.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: hidden ? 'Show password' : 'Hide password',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Icon(
          hidden ? Icons.visibility : Icons.visibility_off,
          color: color,
        ),
      ),
    );
  }
}

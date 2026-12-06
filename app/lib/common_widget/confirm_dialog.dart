import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Asks the user to confirm an action before it runs.
///
/// Shows a dialog with [title], an optional [message] that says what will
/// happen, a "Cancel" button and a button labelled [confirmLabel]. Resolves
/// `true` only when the confirm button is tapped; Cancel, a tap outside and
/// the back gesture all resolve `false`.
///
/// [destructive] draws the confirm button in the error colour, for actions
/// that remove something or someone (block, delete, remove from a group).
///
/// ```dart
/// if (await confirmAction(context, title: 'Log out?', confirmLabel: 'Log out')) {
///   logout();
/// }
/// ```
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  String? message,
  required String confirmLabel,
  bool destructive = false,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder:
        (dialog) => AlertDialog(
          title: Text(title),
          content: message == null ? null : Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialog).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              key: const Key('confirm-action'),
              onPressed: () => Navigator.of(dialog).pop(true),
              child: Text(
                confirmLabel,
                style:
                    destructive ? TextStyle(color: dialog.reacti.error) : null,
              ),
            ),
          ],
        ),
  );
  return confirmed ?? false;
}

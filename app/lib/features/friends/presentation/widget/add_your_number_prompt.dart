/// The "add your number" line on the Contacts screen.
///
/// Sign-up no longer asks for a phone number, so this is where someone who
/// wants to be found by their number is pointed to the field in Edit Profile.
library;

import 'package:flutter/material.dart';
import 'package:reacti_app/features/profile/model/profile_response.dart';

/// Whether the Contacts screen should ask the user of [profile] for a number.
///
/// Returns `false` while the profile is not loaded yet: staying quiet for a
/// moment is better than nagging someone who already gave a number.
bool shouldAskForPhone(ProfileResponse? profile) {
  final data = profile?.data;
  if (data == null) return false;
  return (data.phone ?? '').trim().isEmpty;
}

/// One tappable line: "Add your number so friends who have it can find you".
///
/// Holds no state and makes no calls; [onTap] decides where the tap leads
/// (the Contacts screen opens Edit Profile, which already saves the number).
class AddYourNumberPrompt extends StatelessWidget {
  /// Creates the prompt; [onTap] runs when the line is tapped.
  const AddYourNumberPrompt({super.key, required this.onTap});

  /// The text of the prompt, shared with the tests.
  static const String label =
      'Add your number so friends who have it can find you';

  /// Called when the user taps the line.
  final VoidCallback onTap;

  /// Builds the line as a [ListTile], which brings the tap target size and
  /// the screen-reader button role with it.
  @override
  Widget build(BuildContext context) {
    return ListTile(
      key: const Key('add-your-number-prompt'),
      onTap: onTap,
      leading: const Icon(Icons.phone_outlined),
      title: Text(label, style: Theme.of(context).textTheme.bodyMedium),
      trailing: const Icon(Icons.chevron_right),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/friends/presentation/widget/add_your_number_prompt.dart';
import 'package:reacti_app/features/profile/model/profile_response.dart';

/// Tests for the "add your number" line on the Contacts screen.
void main() {
  group('shouldAskForPhone', () {
    /// A profile that is still loading must not trigger the prompt.
    test('stays quiet while the profile is not loaded', () {
      expect(shouldAskForPhone(null), isFalse);
      expect(shouldAskForPhone(ProfileResponse()), isFalse);
    });

    /// Missing, empty and blank numbers all count as "no number".
    test('asks when the profile has no number', () {
      expect(shouldAskForPhone(ProfileResponse(data: Data())), isTrue);
      expect(shouldAskForPhone(ProfileResponse(data: Data(phone: ''))), isTrue);
      expect(
        shouldAskForPhone(ProfileResponse(data: Data(phone: '  '))),
        isTrue,
      );
    });

    /// Someone who already gave a number is never asked again.
    test('does not ask when the profile has a number', () {
      expect(
        shouldAskForPhone(ProfileResponse(data: Data(phone: '+15550100'))),
        isFalse,
      );
    });
  });

  /// The line shows its text and reports a tap to its owner.
  testWidgets('shows the prompt text and reports a tap', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AddYourNumberPrompt(onTap: () => taps++)),
      ),
    );

    expect(find.text(AddYourNumberPrompt.label), findsOneWidget);
    await tester.tap(find.byKey(const Key('add-your-number-prompt')));
    expect(taps, 1);
  });
}

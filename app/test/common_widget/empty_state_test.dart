// Unit tests for EmptyState: the calm screen a list shows when it has nothing
// in it yet, with at most one lime button as the way forward.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/common_widget/empty_state.dart';
import 'package:reacti_app/theme/app_theme.dart';

import '../support/widget_harness.dart';

void main() {
  testWidgets('shows the title and the message, and no button without one', (
    tester,
  ) async {
    await pumpInApp(
      tester,
      const EmptyState(
        icon: Icons.chat_bubble_outline,
        title: 'No chats yet',
        message: 'Send a friend a sealed photo.',
      ),
    );

    expect(find.text('No chats yet'), findsOneWidget);
    expect(find.text('Send a friend a sealed photo.'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('the main action is a lime pill that runs on a tap', (
    tester,
  ) async {
    var taps = 0;
    await pumpInApp(
      tester,
      Builder(
        builder:
            (context) => EmptyState(
              icon: Icons.chat_bubble_outline,
              title: 'No chats yet',
              message: 'Send a friend a sealed photo.',
              actions: [
                EmptyState.mainAction(
                  context,
                  label: 'Find a friend',
                  onPressed: () => taps++,
                ),
              ],
            ),
      ),
    );

    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    final context = tester.element(find.byType(FilledButton));
    expect(
      button.style!.backgroundColor!.resolve({}),
      context.reacti.brandFill,
    );
    expect(button.style!.shape!.resolve({}), isA<StadiumBorder>());

    await tester.tap(find.text('Find a friend'));
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets('the main action can carry an icon', (tester) async {
    await pumpInApp(
      tester,
      Builder(
        builder:
            (context) => EmptyState.mainAction(
              context,
              label: 'Find friends from contacts',
              icon: Icons.contacts_outlined,
              onPressed: () {},
            ),
      ),
    );

    expect(find.byIcon(Icons.contacts_outlined), findsOneWidget);
    expect(find.text('Find friends from contacts'), findsOneWidget);
  });
}

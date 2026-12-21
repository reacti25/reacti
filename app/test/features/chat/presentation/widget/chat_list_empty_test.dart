// Tests for ChatListEmpty: the first-run Chats screen leads to Friends; a
// search or filter with no match says only that.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/presentation/widget/chat_list_empty.dart';
import 'package:reacti_app/features/navigation/presentation/navigation_screen.dart';
import 'package:reacti_app/features/tour/first_run_tour.dart';

import '../../../../support/widget_harness.dart';

void main() {
  testWidgets('with no chats at all it says what Reacti is for', (
    tester,
  ) async {
    await pumpInApp(tester, const ChatListEmpty(noChatsAtAll: true));

    expect(find.text('No chats yet'), findsOneWidget);
    expect(find.textContaining('you see their face'), findsOneWidget);
    expect(find.byKey(const Key('chats-empty-action')), findsOneWidget);
  });

  testWidgets('its button goes to the Friends tab', (tester) async {
    int? tab;
    NavigationScreen.goToTab = (index) => tab = index;
    addTearDown(() => NavigationScreen.goToTab = null);
    await pumpInApp(tester, const ChatListEmpty(noChatsAtAll: true));

    await tester.tap(find.byKey(const Key('chats-empty-action')));
    expect(tab, FirstRunTour.friendsTabIndex);
  });

  testWidgets('when nothing matches it says so, with no button', (
    tester,
  ) async {
    await pumpInApp(tester, const ChatListEmpty(noChatsAtAll: false));

    expect(find.text('No chats match'), findsOneWidget);
    expect(find.byKey(const Key('chats-empty-action')), findsNothing);
  });
}

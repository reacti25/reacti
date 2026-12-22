// Widget tests for ChatAppBarTitle — the avatar + name app-bar title
// shared by InboxScreen and GroupInboxScreen.
//
// An empty avatar URL is used so no network image is fetched; the test
// only exercises the name rendering.

import 'package:flutter/material.dart';
import 'package:reacti_app/common_widget/group_avatar.dart';
import 'package:reacti_app/features/chat/presentation/widget/chat_app_bar_title.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../support/widget_harness.dart';

void main() {
  group('ChatAppBarTitle', () {
    testWidgets('renders the conversation name', (tester) async {
      await pumpInApp(
        tester,
        const ChatAppBarTitle(name: 'Team Reacti', imageUrl: ''),
      );

      expect(find.text('Team Reacti'), findsOneWidget);
    });

    testWidgets('a group with no image shows the people-icon fallback', (
      tester,
    ) async {
      await pumpInApp(
        tester,
        const ChatAppBarTitle(name: 'Team', imageUrl: '', isGroup: true),
      );

      // Matches the chat list — never a blank circle for a group.
      expect(find.byType(GroupAvatar), findsOneWidget);
      expect(find.byIcon(Icons.group), findsOneWidget);
    });

    testWidgets('a 1:1 chat does not use the group avatar', (tester) async {
      await pumpInApp(
        tester,
        const ChatAppBarTitle(name: 'Jane', imageUrl: '', isGroup: false),
      );

      expect(find.byType(GroupAvatar), findsNothing);
    });

    testWidgets('a 1:1 chat without a photo shows the initials, not a grey '
        'silhouette', (tester) async {
      await pumpInApp(
        tester,
        const ChatAppBarTitle(name: 'Maya Cohen', imageUrl: ''),
      );

      expect(find.text('MC'), findsOneWidget);
    });

    testWidgets('carries no tap of its own; the screen wraps it', (
      tester,
    ) async {
      await pumpInApp(
        tester,
        const ChatAppBarTitle(name: 'Jane', imageUrl: ''),
      );

      expect(find.byType(GestureDetector), findsNothing);
    });
  });

  group('group member line', () {
    testWidgets('the title shows a member line only when given one', (
      tester,
    ) async {
      await pumpInApp(
        tester,
        const ChatAppBarTitle(name: 'The Dabies', imageUrl: '', isGroup: true),
      );
      expect(find.byKey(const Key('chat-title-subtitle')), findsNothing);

      await pumpInApp(
        tester,
        const ChatAppBarTitle(
          name: 'The Dabies',
          imageUrl: '',
          isGroup: true,
          subtitle: 'Abi, Dana, You',
        ),
      );
      expect(find.text('Abi, Dana, You'), findsOneWidget);
    });

    test('lists the others by first name, then "You"', () {
      expect(
        groupMemberLine([
          (id: 1, firstName: 'Me'),
          (id: 2, firstName: 'Abi'),
          (id: 3, firstName: ' Dana '),
        ], myId: 1),
        'Abi, Dana, You',
      );
    });

    test('skips members without a name', () {
      expect(
        groupMemberLine([
          (id: 2, firstName: null),
          (id: 3, firstName: '  '),
          (id: 4, firstName: 'Noa'),
        ], myId: 1),
        'Noa',
      );
    });

    test('nobody to list gives no line', () {
      expect(groupMemberLine(const [], myId: 1), isNull);
    });
  });
}

// WhatsApp's emoji reactions: reading the server's list, one per person,
// the chips under a bubble, and "Tap to remove" in who reacted.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/presentation/widget/emoji_reactions.dart';

import '../../../../support/widget_harness.dart';

void main() {
  test('reads the server list and skips anything malformed', () {
    final list = parseEmojis([
      {'user_id': 1, 'name': 'Maya', 'emoji': '😂'},
      {'user_id': 'x', 'emoji': '👍'},
      'junk',
    ]);
    expect(list, [(userId: 1, name: 'Maya', emoji: '😂')]);
    expect(parseEmojis(null), isEmpty);
    expect(parseEmojis(emojisToJson(list)), list);
  });

  test('one per person: add, change in place, take off', () {
    var list = withEmoji(const [], 1, 'You', '👍');
    list = withEmoji(list, 2, 'Dana', '😂');
    list = withEmoji(list, 1, 'You', '❤️');
    expect(list.map((e) => e.emoji), ['❤️', '😂']);
    list = withEmoji(list, 1, 'You', null);
    expect(list.map((e) => e.userId), [2]);
  });

  testWidgets('chips show each emoji once, with the count past one', (
    tester,
  ) async {
    await pumpInApp(
      tester,
      EmojiChips(
        emojis: const [
          (userId: 1, name: 'A', emoji: '😂'),
          (userId: 2, name: 'B', emoji: '😂'),
          (userId: 3, name: 'C', emoji: '👍'),
        ],
        onTap: () {},
      ),
    );
    expect(find.text('😂👍 3'), findsOneWidget);
  });

  testWidgets('who reacted: my row removes mine', (tester) async {
    var removed = false;
    await pumpInApp(
      tester,
      Builder(
        builder:
            (context) => TextButton(
              onPressed:
                  () => showEmojiWho(
                    context,
                    emojis: const [
                      (userId: 1, name: 'Maya', emoji: '😂'),
                      (userId: 9, name: 'Me', emoji: '👍'),
                    ],
                    myId: 9,
                    onRemoveMine: () => removed = true,
                  ),
              child: const Text('who'),
            ),
      ),
    );
    await tester.tap(find.text('who'));
    await tester.pumpAndSettle();
    expect(find.text('Maya'), findsOneWidget);
    expect(find.text('Tap to remove'), findsOneWidget);
    await tester.tap(find.byKey(const Key('emoji-who-9')));
    await tester.pumpAndSettle();
    expect(removed, isTrue);
  });
}

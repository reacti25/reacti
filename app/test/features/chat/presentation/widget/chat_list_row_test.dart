// Widget tests for ChatListRow, one conversation in the Chats list: the
// unread emphasis (bold name, lime time, count badge) and the tap wiring.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/common_widget/count_badge.dart';
import 'package:reacti_app/features/chat/model/chat_list_response.dart';
import 'package:reacti_app/features/chat/presentation/widget/chat_list_row.dart';
import 'package:reacti_app/theme/app_theme.dart';

import '../../../../support/widget_harness.dart';

void main() {
  /// A group conversation with [unread] unseen items. A group keeps the test
  /// off the network: its avatar falls back to a local people icon.
  Chat chat({int unread = 0, String? lastMessage = 'see you Saturday'}) => Chat(
    type: 'group',
    id: 7,
    name: 'Maya',
    lastMessage: lastMessage,
    lastMessageTime: '2m',
    unreadCount: unread,
  );

  Future<void> pumpRow(
    WidgetTester tester,
    Chat c, {
    VoidCallback? onTap,
    VoidCallback? onLongPress,
    ThemeData? theme,
  }) => pumpInApp(
    tester,
    ChatListRow(chat: c, onTap: onTap ?? () {}, onLongPress: onLongPress),
    theme: theme ?? AppTheme.dark,
  );

  Finder badge() => find.byKey(const ValueKey('chat-row-unread-badge'));

  testWidgets('unread: shows the server count in the lime badge', (
    tester,
  ) async {
    await pumpRow(tester, chat(unread: 4));

    expect(tester.widget<CountBadge>(badge()).count, 4);
    expect(find.text('4'), findsOneWidget);
  });

  testWidgets('unread: name is bold and the time is lime', (tester) async {
    await pumpRow(tester, chat(unread: 1));

    expect(
      tester.widget<Text>(find.text('Maya')).style?.fontWeight,
      FontWeight.w700,
    );
    expect(
      tester.widget<Text>(find.text('2m')).style?.color,
      ReactiColors.dark.brandAccent,
    );
  });

  testWidgets('unread on light: the time is bold black, not lime text', (
    tester,
  ) async {
    await pumpRow(tester, chat(unread: 1), theme: AppTheme.light);

    final time = tester.widget<Text>(find.text('2m')).style;
    expect(time?.color, ReactiColors.light.textPrimary);
    expect(time?.fontWeight, FontWeight.w700);
  });

  testWidgets('read: no badge number, semibold name, grey time', (
    tester,
  ) async {
    await pumpRow(tester, chat());

    expect(find.text('0'), findsNothing);
    expect(
      tester.widget<Text>(find.text('Maya')).style?.fontWeight,
      FontWeight.w600,
    );
    expect(
      tester.widget<Text>(find.text('2m')).style?.color,
      ReactiColors.dark.textSecondary,
    );
  });

  testWidgets('uses the type scale: name 17, preview 15', (tester) async {
    await pumpRow(tester, chat());

    final name = tester.widget<Text>(find.text('Maya')).style!.fontSize!;
    final preview =
        tester.widget<Text>(find.text('see you Saturday')).style!.fontSize!;
    // .sp scales both by the same factor, so compare the ratio.
    expect(name / preview, closeTo(17 / 15, 0.001));
  });

  testWidgets('a chat with no messages yet shows the starter preview', (
    tester,
  ) async {
    await pumpRow(tester, chat(lastMessage: null));
    expect(find.text(ChatListRow.emptyPreview), findsOneWidget);
  });

  testWidgets('tap and long-press reach the callbacks', (tester) async {
    var taps = 0;
    var holds = 0;
    await pumpRow(
      tester,
      chat(),
      onTap: () => taps++,
      onLongPress: () => holds++,
    );

    await tester.tap(find.text('Maya'));
    await tester.longPress(find.text('Maya'));
    expect(taps, 1);
    expect(holds, 1);
  });

  testWidgets('the skeleton row lays out without errors', (tester) async {
    await pumpInApp(tester, const ChatListRowSkeleton(), theme: AppTheme.dark);
    expect(tester.takeException(), isNull);
    expect(find.byType(ChatListRowSkeleton), findsOneWidget);
  });

  testWidgets('a person with no photo shows their initials, never a stock '
      'picture', (tester) async {
    await pumpRow(
      tester,
      Chat(type: 'private', id: 9, name: 'Babi dabi', unreadCount: 0),
    );

    expect(find.text('BD'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('while someone types, the row says so in place of the preview', (
    tester,
  ) async {
    await pumpInApp(
      tester,
      ChatListRow(chat: chat(), onTap: () {}, typing: 'Dana is typing…'),
      theme: AppTheme.dark,
    );

    expect(find.text('Dana is typing…'), findsOneWidget);
    expect(find.text('see you Saturday'), findsNothing);
  });

  testWidgets('muted: a mute icon and a grey count', (tester) async {
    await pumpRow(tester, chat(unread: 2).copyWith(muted: true));
    expect(find.byKey(const Key('chat-row-muted')), findsOneWidget);
    expect(tester.widget<CountBadge>(badge()).muted, isTrue);
  });

  testWidgets('marked unread with nothing new: a plain dot', (tester) async {
    await pumpRow(tester, chat().copyWith(markedUnread: true));
    expect(find.byKey(const Key('chat-row-marked-unread')), findsOneWidget);
    await pumpRow(tester, chat(unread: 3).copyWith(markedUnread: true));
    // The count says it already: no second mark.
    expect(find.byKey(const Key('chat-row-marked-unread')), findsNothing);
  });

  testWidgets('a chat with an exact time shows a clock time, not "2m"', (
    tester,
  ) async {
    final at = DateTime.now();
    await pumpRow(
      tester,
      Chat(
        type: 'group',
        id: 7,
        name: 'Maya',
        lastMessageTime: '2m',
        lastMessageAt: at,
      ),
    );

    expect(find.text('2m'), findsNothing);
    expect(
      find.text(
        TimeOfDay.fromDateTime(at).format(tester.element(find.text('Maya'))),
      ),
      findsOneWidget,
    );
  });

  testWidgets('without an exact time it keeps the server text', (tester) async {
    await pumpRow(tester, chat());

    expect(find.text('2m'), findsOneWidget);
  });
}

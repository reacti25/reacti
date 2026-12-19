// Widget tests for showMessageActionMenu — the WhatsApp-style long-press
// action menu shared by the one-to-one and group chat screens.

import 'package:reacti_app/features/chat/presentation/widget/message_action_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/theme/app_theme.dart';

void main() {
  /// Pumps a single button that opens the menu with [actions] when tapped,
  /// then taps it and settles the open animation. Kept local (not the shared
  /// harness) because the menu must be launched from a real button context so
  /// its [Navigator] route pushes and pops correctly.
  Future<void> openMenu(
    WidgetTester tester,
    List<MessageAction> actions, {
    ValueChanged<String?>? onEmoji,
    String? myEmoji,
  }) async {
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(375, 812),
        builder:
            (_, _) => MaterialApp(
              theme: AppTheme.dark,
              home: Scaffold(
                body: Builder(
                  builder:
                      (context) => Center(
                        child: ElevatedButton(
                          onPressed:
                              () => showMessageActionMenu(
                                context,
                                tapPosition: const Offset(100, 300),
                                actions: actions,
                                onEmoji: onEmoji,
                                myEmoji: myEmoji,
                              ),
                          child: const Text('open'),
                        ),
                      ),
                ),
              ),
            ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  group('showMessageActionMenu', () {
    testWidgets('renders every action label', (tester) async {
      await openMenu(tester, [
        MessageAction(icon: Icons.reply_rounded, label: 'Reply', onTap: () {}),
        MessageAction(icon: Icons.copy_rounded, label: 'Copy', onTap: () {}),
        MessageAction(
          icon: Icons.delete_outline_rounded,
          label: 'Delete',
          isDestructive: true,
          onTap: () {},
        ),
      ]);

      expect(find.text('Reply'), findsOneWidget);
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
    });

    testWidgets('tapping an action runs its callback and dismisses the menu', (
      tester,
    ) async {
      var tapped = false;
      await openMenu(tester, [
        MessageAction(
          icon: Icons.reply_rounded,
          label: 'Reply',
          onTap: () => tapped = true,
        ),
      ]);

      await tester.tap(find.text('Reply'));
      await tester.pumpAndSettle();

      expect(tapped, isTrue);
      expect(find.text('Reply'), findsNothing); // menu closed
    });

    testWidgets('destructive action is tinted with the error colour', (
      tester,
    ) async {
      await openMenu(tester, [
        MessageAction(
          icon: Icons.delete_outline_rounded,
          label: 'Delete',
          isDestructive: true,
          onTap: () {},
        ),
      ]);

      final errorColor =
          Theme.of(tester.element(find.text('Delete'))).colorScheme.error;
      final label = tester.widget<Text>(find.text('Delete'));
      expect(label.style?.color, errorColor);
    });
  });

  group('emoji row', () {
    final reply = MessageAction(
      icon: Icons.reply_rounded,
      label: 'Reply',
      onTap: () {},
    );

    testWidgets('hidden unless the chat allows emoji', (tester) async {
      await openMenu(tester, [reply]);
      expect(find.byKey(const Key('emoji-quick-row')), findsNothing);
    });

    testWidgets('a tap picks it and closes the menu', (tester) async {
      String? picked = 'none';
      await openMenu(tester, [reply], onEmoji: (e) => picked = e);
      await tester.tap(find.byKey(const Key('emoji-quick-😂')));
      await tester.pumpAndSettle();
      expect(picked, '😂');
      expect(find.text('Reply'), findsNothing);
    });

    testWidgets('tapping my own emoji again takes it off', (tester) async {
      String? picked = 'none';
      await openMenu(
        tester,
        [reply],
        onEmoji: (e) => picked = e,
        myEmoji: '❤️',
      );
      await tester.tap(find.byKey(const Key('emoji-quick-❤️')));
      await tester.pumpAndSettle();
      expect(picked, isNull);
    });
  });

  group('menuExtrasOf', () {
    testWidgets("gives the rows of the bubble the key is on", (tester) async {
      final key = GlobalKey();
      await tester.pumpWidget(_Extras(key: key));
      expect([for (final a in menuExtrasOf(key)) a.label], ['Replay']);
    });

    testWidgets('nothing for a bubble that adds no rows, or none on screen', (
      tester,
    ) async {
      final key = GlobalKey();
      await tester.pumpWidget(SizedBox(key: key));
      expect(menuExtrasOf(key), isEmpty);
      expect(menuExtrasOf(GlobalKey()), isEmpty);
      expect(menuExtrasOf(null), isEmpty);
    });
  });
}

/// A bubble with one row of its own, for [menuExtrasOf].
class _Extras extends StatefulWidget {
  const _Extras({super.key});

  @override
  State<_Extras> createState() => _ExtrasState();
}

class _ExtrasState extends State<_Extras> implements MessageMenuExtras {
  @override
  List<MessageAction> get menuExtras => [
    MessageAction(icon: Icons.replay, label: 'Replay', onTap: () {}),
  ];

  @override
  Widget build(BuildContext context) => const SizedBox();
}

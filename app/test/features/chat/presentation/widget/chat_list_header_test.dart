// The Chats tab header (large title, New group, search) and its filter
// pills, from the visual refresh.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/presentation/widget/chat_filter_pill.dart';
import 'package:reacti_app/features/chat/presentation/widget/chat_list_header.dart';
import 'package:reacti_app/theme/app_theme.dart';

import '../../../../support/widget_harness.dart';

/// Pumps a header in [theme], recording the parent callbacks into [calls].
Future<void> _pumpHeader(
  WidgetTester tester, {
  required bool searching,
  required List<String> calls,
  ThemeData? theme,
}) => pumpInApp(
  tester,
  ChatListHeader(
    searching: searching,
    searchController: TextEditingController(),
    searchFocusNode: FocusNode(),
    onQueryChanged: (q) => calls.add('query:$q'),
    onToggleSearch: () => calls.add('toggle'),
    onNewGroup: () => calls.add('new group'),
  ),
  theme: theme ?? AppTheme.dark,
);

void main() {
  group('ChatListHeader', () {
    testWidgets('shows the large Chats title, in the theme text colour', (
      tester,
    ) async {
      await _pumpHeader(tester, searching: false, calls: []);

      final title = tester.widget<Text>(find.text(ChatListHeader.title));
      expect(title.style?.color, ReactiColors.dark.textPrimary);
      expect(title.style?.fontWeight, FontWeight.w700);
    });

    testWidgets('the title reads on light too', (tester) async {
      await _pumpHeader(
        tester,
        searching: false,
        calls: [],
        theme: AppTheme.light,
      );

      final title = tester.widget<Text>(find.text(ChatListHeader.title));
      expect(title.style?.color, ReactiColors.light.textPrimary);
    });

    testWidgets('"+" keeps its New group label and opens a group', (
      tester,
    ) async {
      final calls = <String>[];
      await _pumpHeader(tester, searching: false, calls: calls);

      // The lab journey finds the button by this exact semantic label.
      final plus = find.byWidgetPredicate(
        (w) => w is Icon && w.semanticLabel == 'New group',
      );
      expect(plus, findsOneWidget);
      await tester.tap(plus);
      expect(calls, ['new group']);
    });

    testWidgets('the search button toggles search', (tester) async {
      final calls = <String>[];
      await _pumpHeader(tester, searching: false, calls: calls);

      await tester.tap(find.byIcon(Icons.search_rounded));
      expect(calls, ['toggle']);
    });

    testWidgets('while searching: a field, a close button, no "+"', (
      tester,
    ) async {
      final calls = <String>[];
      await _pumpHeader(tester, searching: true, calls: calls);

      expect(find.text(ChatListHeader.title), findsNothing);
      expect(find.byIcon(Icons.close_rounded), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) => w is Icon && w.semanticLabel == 'New group',
        ),
        findsNothing,
      );

      await tester.enterText(find.byType(TextField), 'noa');
      expect(calls, ['query:noa']);
      await tester.tap(find.byIcon(Icons.close_rounded));
      expect(calls.last, 'toggle');
    });
  });

  group('ChatFilterPill', () {
    /// The fill of the pill's [Material].
    Color? fillOf(WidgetTester tester) =>
        tester
            .widget<Material>(
              find
                  .descendant(
                    of: find.byType(ChatFilterPill),
                    matching: find.byType(Material),
                  )
                  .first,
            )
            .color;

    testWidgets('selected is lime with black text', (tester) async {
      await pumpInApp(
        tester,
        ChatFilterPill(label: 'All', selected: true, onTap: () {}),
        theme: AppTheme.dark,
      );

      expect(fillOf(tester), ReactiColors.dark.brandFill);
      final label = tester.widget<Text>(find.text('All'));
      expect(label.style?.color, ReactiColors.dark.onBrandFill);
    });

    testWidgets('unselected is the card grey with a grey count', (
      tester,
    ) async {
      await pumpInApp(
        tester,
        ChatFilterPill(
          label: 'Unseen',
          selected: false,
          count: 3,
          onTap: () {},
        ),
        theme: AppTheme.dark,
      );

      expect(fillOf(tester), ReactiColors.dark.card);
      // The label stays findable on its own when a count follows it.
      expect(find.text('Unseen'), findsOneWidget);
      final count = tester.widget<Text>(find.text('3'));
      expect(count.style?.color, ReactiColors.dark.textSecondary);
    });

    testWidgets('no count when there is nothing to count', (tester) async {
      await pumpInApp(
        tester,
        ChatFilterPill(label: 'Unseen', selected: false, onTap: () {}),
        theme: AppTheme.dark,
      );
      expect(find.byType(Text), findsOneWidget);
    });

    testWidgets('a tap selects the filter', (tester) async {
      var taps = 0;
      await pumpInApp(
        tester,
        ChatFilterPill(label: 'Groups', selected: false, onTap: () => taps++),
        theme: AppTheme.dark,
      );
      await tester.tap(find.text('Groups'));
      expect(taps, 1);
    });
  });
}

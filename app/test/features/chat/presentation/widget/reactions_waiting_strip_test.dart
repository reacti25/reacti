// Unit tests for the group "reactions waiting" strip and the cluster card it
// sits in. The gate itself (when the strip shows, and what unlocks it) is
// covered by group_inbox_screen_patent_flow_test.dart.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/presentation/widget/group_reaction_cluster.dart';
import 'package:reacti_app/features/chat/presentation/widget/reactions_waiting_strip.dart';
import 'package:reacti_app/theme/app_theme.dart';

import '../../../../support/widget_harness.dart';

void main() {
  group('labels', () {
    test('counts one reaction in the singular', () {
      expect(ReactionsWaitingStrip.countLabel(1), '1 reaction waiting');
    });

    test('counts several reactions in the plural', () {
      expect(ReactionsWaitingStrip.countLabel(3), '3 reactions waiting');
    });

    test('names a photo by default and a video when it is one', () {
      expect(
        ReactionsWaitingStrip.hintLabel('image'),
        'Open the photo to see how everyone reacted',
      );
      expect(
        ReactionsWaitingStrip.hintLabel(null),
        'Open the photo to see how everyone reacted',
      );
      expect(
        ReactionsWaitingStrip.hintLabel('video'),
        'Open the video to see how everyone reacted',
      );
    });
  });

  group('strip', () {
    testWidgets('shows the count and the hint, and no image at all', (
      tester,
    ) async {
      await pumpInApp(
        tester,
        const ReactionsWaitingStrip(waiting: 2, mediaType: 'image'),
        theme: AppTheme.dark,
      );

      expect(find.text('2 reactions waiting'), findsOneWidget);
      expect(
        find.text('Open the photo to see how everyone reacted'),
        findsOneWidget,
      );
      // Locked reactions are never pictured: discs carry a lock glyph only.
      expect(find.byType(Image), findsNothing);
      expect(find.byIcon(Icons.lock_rounded), findsNWidgets(2));
    });

    testWidgets('caps the lock discs at three, however many wait', (
      tester,
    ) async {
      await pumpInApp(
        tester,
        const ReactionsWaitingStrip(waiting: 9),
        theme: AppTheme.dark,
      );

      expect(
        find.byIcon(Icons.lock_rounded),
        findsNWidgets(ReactionsWaitingStrip.maxDiscs),
      );
      expect(find.text('9 reactions waiting'), findsOneWidget);
    });
  });

  group('cluster', () {
    testWidgets('is a rounded card on the card grey with no accent rail', (
      tester,
    ) async {
      await pumpInApp(
        tester,
        const GroupReactionCluster(
          original: Text('original'),
          reactions: [Text('reaction')],
          footer: ReactionsWaitingStrip(waiting: 1),
        ),
        theme: AppTheme.dark,
      );

      final frame = tester.widget<Container>(
        find
            .ancestor(
              of: find.text('original'),
              matching: find.byType(Container),
            )
            .first,
      );
      final decoration = frame.decoration! as BoxDecoration;
      expect(decoration.color, ReactiColors.dark.card);
      expect(decoration.border, isNull);
      // The old lime rail was a ColoredBox along the left edge.
      expect(
        find.descendant(
          of: find.byType(GroupReactionCluster),
          matching: find.byType(ColoredBox),
        ),
        findsNothing,
      );
      expect(find.text('reaction'), findsOneWidget);
      expect(find.text('1 reaction waiting'), findsOneWidget);
    });

    testWidgets('lays the reactions two to a row, every cell the same width, '
        'under the original', (tester) async {
      Widget cell(String key) =>
          SizedBox(key: Key(key), height: 40, width: double.infinity);
      await pumpInApp(
        tester,
        GroupReactionCluster(
          original: const Text('original'),
          reactions: [cell('r1'), cell('r2'), cell('r3')],
        ),
      );

      final r1 = tester.getRect(find.byKey(const Key('r1')));
      final r2 = tester.getRect(find.byKey(const Key('r2')));
      final r3 = tester.getRect(find.byKey(const Key('r3')));
      // The first two side by side, the third starting the next row.
      expect(r2.top, r1.top);
      expect(r2.left, greaterThan(r1.right));
      expect(r3.top, greaterThan(r1.bottom));
      expect(r3.left, r1.left);
      // A row with one reaction keeps it at half width.
      expect(r3.width, r1.width);
      expect(r1.width, r2.width);
      expect(r1.top, greaterThan(tester.getRect(find.text('original')).bottom));
    });
  });
}

// Tests for the small dark pill on a photo, video or reaction (the time and
// status written on the media) and where it is placed.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/presentation/widget/media_meta_chip.dart';

import '../../../../support/widget_harness.dart';

void main() {
  testWidgets('white words on see-through black, with the trailing mark', (
    tester,
  ) async {
    await pumpInApp(
      tester,
      const MediaMetaChip(
        text: '18:41',
        trailing: SizedBox(key: Key('mark'), width: 6, height: 6),
      ),
    );

    expect(tester.widget<Text>(find.text('18:41')).style!.color, Colors.white);
    final box = tester.widget<Container>(
      find.byKey(const Key('media-meta-chip')),
    );
    expect((box.decoration! as BoxDecoration).color, MediaMetaChip.background);
    expect(find.byKey(const Key('mark')), findsOneWidget);
  });

  testWidgets('an empty text draws only the mark', (tester) async {
    await pumpInApp(
      tester,
      const MediaMetaChip(
        text: '',
        trailing: SizedBox(key: Key('mark'), width: 6, height: 6),
      ),
    );
    expect(find.byType(Text), findsNothing);
  });

  group('mediaCorner', () {
    Future<(Rect, Rect)> place(
      WidgetTester tester, {
      required bool isVideo,
    }) async {
      await pumpInApp(
        tester,
        Center(
          child: SizedBox(
            key: const Key('media'),
            width: 200,
            height: 150,
            child: Stack(
              children: [
                mediaCorner(
                  isVideo: isVideo,
                  child: const MediaMetaChip(text: '18:41'),
                ),
              ],
            ),
          ),
        ),
      );
      return (
        tester.getRect(find.byKey(const Key('media'))),
        tester.getRect(find.byType(MediaMetaChip)),
      );
    }

    testWidgets('a photo has it in the bottom right', (tester) async {
      final (media, chip) = await place(tester, isVideo: false);
      expect(chip.right, lessThan(media.right));
      expect(chip.center.dx, greaterThan(media.center.dx));
      expect(chip.center.dy, greaterThan(media.center.dy));
    });

    testWidgets('a video has it in the top right, clear of its play bar', (
      tester,
    ) async {
      final (media, chip) = await place(tester, isVideo: true);
      expect(chip.center.dx, greaterThan(media.center.dx));
      expect(chip.center.dy, lessThan(media.center.dy));
    });

    testWidgets('it never takes a tap from the media under it', (tester) async {
      await place(tester, isVideo: false);
      final nearest =
          find
              .ancestor(
                of: find.byType(MediaMetaChip),
                matching: find.byType(IgnorePointer),
              )
              .first;
      expect(tester.widget<IgnorePointer>(nearest).ignoring, isTrue);
    });

    testWidgets('a chip wider than a narrow photo stays inside it, its start '
        'kept and its end cut', (tester) async {
      await pumpInApp(
        tester,
        Center(
          child: SizedBox(
            key: const Key('media'),
            width: 80,
            height: 150,
            child: Stack(
              children: [
                mediaCorner(
                  isVideo: true,
                  child: const MediaMetaChip(text: 'Maya Cohen-Levi · 18:41'),
                ),
              ],
            ),
          ),
        ),
      );
      final media = tester.getRect(find.byKey(const Key('media')));
      final chip = tester.getRect(find.byType(MediaMetaChip));
      expect(chip.left, greaterThanOrEqualTo(media.left));
      expect(chip.right, lessThanOrEqualTo(media.right));
      expect(tester.takeException(), isNull);
    });
  });
}

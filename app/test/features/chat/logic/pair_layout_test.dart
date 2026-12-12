// Tests for PairLayout: where a media and the reaction to it sit in a box,
// on the "Watch together" screen and in the shared clip.

import 'dart:ui' show Offset, Rect, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/logic/pair_layout.dart';

/// A phone's room for the pair.
const _box = Size(390, 640);

void main() {
  test('tall media sits beside the face, in two equal halves that stand '
      'taller than the media alone would', () {
    final layout = PairLayout(box: _box, mediaAspect: 9 / 16);

    expect(layout.wide, isFalse);
    expect(layout.media.size, layout.reaction.size);
    expect(layout.media.top, layout.reaction.top);
    expect(layout.reaction.left - layout.media.right, 6);
    expect(layout.reaction.right, _box.width);
    // Uncut, a 9:16 half this wide would be 341 tall.
    expect(layout.media.height, closeTo(455.1, 0.1));
    // Three quarters of the media's width still shows.
    expect(layout.media.width / layout.media.height, closeTo(0.42, 0.01));
  });

  test('a tall photo that is not as narrow keeps 9:16 halves', () {
    final layout = PairLayout(box: _box, mediaAspect: 3 / 4);

    expect(layout.media.width / layout.media.height, closeTo(9 / 16, 0.001));
  });

  test('wide media keeps its shape on top and the face takes the rest', () {
    final layout = PairLayout(box: _box, mediaAspect: 16 / 9);

    expect(layout.wide, isTrue);
    expect(layout.media, const Rect.fromLTWH(0, 0, 390, 219.375));
    expect(layout.reaction.top, layout.media.bottom + 6);
    expect(layout.reaction.bottom, _box.height);
    expect(layout.reaction.width, _box.width);
  });

  test('a face recorded sideways is not stretched past its own shape', () {
    final layout = PairLayout(
      box: _box,
      mediaAspect: 16 / 9,
      reactionAspect: 16 / 9,
    );

    expect(layout.reaction.height, closeTo(219.375, 0.001));
    // The shorter pair sits in the middle of the box.
    expect(
      layout.media.top,
      closeTo(_box.height - layout.reaction.bottom, 0.001),
    );
  });

  test('nearly square wide media takes at most half the box', () {
    final layout = PairLayout(box: _box, mediaAspect: 1.01);

    expect(layout.media.height, (_box.height - 6) / 2);
    expect(layout.reaction.height, layout.media.height);
  });

  group('coverCrop', () {
    test('a picture of the same shape shows whole', () {
      expect(
        coverCrop(sourceAspect: 9 / 16, targetAspect: 9 / 16),
        const Rect.fromLTWH(0, 0, 1, 1),
      );
    });

    test('a tall face in a wide place keeps its middle by default', () {
      final kept = coverCrop(sourceAspect: 9 / 16, targetAspect: 9 / 8);

      expect(kept.width, 1);
      expect(kept.height, closeTo(0.5, 1e-9));
      expect(kept.top, closeTo(0.25, 1e-9));
    });

    test('the kept part moves to a face that sits low, and stops at the '
        "picture's edge", () {
      final low = coverCrop(
        sourceAspect: 9 / 16,
        targetAspect: 9 / 8,
        focus: const Offset(0.5, 0.7),
      );
      // Centred on the face: from 0.45 to 0.95 of the height.
      expect(low.top, closeTo(0.45, 1e-9));

      final lowest = coverCrop(
        sourceAspect: 9 / 16,
        targetAspect: 9 / 8,
        focus: const Offset(0.5, 0.95),
      );
      expect(lowest.bottom, closeTo(1, 1e-9));
    });

    test('a wide picture in a tall place loses its sides, around the face', () {
      final kept = coverCrop(
        sourceAspect: 16 / 9,
        targetAspect: 8 / 9,
        focus: const Offset(0.3, 0.5),
      );

      expect(kept.height, 1);
      expect(kept.width, closeTo(0.5, 1e-9));
      expect(kept.left, closeTo(0.05, 1e-9));
    });
  });

  test('the pair stays inside the box for any shapes', () {
    for (final box in [_box, const Size(320, 400), const Size(720, 976)]) {
      for (final media in [0.3, 9 / 16, 1.0, 1.01, 4 / 3, 16 / 9, 3.0]) {
        for (final face in [9 / 16, 3 / 4, 16 / 9]) {
          final layout = PairLayout(
            box: box,
            mediaAspect: media,
            reactionAspect: face,
          );
          final room = (Offset.zero & box).inflate(0.001);

          for (final rect in [layout.media, layout.reaction]) {
            expect(
              room.contains(rect.topLeft) && room.contains(rect.bottomRight),
              isTrue,
              reason: 'box $box media $media face $face',
            );
          }
          expect(layout.media.overlaps(layout.reaction), isFalse);
        }
      }
    }
  });
}

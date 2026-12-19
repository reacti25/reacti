// Tests for ClipRecipe: where the two halves and the mark sit in the shared
// clip's picture (720 wide, as tall as the pair needs, at most 1280), and the
// timing handed to the phone's video tool.

import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/logic/clip_recipe.dart';
import 'package:reacti_app/features/chat/logic/face_framing.dart';
import 'package:reacti_app/features/chat/logic/pair_timeline.dart';

const _timeline = PairTimeline(
  reaction: Duration(seconds: 20),
  media: Duration(seconds: 32),
  offsetMs: -300,
);

/// The whole picture of [recipe].
Rect _picture(ClipRecipe recipe) =>
    Rect.fromLTWH(0, 0, 720, recipe.height.toDouble());

/// Whether [inner] lies fully inside [outer].
bool _inside(Rect inner, Rect outer) =>
    inner.left >= outer.left &&
    inner.top >= outer.top &&
    inner.right <= outer.right &&
    inner.bottom <= outer.bottom;

void main() {
  test('tall media shows whole beside the face, in a frame shaped to the '
      'pair', () {
    final recipe = ClipRecipe(mediaAspect: 9 / 16, timeline: _timeline);

    // Nearly square: no empty bands above and below the pair.
    expect(recipe.height, 704);
    expect(recipe.media, const Rect.fromLTWH(0, 1, 359, 638));
    expect(recipe.reaction, const Rect.fromLTWH(361, 1, 359, 638));
    // The media's own 9:16 shape: nothing of it is cut.
    expect(recipe.media.width / recipe.media.height, closeTo(9 / 16, 0.002));
    // The mark is right under the pair, across the picture.
    expect(recipe.mark, const Rect.fromLTWH(0, 639, 720, 64));
  });

  test('a tall photo of any shape keeps all of itself', () {
    for (final aspect in [0.4, 9 / 16, 3 / 4, 1.0]) {
      final recipe = ClipRecipe(mediaAspect: aspect, timeline: _timeline);

      final shown = recipe.media.width / recipe.media.height;
      expect(shown, closeTo(aspect, 0.005), reason: 'aspect $aspect');
      expect(recipe.height % 16, 0, reason: 'encoders take multiples of 16');
    }
  });

  test('a square photo counts as tall', () {
    final recipe = ClipRecipe(mediaAspect: 1, timeline: _timeline);

    expect(recipe.media.top, recipe.reaction.top);
    expect(recipe.media.right, lessThan(recipe.reaction.left));
  });

  test('wide media sits above the face, both across the picture', () {
    final recipe = ClipRecipe(mediaAspect: 16 / 9, timeline: _timeline);

    expect(recipe.media, const Rect.fromLTWH(0, 120, 720, 405));
    expect(recipe.reaction, const Rect.fromLTWH(0, 527, 720, 569));
    expect(recipe.mark.top, recipe.reaction.bottom);
  });

  test('everything stays inside the picture for any shape of media', () {
    for (final aspect in [0.3, 9 / 16, 1.0, 1.01, 4 / 3, 16 / 9, 3.0]) {
      final recipe = ClipRecipe(mediaAspect: aspect, timeline: _timeline);

      expect(recipe.height, lessThanOrEqualTo(1280));
      for (final rect in [recipe.media, recipe.reaction, recipe.mark]) {
        expect(
          _inside(rect, _picture(recipe)),
          isTrue,
          reason: 'aspect $aspect',
        );
      }
      expect(recipe.media.overlaps(recipe.reaction), isFalse);
      expect(recipe.mark.overlaps(recipe.reaction), isFalse);
    }
  });

  test('wide media keeps a 9:16 picture with room for a story\'s buttons', () {
    for (final aspect in [1.01, 4 / 3, 16 / 9, 3.0]) {
      final recipe = ClipRecipe(mediaAspect: aspect, timeline: _timeline);

      expect(recipe.height, 1280);
      expect(recipe.media.top, greaterThanOrEqualTo(120), reason: '$aspect');
      expect(recipe.mark.bottom, lessThanOrEqualTo(1160), reason: '$aspect');
    }
  });

  test('the map carries the picture, the rects and the timing rule', () {
    final map = ClipRecipe(mediaAspect: 9 / 16, timeline: _timeline).toMap();

    expect(map['width'], 720);
    expect(map['height'], 704);
    expect(map['media'], [0, 1, 359, 638]);
    expect(map['reaction'], [361, 1, 359, 638]);
    expect(map['mark'], [0, 639, 720, 64]);
    expect(map['markText'], 'reacti.io');
    // The camera ran 0.3 s before the media appeared: that part is skipped.
    expect(map['reactionStartMs'], 300);
    expect(map['mediaStartMs'], 0);
    expect(map['lengthMs'], 19700);
    // The end card's time, and the whole face: a 9:16 face fills a 9:16
    // half bar a hair of rounding.
    expect(map['endCardMs'], 1500);
    final kept = map['reactionCrop']! as List<double>;
    expect(kept[0], closeTo(0, 0.001));
    expect(kept[1], closeTo(0, 0.001));
    expect(kept[2], closeTo(1, 0.001));
    expect(kept[3], closeTo(1, 0.001));
  });

  test('under wide media the face is cut around where it is', () {
    final middle = ClipRecipe(mediaAspect: 16 / 9, timeline: _timeline);
    final low = ClipRecipe(
      mediaAspect: 16 / 9,
      timeline: _timeline,
      // A face that stays low in the reaction's picture.
      reactionFraming: FaceFraming.fromRaw([
        6,
        for (var i = 0; i < 6; i++) ...[i * 500, 0.2, 0.55, 0.6, 0.4],
      ]),
    );

    // The face's place is wider than the face: some height is cut away.
    expect(middle.reactionCrop.height, lessThan(1));
    expect(middle.reactionCrop.center.dy, closeTo(0.5, 1e-9));
    expect(low.reactionCrop.top, greaterThan(middle.reactionCrop.top));
    expect(low.reactionCrop.bottom, lessThanOrEqualTo(1));
    // Only the cut moves; the place in the clip's picture does not.
    expect(low.reaction, middle.reaction);
  });

  test('a media that was already running starts where it was', () {
    final map =
        ClipRecipe(
          mediaAspect: 9 / 16,
          timeline: const PairTimeline(
            reaction: Duration(seconds: 5),
            media: Duration(seconds: 30),
            offsetMs: 1200,
          ),
        ).toMap();

    expect(map['reactionStartMs'], 0);
    expect(map['mediaStartMs'], 1200);
    expect(map['lengthMs'], 5000);
  });
}

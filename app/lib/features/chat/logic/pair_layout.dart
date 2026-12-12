// Where a media and the reaction to it sit, as big as the room allows.
//
// One rule for the "Watch together" screen and for the shared clip
// ([ClipRecipe]), so the clip looks like what was on screen.
//
// Plan: docs/PLAN-watch-together-2026-12-10.md, steps 1.4 and 2.1.

import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

/// The two halves of a pair inside a box.
///
/// Tall media sits beside the face, wide media above it. The halves are
/// filled edge to edge (cut, never squeezed), so their shape decides how
/// much of each picture shows:
///
/// * beside: both halves share one shape, a little narrower than the media
///   so the pair stands taller. At least [_kept] of the media's width shows.
/// * above: the media keeps its own shape (up to half the box), and the face
///   takes what is left below it, up to its own shape.
///
/// ```dart
/// final layout = PairLayout(box: const Size(390, 640), mediaAspect: 9 / 16);
/// layout.media; // Rect.fromLTWH(0, 92.4, 192, 455.1)
/// layout.reaction; // Rect.fromLTWH(198, 92.4, 192, 455.1)
/// ```
class PairLayout {
  /// Lays out a pair in [box] for media and a reaction whose width over
  /// height are [mediaAspect] and [reactionAspect], [gap] apart.
  PairLayout({
    required Size box,
    required double mediaAspect,
    double reactionAspect = 9 / 16,
    double gap = 6,
  }) : wide = mediaAspect > 1 {
    if (wide) {
      final mediaHeight = math.min(
        box.width / mediaAspect.clamp(1.0, 16 / 9),
        (box.height - gap) / 2,
      );
      final faceHeight = math.min(
        box.height - gap - mediaHeight,
        box.width / reactionAspect,
      );
      final top = (box.height - mediaHeight - gap - faceHeight) / 2;
      media = Rect.fromLTWH(0, top, box.width, mediaHeight);
      reaction = Rect.fromLTWH(
        0,
        top + mediaHeight + gap,
        box.width,
        faceHeight,
      );
    } else {
      final half = (box.width - gap) / 2;
      final shape = (mediaAspect * _kept).clamp(_narrowest, 9 / 16);
      final height = math.min(box.height, half / shape);
      final top = (box.height - height) / 2;
      media = Rect.fromLTWH(0, top, half, height);
      reaction = Rect.fromLTWH(half + gap, top, half, height);
    }
  }

  /// How much of a tall media's width always shows beside the face.
  static const double _kept = 0.75;

  /// The narrowest a half gets: [_kept] of a 9:16 picture.
  static const double _narrowest = 9 / 16 * _kept;

  /// Whether the media sits above the face (otherwise beside it).
  final bool wide;

  /// Where the photo or video sits, from the box's top-left corner.
  late final Rect media;

  /// Where the reaction sits.
  late final Rect reaction;
}

/// The part of a picture that shows when it fills a place of another shape
/// edge to edge: what is left after the cut, as fractions of the picture
/// (0 to 1, from its top-left corner).
///
/// [sourceAspect] and [targetAspect] are width over height of the picture
/// and of the place. The kept part is centred on [focus] (fractions of the
/// picture, by default its middle) as far as the picture's edges allow, so
/// a face that sits low in its frame is not cut at the chin.
///
/// ```dart
/// // A tall 9:16 face in a square place: 56% of its height shows.
/// coverCrop(sourceAspect: 9 / 16, targetAspect: 1);
/// // Rect.fromLTWH(0, 0.22, 1, 0.56), the middle
/// coverCrop(
///   sourceAspect: 9 / 16,
///   targetAspect: 1,
///   focus: const Offset(0.5, 0.7),
/// ); // Rect.fromLTWH(0, 0.42, 1, 0.56), around the face
/// ```
Rect coverCrop({
  required double sourceAspect,
  required double targetAspect,
  Offset focus = const Offset(0.5, 0.5),
}) {
  // A picture wider than its place loses its sides; a taller one, its top
  // and bottom.
  final wider = sourceAspect > targetAspect;
  final width = wider ? targetAspect / sourceAspect : 1.0;
  final height = wider ? 1.0 : sourceAspect / targetAspect;
  return Rect.fromLTWH(
    (focus.dx - width / 2).clamp(0.0, 1 - width),
    (focus.dy - height / 2).clamp(0.0, 1 - height),
    width,
    height,
  );
}

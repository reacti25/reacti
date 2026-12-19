// The recipe of the shared clip: one video holding a media and the
// reaction to it, laid out as "watch together" shows them.
//
// Written once here and handed to each phone's own video tool (iPhone:
// ios/Runner/ClipMaker.swift, Android: ClipMaker.kt beside MainActivity.kt),
// so the clip looks the same on both and its timing is the screen's
// ([PairTimeline]).
//
// Plan: docs/PLAN-watch-together-2026-12-10.md, step 2.1.

import 'dart:math' as math;
import 'dart:ui' show Rect, Size;

import 'face_framing.dart';
import 'pair_layout.dart';
import 'pair_timeline.dart';

/// Where each half sits in the clip's picture, and which part of each file
/// plays.
///
/// The picture is [width] pixels wide and shaped to the pair, so neither
/// the media nor the face shrinks to fit a frame of another shape:
///
/// * tall media: the media shows WHOLE, in its own shape, beside the face,
///   which takes the same shape (cut around the face, so only background is
///   lost). The picture is just as tall as that pair plus the band, near
///   square for a 9:16 video. Other apps show such a clip whole, also as the
///   small picture in a chat.
/// * wide media: a 9:16 picture, the media whole on top and the face below
///   ([PairLayout]), with the top and bottom kept empty for other apps'
///   own buttons over a story.
///
/// Right under the pair a thin band shows [markText]. After the pair the
/// clip holds one still picture for [endCardMs]
/// (lib/helpers/clip_end_card.dart).
///
/// ```dart
/// final recipe = ClipRecipe(mediaAspect: 9 / 16, timeline: timeline);
/// recipe.height; // 704
/// recipe.media; // Rect.fromLTWH(0, 1, 359, 638)
/// recipe.reaction; // Rect.fromLTWH(361, 1, 359, 638)
/// ```
class ClipRecipe {
  /// Lays out the pair for media and a reaction whose width over height are
  /// [mediaAspect] and [reactionAspect], timed by [timeline]. The reaction is
  /// cut around its face as [reactionFraming] says, with one still frame for
  /// the whole clip; null cuts around the middle.
  ClipRecipe({
    required double mediaAspect,
    required this.timeline,
    double reactionAspect = 9 / 16,
    FaceFraming? reactionFraming,
  }) {
    final wide = mediaAspect > 1;
    // Wide media keeps the story margins; a tall pair fills its own frame.
    final margin = wide ? _margin : 0.0;
    final layout = PairLayout(
      box: Size(width.toDouble(), maxHeight - 2 * margin - _band),
      mediaAspect: mediaAspect,
      reactionAspect: reactionAspect,
      gap: _gap,
      // Only a tall pair reads this; wide media always shows whole.
      kept: 1,
    );
    final pairHeight = layout.reaction.bottom - layout.media.top;
    height = wide ? maxHeight : _frameHeight(pairHeight + _band);
    // The pair's top in the picture: under the margin, or in a tall frame
    // the few pixels the rounding added, split above and below.
    final top =
        wide ? margin + layout.media.top : (height - _band - pairHeight) / 2;
    final shift = top - layout.media.top;
    media = _whole(layout.media.translate(0, shift));
    reaction = _whole(layout.reaction.translate(0, shift));
    mark = Rect.fromLTWH(0, reaction.bottom, width.toDouble(), _band);
    final place = reaction.width / reaction.height;
    reactionCrop =
        reactionFraming?.still(
          sourceAspect: reactionAspect,
          targetAspect: place,
        ) ??
        coverCrop(sourceAspect: reactionAspect, targetAspect: place);
  }

  /// The clip's picture width, in pixels: small enough to make quickly and
  /// to send anywhere.
  static const int width = 720;

  /// The tallest the picture gets: 9:16 at [width].
  static const int maxHeight = 1280;

  /// What the band under the pair says. Apps that drop a share's text keep
  /// the video, so the address anyone can type is in the picture itself.
  static const String markText = 'reacti.io';

  /// How long the clip holds its last picture, the end card, after the pair.
  /// Long enough to read two short lines, short enough not to be skipped.
  static const int endCardMs = 1500;

  /// Height of the band that holds [markText].
  static const double _band = 64;

  /// The room left empty above and below, for other apps' own buttons.
  static const double _margin = 120;

  /// The dark line between the two halves.
  static const double _gap = 2;

  /// The timing of the pair; the same rule the screen plays by.
  final PairTimeline timeline;

  /// The clip's picture height, in pixels (see the class doc).
  late final int height;

  /// Where the photo or video sits, in the picture's pixels.
  late final Rect media;

  /// Where the reaction sits.
  late final Rect reaction;

  /// The band right under the pair, for [markText].
  late final Rect mark;

  /// The part of the reaction's picture that fills [reaction], as fractions
  /// of that picture ([coverCrop]).
  late final Rect reactionCrop;

  /// The recipe as the phone's video tool reads it: each rect as
  /// `[left, top, width, height]` from the top-left corner, times in
  /// milliseconds. `reactionCrop` alone is in fractions of the reaction's own
  /// picture, not in pixels.
  Map<String, Object?> toMap() => {
    'width': width,
    'height': height,
    'media': _list(media),
    'reaction': _list(reaction),
    'mark': _list(mark),
    'markText': markText,
    'reactionStartMs': timeline.reactionAt(Duration.zero).inMilliseconds,
    'mediaStartMs': timeline.mediaAt(Duration.zero).inMilliseconds,
    'lengthMs': timeline.length.inMilliseconds,
    'reactionCrop': [
      reactionCrop.left,
      reactionCrop.top,
      reactionCrop.width,
      reactionCrop.height,
    ],
    'endCardMs': endCardMs,
  };

  /// A picture height holding [needed] pixels: rounded up to a multiple of
  /// 16, which every phone's video encoder takes, and at most [maxHeight].
  static int _frameHeight(double needed) =>
      math.min(maxHeight, (needed / 16).ceil() * 16);

  /// [rect] on whole pixels.
  static Rect _whole(Rect rect) => Rect.fromLTWH(
    rect.left.roundToDouble(),
    rect.top.roundToDouble(),
    rect.width.roundToDouble(),
    rect.height.roundToDouble(),
  );

  static List<int> _list(Rect rect) => [
    rect.left.toInt(),
    rect.top.toInt(),
    rect.width.toInt(),
    rect.height.toInt(),
  ];
}

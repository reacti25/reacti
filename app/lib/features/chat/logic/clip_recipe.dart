// The recipe of the shared clip: one tall video holding a media and the
// reaction to it, laid out as "watch together" shows them.
//
// Written once here and handed to each phone's own video tool (iPhone:
// ios/Runner/ClipMaker.swift, Android: ClipMaker.kt beside MainActivity.kt),
// so the clip looks the same on both and its timing is the screen's
// ([PairTimeline]).
//
// Plan: docs/PLAN-watch-together-2026-12-10.md, step 2.1.

import 'dart:ui' show Rect, Size;

import 'face_framing.dart';
import 'pair_layout.dart';
import 'pair_timeline.dart';

/// Where each half sits in the clip's picture, and which part of each file
/// plays.
///
/// The picture is a tall 9:16 frame of [width] by [height] pixels. The pair
/// sits in its middle as on screen ([PairLayout]): tall media beside the
/// face, wide media above it. Right under the pair a thin band shows
/// [markText]. The top and bottom of the frame stay empty: that is where
/// other apps put their own buttons over a story. After the pair the clip
/// holds one still picture for [endCardMs] (lib/helpers/clip_end_card.dart).
///
/// ```dart
/// final recipe = ClipRecipe(mediaAspect: 9 / 16, timeline: timeline);
/// recipe.media; // Rect.fromLTWH(0, 183, 359, 851)
/// recipe.reaction; // Rect.fromLTWH(361, 183, 359, 851)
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
    final layout = PairLayout(
      box: Size(width.toDouble(), height - 2 * _margin - _band),
      mediaAspect: mediaAspect,
      reactionAspect: reactionAspect,
      gap: _gap,
    );
    media = _whole(layout.media.translate(0, _margin));
    reaction = _whole(layout.reaction.translate(0, _margin));
    mark = Rect.fromLTWH(0, reaction.bottom, width.toDouble(), _band);
    final place = reaction.width / reaction.height;
    reactionCrop =
        reactionFraming?.still(
          sourceAspect: reactionAspect,
          targetAspect: place,
        ) ??
        coverCrop(sourceAspect: reactionAspect, targetAspect: place);
  }

  /// The clip's picture, in pixels: 9:16, small enough to make quickly and
  /// to send anywhere.
  static const int width = 720;

  /// See [width].
  static const int height = 1280;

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

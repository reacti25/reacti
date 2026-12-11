// The recipe of the shared clip: one tall video holding a media and the
// reaction to it, laid out as "watch together" shows them.
//
// Written once here and handed to each phone's own video tool (iPhone:
// ios/Runner/ClipMaker.swift, Android: ClipMaker.kt beside MainActivity.kt),
// so the clip looks the same on both and its timing is the screen's
// ([PairTimeline]).
//
// Plan: docs/PLAN-watch-together-2026-12-10.md, step 2.1.

import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'pair_timeline.dart';

/// Where each half sits in the clip's picture, and which part of each file
/// plays.
///
/// The picture is a tall 9:16 frame of [width] by [height] pixels. The pair
/// sits in its middle as on screen: tall media beside the face, wide media
/// above it. Right under the pair a thin band shows [markText], inside the
/// part of a story that other apps do not cover with their own buttons.
///
/// ```dart
/// final recipe = ClipRecipe(mediaAspect: 9 / 16, timeline: timeline);
/// recipe.media; // Rect.fromLTWH(0, 288, 359, 640)
/// recipe.reaction; // Rect.fromLTWH(361, 288, 359, 640)
/// ```
class ClipRecipe {
  /// Lays out the pair for media whose width over height is [mediaAspect],
  /// timed by [timeline].
  ClipRecipe({required double mediaAspect, required this.timeline}) {
    final wide = mediaAspect > 1;
    // The pair's block, in the screen's own proportions.
    final shape = mediaAspect.clamp(1.0, 16 / 9);
    final heightPerWidth = wide ? 1 / shape + 3 / 4 : 8 / 9;
    final blockWidth = math.min(
      width.toDouble(),
      (height - _band - (wide ? _gap : 0)) / heightPerWidth,
    );
    final blockHeight = blockWidth * heightPerWidth + (wide ? _gap : 0);
    final left = (width - blockWidth) / 2;
    final top = (height - blockHeight - _band) / 2;
    if (wide) {
      final mediaHeight = blockWidth / shape;
      media = _whole(left, top, blockWidth, mediaHeight);
      reaction = _whole(
        left,
        top + mediaHeight + _gap,
        blockWidth,
        blockWidth * 3 / 4,
      );
    } else {
      final half = (blockWidth - _gap) / 2;
      media = _whole(left, top, half, blockHeight);
      reaction = _whole(left + half + _gap, top, half, blockHeight);
    }
    mark = _whole(0, top + blockHeight, width.toDouble(), _band);
  }

  /// The clip's picture, in pixels: 9:16, small enough to make quickly and
  /// to send anywhere.
  static const int width = 720;

  /// See [width].
  static const int height = 1280;

  /// What the band under the pair says. Apps that drop a share's text keep
  /// the video, so the address anyone can type is in the picture itself.
  static const String markText = 'reacti.io';

  /// Height of the band that holds [markText].
  static const double _band = 64;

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

  /// The recipe as the phone's video tool reads it: each rect as
  /// `[left, top, width, height]` from the top-left corner, times in
  /// milliseconds.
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
  };

  /// A rect on whole pixels.
  static Rect _whole(double left, double top, double width, double height) =>
      Rect.fromLTWH(
        left.roundToDouble(),
        top.roundToDouble(),
        width.roundToDouble(),
        height.roundToDouble(),
      );

  static List<int> _list(Rect rect) => [
    rect.left.toInt(),
    rect.top.toInt(),
    rect.width.toInt(),
    rect.height.toInt(),
  ];
}

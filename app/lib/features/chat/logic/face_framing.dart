import 'dart:math' as math;
import 'dart:ui';

import 'pair_layout.dart';

/// How to film a reaction so the face is in the picture: the cameraman.
///
/// A reaction is recorded with no picture of oneself on screen, so the face
/// is often high in the frame, off to a side or small. The phone's face
/// finder looks at the whole reaction once (twice a second) and this class
/// turns what it saw into the part of the picture to show at each moment:
/// centred on the face, moved in when the face is small, following slowly
/// when the face moves and perfectly still when it does not.
///
/// It is plain arithmetic with no Flutter widgets and no phone code, so
/// iPhone and Android frame alike and the rules are tested without a phone.
///
/// ```dart
/// final framing = FaceFraming.fromRaw(answerOfTheFaceFinder);
/// final part = framing?.cropAt(
///   position,
///   sourceAspect: video.aspectRatio,
///   targetAspect: 1, // the circle
/// );
/// ```
class FaceFraming {
  FaceFraming._(
    this._path,
    this._faceWidth,
    this._faceHeight, {
    required bool mayMoveIn,
  }) : _mayMoveIn = mayMoveIn;

  /// Builds the framing from the face finder's answer, or null when it saw
  /// too little of a face to trust (the picture then keeps its middle).
  ///
  /// [raw] is `[looked, t, left, top, width, height, t, left, ...]`: how many
  /// moments were looked at, then one group of five for each moment that
  /// showed a face: the time in milliseconds and the face's box in fractions
  /// of the upright picture from its top-left corner.
  static FaceFraming? fromRaw(List<num> raw) {
    if (raw.isEmpty) return null;
    final looked = raw.first.toInt();
    final seen = <_Sighting>[
      for (var i = 1; i + 4 < raw.length; i += 5)
        _Sighting(
          raw[i].toDouble(),
          raw[i + 1] + raw[i + 3] / 2,
          raw[i + 2] + raw[i + 4] / 2,
          raw[i + 3].toDouble(),
          raw[i + 4].toDouble(),
        ),
    ]..sort((a, b) => a.atMs.compareTo(b.atMs));
    // A face in a moment or two of a whole reaction is more likely a poster
    // or a pattern than the person.
    if (seen.length < _fewest || seen.length < looked * _leastShare) {
      return null;
    }
    final steady = _withoutOddOnes(seen);
    return FaceFraming._(
      _calm(_smooth(steady)),
      _high(steady.map((s) => s.width)),
      _high(steady.map((s) => s.height)),
      mayMoveIn: seen.length >= looked * _shareToMoveIn,
    );
  }

  /// A face must show in at least this many moments.
  static const int _fewest = 3;

  /// A face must show in at least this share of the moments looked at.
  static const double _leastShare = 0.15;

  /// The cameraman only moves in on a face that shows in at least this
  /// share of the moments. A face seen for a while and then gone is still
  /// centred, but moving in would leave a close-up of an empty spot.
  static const double _shareToMoveIn = 0.5;

  /// How much of the frame's height the face takes when there is room to
  /// move in: a portrait, head and a little shoulder.
  static const double _faceShare = 0.42;

  /// The face is never wider than this share of the frame.
  static const double _widestShare = 0.6;

  /// A face with a little air around it is this many times its own size.
  static const double _withMargin = 1.3;

  /// The closest the cameraman moves in. Reactions are recorded small, and
  /// past this a face is more blur than face.
  static const double _closest = 2;

  /// The path is smoothed over this long to each side, in milliseconds.
  static const double _reachMs = 1500;

  /// A face that wanders less than this (in fractions of the picture) is
  /// filmed from one still point.
  static const double _wander = 0.08;

  /// Where the middle of the frame goes over time; one point when the face
  /// stays put.
  final List<_Point> _path;

  /// The face's size in fractions of the picture, taken from its larger
  /// sightings so the face also fits when it comes nearest.
  final double _faceWidth, _faceHeight;

  /// Whether the face shows for long enough to move in on it.
  final bool _mayMoveIn;

  /// The part of the picture to show [at] this moment of the reaction, in
  /// fractions of the picture. [sourceAspect] is the video's width over
  /// height and [targetAspect] that of the place it is shown in; the part
  /// has the shape of that place and never leaves the picture.
  Rect cropAt(
    Duration at, {
    required double sourceAspect,
    required double targetAspect,
  }) => _around(
    _middleAt(at.inMilliseconds.toDouble()),
    sourceAspect,
    targetAspect,
  );

  /// One part of the picture for the whole reaction, for places that cannot
  /// move the frame (the shared clip). When the face moves about, the part
  /// is wide enough to hold the face wherever it goes, as far as the picture
  /// allows.
  Rect still({required double sourceAspect, required double targetAspect}) {
    final xs = _path.map((p) => p.x), ys = _path.map((p) => p.y);
    final left = xs.reduce(math.min), right = xs.reduce(math.max);
    final top = ys.reduce(math.min), bottom = ys.reduce(math.max);
    return _around(
      Offset((left + right) / 2, (top + bottom) / 2),
      sourceAspect,
      targetAspect,
      holding: Size(right - left, bottom - top),
    );
  }

  /// The frame around [middle]: as big as the plain fill, or smaller (moved
  /// in) when the face is small, and pushed back inside the picture. A frame
  /// that stays put while the face moves is given the stretch the face
  /// travels as [holding], and is big enough for the face at both ends.
  Rect _around(
    Offset middle,
    double sourceAspect,
    double targetAspect, {
    Size holding = Size.zero,
  }) {
    final fill = coverCrop(
      sourceAspect: sourceAspect,
      targetAspect: targetAspect,
    );
    final fillWidth = fill.width, fillHeight = fill.height;
    final wantedWidth = math.max(
      _faceWidth / _widestShare,
      holding.width + _faceWidth * _withMargin,
    );
    final wantedHeight = math.max(
      _faceHeight / _faceShare,
      holding.height + _faceHeight * _withMargin,
    );
    final height =
        _mayMoveIn
            ? math
                .max(wantedHeight, wantedWidth * fillHeight / fillWidth)
                .clamp(fillHeight / _closest, fillHeight)
            : fillHeight;
    final width = height * fillWidth / fillHeight;
    return Rect.fromLTWH(
      (middle.dx - width / 2).clamp(0.0, 1 - width),
      (middle.dy - height / 2).clamp(0.0, 1 - height),
      width,
      height,
    );
  }

  /// Where the middle of the frame is at [ms], gliding between the points
  /// of the path and holding the first and last beyond its ends.
  Offset _middleAt(double ms) {
    if (ms <= _path.first.atMs) return _path.first.offset;
    for (var i = 1; i < _path.length; i++) {
      final next = _path[i];
      if (ms > next.atMs) continue;
      final before = _path[i - 1];
      final along = (ms - before.atMs) / (next.atMs - before.atMs);
      return Offset.lerp(before.offset, next.offset, along)!;
    }
    return _path.last.offset;
  }

  /// [seen] with each sighting replaced by the middle one of itself and its
  /// two neighbours, so a single wrong sighting does not pull the picture.
  static List<_Sighting> _withoutOddOnes(List<_Sighting> seen) =>
      List.generate(seen.length, (i) {
        final from = math.min(math.max(i - 1, 0), seen.length - 3);
        final three = seen.sublist(from, from + 3);
        return _Sighting(
          seen[i].atMs,
          _middle(three.map((s) => s.x)),
          _middle(three.map((s) => s.y)),
          _middle(three.map((s) => s.width)),
          _middle(three.map((s) => s.height)),
        );
      });

  /// The path of the face's middle, each point averaged with those up to
  /// [_reachMs] before and after it, nearer ones counting more. Looking both
  /// ways in time makes the frame start moving a moment before the face
  /// does, instead of chasing it.
  static List<_Point> _smooth(List<_Sighting> seen) =>
      seen.map((here) {
        var x = 0.0, y = 0.0, weights = 0.0;
        for (final other in seen) {
          final weight = 1 - (other.atMs - here.atMs).abs() / _reachMs;
          if (weight <= 0) continue;
          x += other.x * weight;
          y += other.y * weight;
          weights += weight;
        }
        return _Point(here.atMs, x / weights, y / weights);
      }).toList();

  /// [path] itself when the face moves about, or its one middle point when
  /// the face stays put: a still picture is calmer than a trembling one.
  static List<_Point> _calm(List<_Point> path) {
    final xs = path.map((p) => p.x), ys = path.map((p) => p.y);
    final still =
        xs.reduce(math.max) - xs.reduce(math.min) <= _wander &&
        ys.reduce(math.max) - ys.reduce(math.min) <= _wander;
    return still ? [_Point(0, _middle(xs), _middle(ys))] : path;
  }

  /// The middle value of [values] (the median).
  static double _middle(Iterable<double> values) {
    final sorted = values.toList()..sort();
    return sorted[sorted.length ~/ 2];
  }

  /// A value near the top of [values] (four fifths of the way up).
  static double _high(Iterable<double> values) {
    final sorted = values.toList()..sort();
    return sorted[((sorted.length - 1) * 0.8).round()];
  }
}

/// A face seen at one moment: when, the middle of its box and its size, in
/// fractions of the picture.
class _Sighting {
  const _Sighting(this.atMs, this.x, this.y, this.width, this.height);
  final double atMs, x, y, width, height;
}

/// Where the middle of the frame is at one moment.
class _Point {
  const _Point(this.atMs, this.x, this.y);
  final double atMs, x, y;

  /// The point as an [Offset].
  Offset get offset => Offset(x, y);
}

import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/logic/face_framing.dart';

/// The face finder's answer for a face of [size] whose middle is at
/// [middles], one sighting every half second, out of [looked] moments
/// (all of them unless said).
List<double> _answer(
  List<Offset> middles, {
  Size size = const Size(0.5, 0.4),
  int? looked,
}) => [
  (looked ?? middles.length).toDouble(),
  for (final (i, middle) in middles.indexed) ...[
    i * 500.0,
    middle.dx - size.width / 2,
    middle.dy - size.height / 2,
    size.width,
    size.height,
  ],
];

/// A reaction recorded upright by an iPhone: three wide, four tall.
const double _phone = 3 / 4;

void main() {
  /// The frame for the round reaction circle at [ms].
  Rect circleAt(FaceFraming framing, int ms) => framing.cropAt(
    Duration(milliseconds: ms),
    sourceAspect: _phone,
    targetAspect: 1,
  );

  group('FaceFraming', () {
    test(
      'a face high in the picture is centred as far as the picture goes',
      () {
        final framing =
            FaceFraming.fromRaw(
              _answer(List.filled(10, const Offset(0.5, 0.2))),
            )!;
        final part = circleAt(framing, 1000);
        // The circle shows the whole width; the face is big, so no moving in.
        expect(part.width, 1);
        expect(part.height, closeTo(0.75, 1e-9));
        // Centring the face would need a frame starting above the picture; it
        // stops at the top edge instead of showing nothing.
        expect(part.top, 0);
      },
    );

    test('a face low in the picture pulls the frame down', () {
      final framing =
          FaceFraming.fromRaw(
            _answer(List.filled(10, const Offset(0.5, 0.7))),
          )!;
      final part = circleAt(framing, 0);
      expect(part.center.dy, closeTo(0.7, 0.08));
      expect(part.bottom, lessThanOrEqualTo(1));
    });

    test('a small face is moved in on, and ends up in the middle', () {
      final framing =
          FaceFraming.fromRaw(
            _answer(
              List.filled(10, const Offset(0.3, 0.4)),
              size: const Size(0.24, 0.18),
            ),
          )!;
      final part = circleAt(framing, 0);
      // The face takes about 42% of the frame's height.
      expect(part.height, closeTo(0.18 / 0.42, 1e-9));
      // The frame is still the circle's shape, in pixels.
      expect(part.width * _phone, closeTo(part.height, 1e-9));
      expect(part.center.dx, closeTo(0.3, 1e-9));
      expect(part.center.dy, closeTo(0.4, 1e-9));
    });

    test('never moves in closer than twice', () {
      final framing =
          FaceFraming.fromRaw(
            _answer(
              List.filled(10, const Offset(0.5, 0.5)),
              size: const Size(0.04, 0.03),
            ),
          )!;
      expect(circleAt(framing, 0).height, closeTo(0.75 / 2, 1e-9));
    });

    test('a face that stays put is filmed from one still point', () {
      // It trembles a little, as every real answer does.
      final framing =
          FaceFraming.fromRaw(
            _answer([
              for (var i = 0; i < 12; i++)
                Offset(0.3 + (i.isEven ? 0.01 : -0.01), 0.4),
            ], size: const Size(0.16, 0.12)),
          )!;
      expect(circleAt(framing, 0), circleAt(framing, 3000));
      expect(circleAt(framing, 0), circleAt(framing, 6000));
    });

    test('a face that moves is followed, smoothly and without jumps', () {
      // Left for two seconds, a walk to the right, right for two seconds.
      final framing =
          FaceFraming.fromRaw(
            _answer([
              for (var i = 0; i < 5; i++) const Offset(0.25, 0.4),
              for (var i = 1; i <= 4; i++) Offset(0.25 + i * 0.1, 0.4),
              for (var i = 0; i < 5; i++) const Offset(0.65, 0.4),
            ], size: const Size(0.16, 0.12)),
          )!;
      expect(circleAt(framing, 0).center.dx, closeTo(0.25, 0.02));
      expect(circleAt(framing, 6500).center.dx, closeTo(0.65, 0.02));
      // It leads: already on its way before the face has finished moving.
      var before = circleAt(framing, 0).center.dx;
      for (var ms = 100; ms <= 6500; ms += 100) {
        final now = circleAt(framing, ms).center.dx;
        expect(now, greaterThanOrEqualTo(before - 1e-9), reason: 'at $ms');
        // Never more than a small step in a tenth of a second.
        expect(now - before, lessThan(0.03), reason: 'at $ms');
        before = now;
      }
    });

    test('one wrong sighting does not pull the picture', () {
      final middles = List.filled(12, const Offset(0.3, 0.4));
      middles[6] = const Offset(0.9, 0.9);
      final framing =
          FaceFraming.fromRaw(_answer(middles, size: const Size(0.16, 0.12)))!;
      expect(circleAt(framing, 3000).center.dx, closeTo(0.3, 1e-9));
      expect(circleAt(framing, 3000).center.dy, closeTo(0.4, 1e-9));
    });

    test('too little of a face is no framing at all', () {
      expect(FaceFraming.fromRaw(const []), isNull);
      expect(FaceFraming.fromRaw(const [12]), isNull);
      // Two sightings only.
      expect(
        FaceFraming.fromRaw(_answer(List.filled(2, const Offset(0.5, 0.5)))),
        isNull,
      );
      // Three sightings in forty moments: a poster, not the person.
      expect(
        FaceFraming.fromRaw(
          _answer(List.filled(3, const Offset(0.5, 0.5)), looked: 40),
        ),
        isNull,
      );
    });

    test('holds the first and last frame beyond the sightings', () {
      final framing =
          FaceFraming.fromRaw(
            _answer([
              for (var i = 0; i < 8; i++) Offset(0.2 + i * 0.08, 0.4),
            ], size: const Size(0.16, 0.12)),
          )!;
      expect(circleAt(framing, 60000), circleAt(framing, 3500));
      expect(circleAt(framing, -5), circleAt(framing, 0));
    });

    test('fits a wide place and a tall place as well as the circle', () {
      final framing =
          FaceFraming.fromRaw(
            _answer(
              List.filled(10, const Offset(0.5, 0.25)),
              size: const Size(0.3, 0.22),
            ),
          )!;
      for (final target in [16 / 9, 1.0, 9 / 16]) {
        final part = framing.still(sourceAspect: _phone, targetAspect: target);
        expect(part.left, greaterThanOrEqualTo(0));
        expect(part.top, greaterThanOrEqualTo(0));
        expect(part.right, lessThanOrEqualTo(1 + 1e-9));
        expect(part.bottom, lessThanOrEqualTo(1 + 1e-9));
        // The part has the place's shape, in pixels.
        expect(
          part.width * _phone / part.height,
          closeTo(target, 1e-9),
          reason: 'for $target',
        );
      }
    });
  });
}

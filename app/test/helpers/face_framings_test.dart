import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/helpers/clip_maker.dart';
import 'package:reacti_app/helpers/face_framings.dart';

import '../support/test_storage.dart';

/// A face finder that answers when the test says so, and remembers what it
/// was asked.
class _Finder extends ClipMaker {
  /// Every video asked about, in the order the looking started.
  final List<String> asked = [];

  /// The look that is running, if any.
  Completer<List<double>?>? running;

  @override
  Future<List<double>?> trackFace(String source) {
    asked.add(source);
    return (running = Completer()).future;
  }

  /// Finishes the running look with [answer] and lets the next one start.
  Future<void> finish(List<double>? answer) async {
    // Looking starts a moment after it is asked for: the kept answers are
    // read from the phone first.
    while (running == null || running!.isCompleted) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    running!.complete(answer);
    await pumpEventQueue();
  }
}

/// The face finder's answer for a face that stays in one place.
List<double> get _aFace => [
  6,
  for (var i = 0; i < 6; i++) ...[i * 500.0, 0.2, 0.1, 0.3, 0.2],
];

/// The face finder's answer for a reaction that shows no face.
const List<double> _noFace = [6];

void main() {
  late _Finder finder;
  late ClipMaker real;
  var boxes = 0;

  /// A fresh box for each test, so nothing kept by another shows up.
  String box() => 'face_framings_test_${pid}_${boxes++}';

  setUp(() async {
    await initTestGetStorage();
    real = clipMaker;
    clipMaker = finder = _Finder();
  });

  tearDown(() => clipMaker = real);

  test('looks at a reaction once and frames it around the face', () async {
    final framings = FaceFramings(cameraBusy: () => false, box: box());
    const reaction = 'https://example.invalid/r.mp4';

    final first = framings.of(reaction);
    final again = framings.of(reaction);
    await pumpEventQueue();
    await finder.finish(_aFace);

    final framing = await first;
    expect(framing, isNotNull);
    expect(await again, same(framing));
    expect(finder.asked, [reaction]);
    // The face is high and to the left: so is the part that shows.
    final part = framing!.still(sourceAspect: 3 / 4, targetAspect: 1);
    expect(part.center.dx, lessThan(0.5));
    expect(part.center.dy, lessThan(0.5));
  });

  test('keeps the answer on the phone for the next time', () async {
    final name = box();
    const reaction = 'https://example.invalid/kept.mp4';
    final before = FaceFramings(cameraBusy: () => false, box: name);
    final asked = before.of(reaction);
    await pumpEventQueue();
    await finder.finish(_aFace);
    await asked;

    // The app was closed and opened again.
    final after = FaceFramings(cameraBusy: () => false, box: name);
    expect(await after.of(reaction), isNotNull);
    expect(finder.asked, [reaction], reason: 'not looked at a second time');
  });

  test('"no face" is an answer too, and is kept', () async {
    final name = box();
    const reaction = 'https://example.invalid/ceiling.mp4';
    final before = FaceFramings(cameraBusy: () => false, box: name);
    final asked = before.of(reaction);
    await pumpEventQueue();
    await finder.finish(_noFace);
    expect(await asked, isNull);

    final after = FaceFramings(cameraBusy: () => false, box: name);
    expect(await after.of(reaction), isNull);
    expect(finder.asked, [reaction]);
  });

  test('a look that could not be done is tried again next time', () async {
    final framings = FaceFramings(cameraBusy: () => false, box: box());
    const reaction = 'https://example.invalid/offline.mp4';

    final first = framings.of(reaction);
    await pumpEventQueue();
    await finder.finish(null);
    expect(await first, isNull);

    final second = framings.of(reaction);
    await pumpEventQueue();
    await finder.finish(_aFace);
    expect(await second, isNotNull);
    expect(finder.asked, [reaction, reaction]);
  });

  test('one at a time, and the one asked for last goes first', () async {
    final framings = FaceFramings(cameraBusy: () => false, box: box());

    unawaited(framings.of('/phone/a.mp4'));
    await pumpEventQueue();
    unawaited(framings.of('/phone/b.mp4'));
    unawaited(framings.of('/phone/c.mp4'));
    await pumpEventQueue();
    // Only the first is being looked at.
    expect(finder.asked, ['/phone/a.mp4']);

    await finder.finish(_noFace);
    expect(finder.asked, ['/phone/a.mp4', '/phone/c.mp4']);
    await finder.finish(_noFace);
    expect(finder.asked, ['/phone/a.mp4', '/phone/c.mp4', '/phone/b.mp4']);
    await finder.finish(_noFace);
  });

  test('waits while the camera records a reaction', () async {
    var recording = true;
    final framings = FaceFramings(cameraBusy: () => recording, box: box());

    final asked = framings.of('/phone/mine.mp4');
    await Future<void>.delayed(const Duration(milliseconds: 700));
    expect(finder.asked, isEmpty, reason: 'the camera comes first');

    recording = false;
    await Future<void>.delayed(const Duration(milliseconds: 700));
    expect(finder.asked, ['/phone/mine.mp4']);
    await finder.finish(_aFace);
    expect(await asked, isNotNull);
  });

  test('a long line of waiting reactions drops the oldest', () async {
    final framings = FaceFramings(cameraBusy: () => false, box: box());

    unawaited(framings.of('/phone/now.mp4'));
    await pumpEventQueue();
    final waiting = [for (var i = 0; i < 9; i++) framings.of('/phone/$i.mp4')];
    // Nine wait, eight may: the first to have asked is let go at once.
    expect(await waiting.first, isNull);
    expect(finder.asked, ['/phone/now.mp4']);

    // Let go is not forgotten: it is looked at when asked about again.
    await finder.finish(_noFace);
    unawaited(framings.of('/phone/0.mp4'));
    await pumpEventQueue();
    await finder.finish(_noFace);
    expect(finder.asked, contains('/phone/0.mp4'));
  });

  test('one-time media is never looked at', () async {
    final framings = FaceFramings(cameraBusy: () => false, box: box());

    expect(
      await framings.of(
        'https://example.invalid/api/one-time-media/chat/7?signature=abc',
      ),
      isNull,
    );
    expect(finder.asked, isEmpty);
  });
}

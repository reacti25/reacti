import 'dart:async';

import 'package:get_storage/get_storage.dart';

import '../features/chat/data/reaction_recorder/recorder.dart';
import '../features/chat/logic/face_framing.dart';
import 'clip_maker.dart';

/// The shared finder of reaction framings. A variable so tests can put a
/// fake in its place.
FaceFramings faceFramings = FaceFramings();

/// Finds how to frame each reaction around its face ([FaceFraming]) and
/// remembers the answer.
///
/// The phone's face finder looks at a reaction once ([ClipMaker.trackFace]),
/// in the background. Its answer is kept on the phone, so the next time the
/// reaction is on screen its framing is there at once and nothing is looked
/// at twice. Nothing about faces leaves the phone.
///
/// Looking is kept out of the way:
/// * one reaction at a time, and of those waiting the one asked for last
///   goes first, so the reaction in view is served first;
/// * never while the camera is recording a reaction (the patent flow comes
///   first; looking waits until the camera is free);
/// * never for one-time media, whose file is not to be read ahead of the
///   person. Callers must not ask about a sealed message either.
///
/// ```dart
/// final framing = await faceFramings.of(reaction.file);
/// ```
class FaceFramings {
  /// A finder that holds back while [cameraBusy] answers true; by default
  /// while the reaction recorder has the camera. Answers are kept in the box
  /// named [box] (tests name their own).
  FaceFramings({bool Function()? cameraBusy, String box = 'face_framings_v1'})
    : _cameraBusy = cameraBusy ?? (() => reactionRecorder.busy),
      _boxName = box;

  /// The box on the phone that keeps the answers. A change to what an answer
  /// holds gets a new number in the default name.
  final String _boxName;

  /// How many reactions' answers are kept; the oldest go first. An answer
  /// is at most a couple of hundred short numbers.
  static const _kept = 200;

  /// How many reactions may wait to be looked at. Scrolling through a long
  /// chat asks about many that are gone from the screen a moment later; the
  /// ones asked about first are dropped and asked about again when they are
  /// next on screen.
  static const _mostWaiting = 8;

  /// How often a held-back look checks whether the camera is free again.
  static const _cameraCheck = Duration(milliseconds: 500);

  final bool Function() _cameraBusy;
  final Map<String, Future<FaceFraming?>> _known = {};
  final List<_Look> _waiting = [];
  bool _looking = false;
  Future<GetStorage>? _box;

  /// The framing of the reaction at [source] (its address, or its file on
  /// the phone while it is still being sent). Null when no face shows, the
  /// phone could not look, or the file is one-time media.
  Future<FaceFraming?> of(String source) {
    // The server's addresses for one-time media all carry this name
    // (backend/routes/api.php); a second guard under the callers' own.
    if (source.contains('one-time-media')) return Future.value();
    return _known[source] ??= _find(source);
  }

  Future<FaceFraming?> _find(String source) async {
    try {
      // Only what is on the server is worth keeping: a file still being
      // sent gets its address, and a new name, a moment later.
      final box = source.startsWith('http') ? await _openBox() : null;
      final kept = box?.read<List<dynamic>>(source);
      if (kept != null) return FaceFraming.fromRaw(kept.cast<num>());
      final answer = await _inTurn(source);
      if (answer == null) {
        // The phone could not look (a bad connection, say), or the look was
        // dropped: ask again the next time the reaction is on screen.
        unawaited(_known.remove(source));
        return null;
      }
      if (box != null) {
        final keys = box.getKeys<Iterable<String>>().toList();
        if (keys.length >= _kept) await box.remove(keys.first);
        // Three decimals are finer than a pixel of a reaction and keep the
        // box small.
        await box.write(source, [
          for (final value in answer) (value * 1000).round() / 1000,
        ]);
      }
      return FaceFraming.fromRaw(answer);
    } catch (_) {
      // Framing is a nicety: whatever broke, the middle of the picture
      // shows, as it did before there was framing.
      unawaited(_known.remove(source));
      return null;
    }
  }

  Future<GetStorage> _openBox() =>
      _box ??= GetStorage.init(_boxName).then((_) => GetStorage(_boxName));

  /// Looks at [source] when its turn comes; null when the phone could not
  /// look or the look was dropped for newer ones.
  Future<List<double>?> _inTurn(String source) {
    final look = _Look(source);
    _waiting.add(look);
    if (_waiting.length > _mostWaiting) _waiting.removeAt(0).answer.complete();
    unawaited(_runWaiting());
    return look.answer.future;
  }

  Future<void> _runWaiting() async {
    if (_looking) return;
    _looking = true;
    while (_waiting.isNotEmpty) {
      if (_cameraBusy()) {
        await Future<void>.delayed(_cameraCheck);
        continue;
      }
      final look = _waiting.removeLast();
      look.answer.complete(await clipMaker.trackFace(look.source));
    }
    _looking = false;
  }
}

/// One reaction waiting to be looked at.
class _Look {
  _Look(this.source);

  /// The reaction's address or file.
  final String source;

  /// Completes with the face finder's answer, or null.
  final Completer<List<double>?> answer = Completer();
}

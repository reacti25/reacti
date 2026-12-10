// Where the media was when a reaction's recording began.
//
// "Watch together" plays a photo or video beside the reaction to it, in step.
// For that the app measures one number as the reaction is recorded and sends
// it with the upload (`media_offset_ms`): the position in the media, in
// milliseconds, at the first frame of the reaction clip. Negative means the
// camera was already recording that long before the media was on screen.
//
// Plan: docs/PLAN-watch-together-2026-12-10.md, steps 1.1 and 1.2.

import 'dart:async';

import 'package:video_player/video_player.dart';

/// One look at the media while it is on screen: at [at] it was at [position].
class MediaReading {
  /// Creates a reading taken at [at] with the media at [position].
  const MediaReading({required this.at, this.position = Duration.zero});

  /// When the reading was taken.
  final DateTime at;

  /// Where the media was then. Zero for a photo, which has no timeline.
  final Duration position;
}

/// The position in the media, in milliseconds, when the recording began.
///
/// [recordingStarted] is when the camera really started (not when it was
/// asked to). [reading] is one look at the media. A video keeps playing
/// between the two, so the answer is the reading moved back (or forward) by
/// the time between them. A [still] photo has no timeline: it can only have
/// appeared late (negative) or have been there already (zero).
///
/// Returns null when either moment is unknown, so nothing is sent and the
/// pair is played as "started together".
///
/// ```dart
/// // The video was 1.2 s in, 0.4 s after the camera started: 0.8 s.
/// reactionMediaOffsetMs(recordingStarted: t, reading: MediaReading(
///   at: t.add(const Duration(milliseconds: 400)),
///   position: const Duration(milliseconds: 1200)), still: false); // 800
/// ```
int? reactionMediaOffsetMs({
  required DateTime? recordingStarted,
  required MediaReading? reading,
  required bool still,
}) {
  if (recordingStarted == null || reading == null) return null;
  final sinceStart = reading.at.difference(recordingStarted).inMilliseconds;
  final offset = reading.position.inMilliseconds - sinceStart;
  return still && offset > 0 ? 0 : offset;
}

/// Takes one [MediaReading] of a video as soon as it is really moving.
///
/// A controller says "playing" from the moment it is told to play, before any
/// frame moves, and its cached position is refreshed only now and then. So
/// the probe waits for the first tick that shows movement and then asks the
/// player for the exact position.
class VideoReadingProbe {
  /// Starts watching [_controller]; [now] is replaceable in tests.
  VideoReadingProbe(this._controller, {DateTime Function() now = DateTime.now})
    : _now = now {
    _controller.addListener(_onTick);
    _onTick();
  }

  final VideoPlayerController _controller;
  final DateTime Function() _now;
  bool _asked = false;

  /// The reading, once taken. Null until the video has moved.
  MediaReading? reading;

  void _onTick() {
    final value = _controller.value;
    if (_asked || !value.isPlaying || value.position <= Duration.zero) return;
    _asked = true;
    _controller.removeListener(_onTick);
    unawaited(_read());
  }

  /// Asks the player where it is, timed at the middle of the question.
  Future<void> _read() async {
    try {
      final before = _now();
      final position = await _controller.position;
      final after = _now();
      if (position == null) return;
      reading = MediaReading(
        at: before.add(after.difference(before) ~/ 2),
        position: position,
      );
    } catch (_) {
      // A controller disposed meanwhile: no reading, nothing is sent.
    }
  }

  /// Stops watching. Safe to call more than once.
  void dispose() => _controller.removeListener(_onTick);
}

/// Offsets this run of the app measured, by the id of the media reacted to.
///
/// The viewer's own fresh reaction is shown from a local copy that has no
/// server fields yet, so "watch together" looks its offset up here.
///
/// ponytail: memory only, gone on restart; by then the chat has been loaded
/// from the server, which returns the number.
final Map<int, int> measuredReactionOffsets = {};

// The one timing rule of "watch together".
//
// A photo or video and the reaction to it are played side by side. This file
// answers, for any moment of that pair, what each half shows. The screen uses
// it now and the exported clip will use it too, so the two can never disagree.
//
// Plan: docs/PLAN-watch-together-2026-12-10.md, step 1.3.

/// How a media and its reaction line up when played together.
///
/// The pair lasts as long as the reaction does. Footage the camera recorded
/// before the media was on screen ([lead]) is skipped, a longer video is cut
/// where the reaction stops, a shorter one holds its last picture, and a
/// photo ([media] null) simply stays.
///
/// ```dart
/// // A 32 s video, a 20 s reaction that began 0.3 s before it appeared.
/// const pair = PairTimeline(
///   reaction: Duration(seconds: 20),
///   media: Duration(seconds: 32),
///   offsetMs: -300,
/// );
/// pair.length; // 19.7 s
/// pair.reactionAt(Duration.zero); // 0.3 s
/// pair.mediaAt(Duration.zero); // 0 s
/// ```
class PairTimeline {
  /// Creates the timeline of one pair.
  ///
  /// [reaction] is the reaction clip's length and [media] the video's (null
  /// for a photo). [offsetMs] is where the media was at the reaction's first
  /// frame, as measured by `reactionMediaOffsetMs`; zero means "started
  /// together", the best guess for a reaction recorded without it.
  const PairTimeline({required this.reaction, this.media, this.offsetMs = 0});

  /// Length of the reaction clip.
  final Duration reaction;

  /// Length of the media video; null for a photo.
  final Duration? media;

  /// Position in the media, in milliseconds, at the reaction's first frame.
  final int offsetMs;

  /// Reaction footage skipped at the start: the camera was running before
  /// the media was on screen. Never the whole clip.
  Duration get lead {
    if (offsetMs >= 0) return Duration.zero;
    final early = Duration(milliseconds: -offsetMs);
    return early < reaction ? early : Duration.zero;
  }

  /// Where the media already was when the reaction began (zero or more).
  Duration get _mediaStart =>
      offsetMs > 0 ? Duration(milliseconds: offsetMs) : Duration.zero;

  /// How long the pair plays.
  Duration get length => reaction - lead;

  /// Where the reaction clip is at moment [t] of the pair.
  Duration reactionAt(Duration t) => _clamp(t) + lead;

  /// Where the media is at moment [t] of the pair. A video that has ended
  /// stays on its last picture; a photo is always at zero.
  Duration mediaAt(Duration t) {
    final end = media;
    if (end == null) return Duration.zero;
    final position = _clamp(t) + _mediaStart;
    return position < end ? position : end;
  }

  /// Whether the media video has run out by moment [t] of the pair.
  bool mediaEndedAt(Duration t) {
    final end = media;
    return end != null && _clamp(t) + _mediaStart >= end;
  }

  /// [t] kept inside the pair.
  Duration _clamp(Duration t) {
    if (t < Duration.zero) return Duration.zero;
    return t > length ? length : t;
  }
}

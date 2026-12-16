import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/logic/pair_timeline.dart';

void main() {
  const s = Duration(seconds: 1);
  Duration ms(int v) => Duration(milliseconds: v);

  test('a longer video is cut where the reaction stops', () {
    final pair = PairTimeline(reaction: s * 20, media: s * 32);

    expect(pair.length, s * 20);
    expect(pair.mediaAt(s * 20), s * 20);
    expect(pair.mediaEndedAt(s * 20), isFalse);
  });

  test('a shorter video holds its last picture', () {
    final pair = PairTimeline(reaction: s * 5, media: s * 3);

    expect(pair.length, s * 5);
    expect(pair.mediaAt(s * 2), s * 2);
    expect(pair.mediaAt(s * 4), s * 3);
    expect(pair.mediaEndedAt(s * 2), isFalse);
    expect(pair.mediaEndedAt(s * 3), isTrue);
  });

  test('a photo stays still for the whole reaction', () {
    final pair = PairTimeline(reaction: s * 5);

    expect(pair.length, s * 5);
    expect(pair.mediaAt(s * 4), Duration.zero);
    expect(pair.mediaEndedAt(s * 4), isFalse);
  });

  test('a camera that started early has that beginning skipped', () {
    final pair = PairTimeline(reaction: s * 20, media: s * 32, offsetMs: -300);

    expect(pair.lead, ms(300));
    expect(pair.length, ms(19700));
    expect(pair.reactionAt(Duration.zero), ms(300));
    expect(pair.mediaAt(Duration.zero), Duration.zero);
    expect(pair.reactionAt(s * 10), ms(10300));
    expect(pair.mediaAt(s * 10), s * 10);
  });

  test('a camera that started late meets the video where it was', () {
    final pair = PairTimeline(reaction: s * 10, media: s * 12, offsetMs: 800);

    expect(pair.lead, Duration.zero);
    expect(pair.length, s * 10);
    expect(pair.reactionAt(Duration.zero), Duration.zero);
    expect(pair.mediaAt(Duration.zero), ms(800));
  });

  test('no offset means the two started together', () {
    final pair = PairTimeline(reaction: s * 8, media: s * 8);

    expect(pair.reactionAt(s * 3), s * 3);
    expect(pair.mediaAt(s * 3), s * 3);
  });

  test('moments outside the pair are kept inside it', () {
    final pair = PairTimeline(reaction: s * 5, media: s * 9);

    expect(pair.reactionAt(-s), Duration.zero);
    expect(pair.reactionAt(s * 60), s * 5);
    expect(pair.mediaAt(s * 60), s * 5);
  });

  test('an offset as long as the clip is ignored, not a zero-length pair', () {
    final pair = PairTimeline(reaction: s * 5, offsetMs: -9000);

    expect(pair.lead, Duration.zero);
    expect(pair.length, s * 5);
  });
}

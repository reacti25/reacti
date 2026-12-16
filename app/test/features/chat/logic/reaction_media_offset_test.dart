import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/logic/reaction_media_offset.dart';

void main() {
  final start = DateTime(2026, 12, 10, 12);
  DateTime after(int ms) => start.add(Duration(milliseconds: ms));

  group('reactionMediaOffsetMs', () {
    test(
      'a video read after the camera started is moved back to the start',
      () {
        final offset = reactionMediaOffsetMs(
          recordingStarted: start,
          reading: MediaReading(
            at: after(400),
            position: const Duration(milliseconds: 1200),
          ),
          still: false,
        );
        expect(offset, 800);
      },
    );

    test('a video that began after the camera gives a negative offset', () {
      final offset = reactionMediaOffsetMs(
        recordingStarted: start,
        reading: MediaReading(
          at: after(900),
          position: const Duration(milliseconds: 100),
        ),
        still: false,
      );
      expect(offset, -800);
    });

    test('a video read before the camera started is moved forward', () {
      final offset = reactionMediaOffsetMs(
        recordingStarted: start,
        reading: MediaReading(
          at: after(-300),
          position: const Duration(milliseconds: 500),
        ),
        still: false,
      );
      expect(offset, 800);
    });

    test('a photo that appeared late gives a negative offset', () {
      final offset = reactionMediaOffsetMs(
        recordingStarted: start,
        reading: MediaReading(at: after(250)),
        still: true,
      );
      expect(offset, -250);
    });

    test('a photo already on screen is zero, never positive', () {
      final offset = reactionMediaOffsetMs(
        recordingStarted: start,
        reading: MediaReading(at: after(-700)),
        still: true,
      );
      expect(offset, 0);
    });

    test('an unknown moment gives null, so nothing is sent', () {
      expect(
        reactionMediaOffsetMs(
          recordingStarted: null,
          reading: MediaReading(at: start),
          still: true,
        ),
        isNull,
      );
      expect(
        reactionMediaOffsetMs(
          recordingStarted: start,
          reading: null,
          still: false,
        ),
        isNull,
      );
    });
  });
}

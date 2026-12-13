import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/logic/face_framing.dart';
import 'package:reacti_app/features/chat/presentation/widget/face_framed_video.dart';
import 'package:reacti_app/helpers/face_framings.dart';
import 'package:video_player/video_player.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import '../../../../support/fake_video_player_platform.dart';

/// The fake platform, but every video is three wide and four tall, as an
/// iPhone records a reaction, and five seconds long.
class _ReactionPlatform extends FakeVideoPlayerPlatform {
  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => Stream.value(
    VideoEvent(
      eventType: VideoEventType.initialized,
      duration: const Duration(seconds: 5),
      size: const Size(300, 400),
    ),
  );
}

/// A finder of framings that answers [framing] at once, without a phone.
class _Framings extends FaceFramings {
  _Framings(this.framing);

  /// What every reaction is framed as; null is "no face".
  final FaceFraming? framing;

  /// Every video asked about.
  final List<String> asked = [];

  @override
  Future<FaceFraming?> of(String source) async {
    asked.add(source);
    return framing;
  }
}

/// A face that stays high and to the left, small enough to move in on.
FaceFraming get _smallHighFace =>
    FaceFraming.fromRaw([
      6,
      for (var i = 0; i < 6; i++) ...[i * 500, 0.2, 0.15, 0.24, 0.18],
    ])!;

/// A face that walks from the left to the right in three seconds.
FaceFraming get _walkingFace =>
    FaceFraming.fromRaw([
      7,
      for (var i = 0; i < 7; i++) ...[i * 500, 0.1 + i * 0.1, 0.4, 0.2, 0.15],
    ])!;

void main() {
  late VideoPlayerPlatform realPlatform;
  late FaceFramings realFramings;
  final picture = find.byKey(const Key('face-framed-picture'));

  setUp(() {
    realPlatform = VideoPlayerPlatform.instance;
    VideoPlayerPlatform.instance = _ReactionPlatform();
    realFramings = faceFramings;
  });

  tearDown(() {
    VideoPlayerPlatform.instance = realPlatform;
    faceFramings = realFramings;
  });

  /// A ready player of a reaction.
  Future<VideoPlayerController> player(WidgetTester tester) async {
    final controller = VideoPlayerController.networkUrl(
      Uri.parse('https://example.invalid/r.mp4'),
    );
    addTearDown(controller.dispose);
    await tester.runAsync(controller.initialize);
    return controller;
  }

  /// Puts [child] in a 200 by 200 place, the shape of the reaction circle.
  Future<void> show(WidgetTester tester, Widget child) => tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(child: SizedBox.square(dimension: 200, child: child)),
    ),
  );

  group('FaceFramedVideo', () {
    testWidgets('with no framing it shows the middle, filling its place', (
      tester,
    ) async {
      final controller = await player(tester);
      await show(tester, FaceFramedVideo(controller: controller));

      final place = tester.getRect(find.byType(FaceFramedVideo));
      final whole = tester.getRect(picture);
      // The whole width shows; top and bottom are cut away evenly.
      expect(whole.width, closeTo(200, 0.01));
      expect(whole.height, closeTo(200 * 4 / 3, 0.01));
      expect(whole.center.dy, closeTo(place.center.dy, 0.01));
    });

    testWidgets('a small face high in the picture is moved in on and brought '
        'to the middle', (tester) async {
      final controller = await player(tester);
      await show(
        tester,
        FaceFramedVideo(controller: controller, framing: _smallHighFace),
      );

      final place = tester.getRect(find.byType(FaceFramedVideo));
      final whole = tester.getRect(picture);
      // Moved in: the whole picture is laid out bigger than a plain fill.
      expect(whole.width, greaterThan(250));
      // The face's middle (0.32, 0.24 of the picture) is at the middle of
      // the place.
      expect(whole.left + whole.width * 0.32, closeTo(place.center.dx, 1));
      expect(whole.top + whole.height * 0.24, closeTo(place.center.dy, 1));
      // Nothing but picture shows: it covers the place on every side.
      expect(whole.left, lessThanOrEqualTo(place.left + 0.01));
      expect(whole.top, lessThanOrEqualTo(place.top + 0.01));
      expect(whole.right, greaterThanOrEqualTo(place.right - 0.01));
      expect(whole.bottom, greaterThanOrEqualTo(place.bottom - 0.01));
    });

    testWidgets('a framing that arrives later is glided to, not jumped to', (
      tester,
    ) async {
      final controller = await player(tester);
      await show(tester, FaceFramedVideo(controller: controller));
      final before = tester.getRect(picture);

      await show(
        tester,
        FaceFramedVideo(controller: controller, framing: _smallHighFace),
      );
      await tester.pump(const Duration(milliseconds: 100));
      final onTheWay = tester.getRect(picture);
      await tester.pump(const Duration(milliseconds: 400));
      final there = tester.getRect(picture);

      expect(onTheWay.width, greaterThan(before.width));
      expect(onTheWay.width, lessThan(there.width));
    });

    testWidgets('follows a face that moves, and jumps back with the video '
        'when it starts over', (tester) async {
      final controller = await player(tester);
      await show(
        tester,
        FaceFramedVideo(controller: controller, framing: _walkingFace),
      );
      final atStart = tester.getRect(picture).left;

      // Three seconds in, the face is on the right: the picture has moved
      // left under the place.
      controller.value = controller.value.copyWith(
        position: const Duration(seconds: 3),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final atEnd = tester.getRect(picture).left;
      expect(atEnd, lessThan(atStart - 20));

      // The video loops: back at the start in one frame, no glide.
      controller.value = controller.value.copyWith(position: Duration.zero);
      await tester.pump();
      expect(tester.getRect(picture).left, closeTo(atStart, 0.01));
    });
  });

  group('FaceFramedFlick', () {
    testWidgets('asks how to frame its video and shows the controls over the '
        'framed picture', (tester) async {
      final framings = _Framings(_smallHighFace);
      faceFramings = framings;
      final controller = await player(tester);

      await show(
        tester,
        FaceFramedFlick(
          controller: controller,
          controls: const Text('controls'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(framings.asked, ['https://example.invalid/r.mp4']);
      expect(find.text('controls'), findsOneWidget);
      // Framed around the face: bigger than a plain fill.
      expect(tester.getRect(picture).width, greaterThan(250));
    });

    testWidgets('shows a spinner, and no controls, until the video is ready', (
      tester,
    ) async {
      faceFramings = _Framings(null);
      final controller = VideoPlayerController.networkUrl(
        Uri.parse('https://example.invalid/slow.mp4'),
      );
      addTearDown(controller.dispose);

      await show(
        tester,
        FaceFramedFlick(
          controller: controller,
          controls: const Text('controls'),
        ),
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('controls'), findsNothing);
      expect(picture, findsNothing);
    });
  });
}

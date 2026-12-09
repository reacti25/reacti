// Tests for ReactionRecorder.lastFailureReason — the additive field that lets
// the widget report a granular reaction_recorded.failure_reason instead of a
// flat null_clip. record()'s return type (and the patent flow) is unchanged.
//
// Under flutter test there is no camera platform channel, so record() fails
// fast; we assert it returns null AND classifies the failure into a known enum
// value rather than leaving the reason unset.

import 'dart:async';

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:reacti_app/features/chat/data/reaction_recorder/recorder.dart';

/// A camera that answers at once and counts what it was asked, so the order
/// of the recorder's steps can be checked without a phone.
class _FakeCamera extends CameraPlatform with MockPlatformInterfaceMixin {
  /// Cameras switched on, microphone set-ups, recordings started, cameras
  /// switched off.
  int opened = 0, prepared = 0, started = 0, closed = 0;

  /// When set, switching the camera on fails with this code.
  String? failOpenWith;

  final _ready = StreamController<CameraInitializedEvent>.broadcast();

  @override
  Future<List<CameraDescription>> availableCameras() async => const [
    CameraDescription(
      name: 'front',
      lensDirection: CameraLensDirection.front,
      sensorOrientation: 0,
    ),
  ];

  @override
  Future<int> createCameraWithSettings(
    CameraDescription description,
    MediaSettings mediaSettings,
  ) async => ++opened;

  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int cameraId) =>
      _ready.stream;

  // Never fire: the controller only listens.
  @override
  Stream<CameraErrorEvent> onCameraError(int cameraId) =>
      StreamController<CameraErrorEvent>.broadcast().stream;

  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() =>
      StreamController<DeviceOrientationChangedEvent>.broadcast().stream;

  @override
  Future<void> initializeCamera(
    int cameraId, {
    ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown,
  }) async {
    final code = failOpenWith;
    if (code != null) throw PlatformException(code: code);
    _ready.add(
      CameraInitializedEvent(
        cameraId,
        1,
        1,
        ExposureMode.auto,
        false,
        FocusMode.auto,
        false,
      ),
    );
  }

  @override
  Future<void> prepareForVideoRecording() async => prepared++;

  @override
  Future<void> startVideoCapturing(VideoCaptureOptions options) async =>
      started++;

  @override
  Future<XFile> stopVideoRecording(int cameraId) async => XFile('clip.mp4');

  @override
  Future<void> dispose(int cameraId) async => closed++;
}

void main() {
  const knownReasons = {
    'camera_unavailable',
    'permission_denied',
    'init_error',
    'recording_error',
    'other',
  };

  test('a failed recording returns null and classifies the reason', () async {
    final recorder = ReactionRecorder();

    final file = await recorder.record(
      minDuration: Duration.zero,
      maxDuration: Duration.zero,
    );

    expect(file, isNull);
    expect(recorder.lastFailureReason, isNotNull);
    expect(knownReasons.contains(recorder.lastFailureReason), isTrue);
  });

  group('warm-up (the camera switched on ahead of the recording)', () {
    late _FakeCamera camera;
    late CameraPlatform original;

    setUp(() {
      // The plugin's own (channel) camera cannot even be read without it.
      TestWidgetsFlutterBinding.ensureInitialized();
      original = CameraPlatform.instance;
      CameraPlatform.instance = camera = _FakeCamera();
    });
    tearDown(() => CameraPlatform.instance = original);

    Future<XFile?> recordNow(ReactionRecorder recorder) =>
        recorder.record(minDuration: Duration.zero, maxDuration: Duration.zero);

    test('record starts on the warmed camera instead of opening one', () async {
      final recorder = ReactionRecorder()..warmUp();
      await pumpEventQueue();

      // On, microphone ready, and nothing recorded yet.
      expect(camera.opened, 1);
      expect(camera.prepared, 1);
      expect(camera.started, 0);

      final file = await recordNow(recorder);

      expect(file, isNotNull);
      expect(camera.opened, 1, reason: 'the warmed camera is the one used');
      expect(camera.started, 1);
      expect(camera.closed, 1, reason: 'closed after the recording, as ever');
      expect(recorder.lastStartDelay, isNotNull);
    });

    test('a second warm-up does not switch a second camera on', () async {
      final recorder =
          ReactionRecorder()
            ..warmUp()
            ..warmUp();
      await pumpEventQueue();

      expect(camera.opened, 1);
      await recorder.coolDown();
    });

    test('coolDown switches off a warmed camera nothing recorded on', () async {
      final recorder = ReactionRecorder()..warmUp();
      await recorder.coolDown();

      expect(camera.opened, 1);
      expect(camera.closed, 1);
      expect(camera.started, 0);

      // The next recording opens its own camera, as without a warm-up.
      expect(await recordNow(recorder), isNotNull);
      expect(camera.opened, 2);
      expect(camera.closed, 2);
    });

    test('without a warm-up record opens the camera itself', () async {
      final recorder = ReactionRecorder();

      expect(await recordNow(recorder), isNotNull);
      expect(camera.opened, 1);
      expect(camera.closed, 1);
      // Nothing to switch off: no-op.
      await recorder.coolDown();
      expect(camera.closed, 1);
    });

    test('a failed warm-up leaves record to try again and name the reason, '
        'with no camera left on', () async {
      camera.failOpenWith = 'cameraAccessDenied';
      final recorder = ReactionRecorder()..warmUp();
      await pumpEventQueue();

      expect(await recordNow(recorder), isNull);
      expect(recorder.lastFailureReason, 'permission_denied');
      expect(recorder.lastStartDelay, isNull);
      expect(camera.started, 0);
      expect(camera.closed, camera.opened);
    });
  });

  group('pickReactionCamera', () {
    CameraDescription cam(String name, CameraLensDirection dir) =>
        CameraDescription(name: name, lensDirection: dir, sensorOrientation: 0);

    test('picks the front lens even when it is not last', () {
      // The Android bug: `cameras.last` would return the external camera here.
      final cameras = [
        cam('back', CameraLensDirection.back),
        cam('front', CameraLensDirection.front),
        cam('usb', CameraLensDirection.external),
      ];
      expect(pickReactionCamera(cameras)?.name, 'front');
    });

    test('picks the front lens when it is first', () {
      final cameras = [
        cam('front', CameraLensDirection.front),
        cam('back', CameraLensDirection.back),
      ];
      expect(pickReactionCamera(cameras)?.name, 'front');
    });

    test('returns null rather than filming the room with no front lens', () {
      final cameras = [
        cam('back', CameraLensDirection.back),
        cam('wide', CameraLensDirection.back),
      ];
      expect(pickReactionCamera(cameras), isNull);
    });

    test('returns null for an empty list', () {
      expect(pickReactionCamera(const []), isNull);
    });
  });

  group('DisposeSafeCameraController', () {
    const front = CameraDescription(
      name: 'front',
      lensDirection: CameraLensDirection.front,
      sensorOrientation: 0,
    );

    test('a late camera event after dispose is ignored, not a crash', () async {
      final controller = DisposeSafeCameraController(
        front,
        ResolutionPreset.medium,
      );
      await controller.dispose();

      // What camera 0.12.0's error listener does when Android closes the
      // camera after dispose. A plain CameraController throws here.
      expect(
        () =>
            controller.value = controller.value.copyWith(
              errorDescription: 'camera closed',
            ),
        returnsNormally,
      );
    });

    test('before dispose, updates still land', () {
      final controller = DisposeSafeCameraController(
        front,
        ResolutionPreset.medium,
      );
      addTearDown(controller.dispose);

      controller.value = controller.value.copyWith(errorDescription: 'x');

      expect(controller.value.errorDescription, 'x');
    });
  });
}

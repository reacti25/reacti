// Leaving the app for a moment and coming back must reopen the camera. The
// phone takes the camera away while the app is not in front, and the screen
// used to stay black until it was closed and opened again.

import 'dart:async';

import 'package:camera/camera.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:reacti_app/features/chat/presentation/camera_capture_screen.dart';

/// A camera plugin stand-in that counts how often a camera is opened and
/// closed, so a test can see whether the screen reopened it.
class _FakeCamera extends CameraPlatform with MockPlatformInterfaceMixin {
  /// How many cameras were opened and closed so far.
  int opened = 0, closed = 0;

  /// Carries the "camera is ready" signal the controller waits for.
  final _ready = StreamController<CameraInitializedEvent>.broadcast();

  /// One front camera is enough for this screen to start.
  @override
  Future<List<CameraDescription>> availableCameras() async => const [
    CameraDescription(
      name: 'front',
      lensDirection: CameraLensDirection.front,
      sensorOrientation: 0,
    ),
  ];

  /// Counts the open and hands back its number as the camera id.
  @override
  Future<int> createCameraWithSettings(
    CameraDescription description,
    MediaSettings mediaSettings,
  ) async => ++opened;

  /// The stream the controller listens to for the ready signal.
  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int cameraId) =>
      _ready.stream;

  /// Never reports an error. It must stay open: the controller waits for the
  /// first error, and a stream that ends with none counts as a failure.
  @override
  Stream<CameraErrorEvent> onCameraError(int cameraId) =>
      StreamController<CameraErrorEvent>.broadcast().stream;

  /// Never reports a rotation.
  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() =>
      const Stream<DeviceOrientationChangedEvent>.empty();

  /// Says the camera is ready right away.
  @override
  Future<void> initializeCamera(
    int cameraId, {
    ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown,
  }) async {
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

  /// Accepts any flash setting.
  @override
  Future<void> setFlashMode(int cameraId, FlashMode mode) async {}

  /// An empty box stands in for the live picture.
  @override
  Widget buildPreview(int cameraId) => const SizedBox();

  /// Counts the close.
  @override
  Future<void> dispose(int cameraId) async => closed++;
}

/// Lets the camera's async start-up finish without waiting on the spinner,
/// which animates forever.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  late CameraPlatform original;
  late _FakeCamera camera;

  setUp(() {
    original = CameraPlatform.instance;
    camera = _FakeCamera();
    CameraPlatform.instance = camera;
  });

  tearDown(() => CameraPlatform.instance = original);

  testWidgets('coming back to the app reopens the camera', (tester) async {
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    // The Android selfie-mirror switch has no native side in a test and its
    // call would never answer, which would hold the camera start-up forever.
    const mirror = MethodChannel('reacti/front_video_mirror');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      mirror,
      (_) async => null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        mirror,
        null,
      ),
    );
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(375, 812),
        builder: (_, _) => const MaterialApp(home: CameraCaptureScreen()),
      ),
    );
    await _settle(tester);
    expect(camera.opened, 1);
    expect(find.byType(CameraPreview), findsOneWidget);

    // The order a phone reports when you switch to another app and back.
    for (final state in const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
      await tester.pump();
    }
    await _settle(tester);

    expect(camera.closed, 1, reason: 'the camera is released on leaving');
    expect(camera.opened, 2, reason: 'and opened again on coming back');
    expect(find.byType(CameraPreview), findsOneWidget);
  });
}

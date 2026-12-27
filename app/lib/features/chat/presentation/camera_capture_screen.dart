import 'dart:developer';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../helpers/toast.dart';
import '../../../theme/app_theme.dart';
import '../logic/selfie_mirror.dart';

/// Index of the first camera facing the opposite way to the one at
/// [currentIndex], or `-1` when the device exposes no camera on the other side.
///
/// The flip button picks the next lens by [CameraLensDirection] rather than
/// cycling the list with `(i + 1) % n`, because phones commonly expose
/// auxiliary back lenses (wide / tele / depth). A blind index step can land on
/// another back camera that never opens — which is what wedged the
/// front-camera switch. Extracted as a pure function so it is unit-testable
/// without booting real camera hardware.
int oppositeLensCameraIndex(List<CameraDescription> cameras, int currentIndex) {
  final current = cameras[currentIndex].lensDirection;
  return cameras.indexWhere((c) => c.lensDirection != current);
}

/// Next flash mode in the photo cycle.
///
/// Back lenses cycle Off → Auto → Always. Front lenses cycle Off → Always,
/// skipping Auto: there is no lens flash to hand the decision to, and honouring
/// "auto" ourselves would need an ambient-light reading we do not have.
/// Offering a setting that silently does nothing is worse than not offering it.
///
/// [hasLensFlash] false also covers the switch *into* the front camera while
/// Auto is selected: Auto is not in the front order, `indexOf` returns -1, and
/// the next tap lands on Off.
///
/// Pure so it is unit-testable without booting camera hardware, matching
/// [oppositeLensCameraIndex].
FlashMode nextFlashMode(FlashMode current, {bool hasLensFlash = true}) {
  const withFlash = [FlashMode.off, FlashMode.auto, FlashMode.always];
  const screenOnly = [FlashMode.off, FlashMode.always];
  final order = hasLensFlash ? withFlash : screenOnly;
  return order[(order.indexOf(current) + 1) % order.length];
}

/// How long the white overlay is held before a front-lens shutter fires.
///
/// Enough for the frame to paint and the sensor's auto-exposure to react to the
/// brighter scene; short enough not to feel like a lag. Shortening this brings
/// back the dark selfie it exists to prevent.
const Duration _screenFlashWarmUp = Duration(milliseconds: 220);

/// What [CameraCaptureScreen] returns: the captured file and its media kind.
class CameraCaptureResult {
  /// Creates a result for a captured [file] of the given [mediaType].
  const CameraCaptureResult(this.file, this.mediaType);

  /// The captured photo or video.
  final XFile file;

  /// `'image'` or `'video'`.
  final String mediaType;
}

/// A full-screen, WhatsApp-style camera with a Photo/Video mode toggle.
///
/// Opened from the media picker's **Camera** option. Owns its own
/// [CameraController] (independent of the patent silent-recorder) and pops a
/// [CameraCaptureResult] when the user captures. In Photo mode a tap takes a
/// photo; in Video mode a tap starts recording and the next tap stops it.
class CameraCaptureScreen extends StatefulWidget {
  /// Creates the camera capture screen.
  const CameraCaptureScreen({super.key});

  @override
  State<CameraCaptureScreen> createState() => _CameraCaptureScreenState();
}

class _CameraCaptureScreenState extends State<CameraCaptureScreen>
    with WidgetsBindingObserver {
  List<CameraDescription> _cameras = const [];
  CameraController? _controller;
  int _cameraIndex = 0;
  bool _isVideoMode = false;
  bool _isRecording = false;
  bool _initializing = true;
  String? _error;

  /// Flash mode for photo capture, cycled Off → Auto → Always. Re-applied
  /// after every (re)initialize so it survives camera flips and resume.
  FlashMode _flashMode = FlashMode.off;

  /// Whether the white full-screen "flash" is currently painted.
  ///
  /// A front camera has no lamp — iPhones light the subject by turning the
  /// screen white for the moment of capture, and that is what this is. Only
  /// ever true for the few hundred milliseconds around a front-lens shutter.
  bool _screenFlashOn = false;

  /// Whether a photo is between the shutter tap and leaving this screen.
  ///
  /// Mirroring a selfie takes a moment after the shutter returns, and a second
  /// tap in that gap would take a second photo and pop the route twice.
  bool _savingPhoto = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _setup();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    super.dispose();
  }

  /// Releases the camera when the app leaves the front, and opens it again
  /// when the app comes back.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = _controller;
    if (state == AppLifecycleState.inactive) {
      if (c == null || !c.value.isInitialized) return;
      // The phone takes the camera away while the app is not in front. Show
      // the spinner again so the screen never paints a closed camera.
      setState(() {
        _controller = null;
        _isRecording = false;
        _initializing = true;
      });
      c.dispose();
    } else if (state == AppLifecycleState.resumed) {
      // Released on the way out, so it has to be opened again here. Without
      // this the screen stayed black until it was closed and reopened.
      if (c == null && _cameras.isNotEmpty && _error == null) {
        _initController(_cameraIndex);
      }
    }
  }

  Future<void> _setup() async {
    try {
      _cameras = await availableCameras();
      if (_cameras.isEmpty) {
        setState(() {
          _error = 'No camera available';
          _initializing = false;
        });
        return;
      }
      await _initController(_cameraIndex);
    } catch (e) {
      setState(() {
        _error = 'Camera unavailable';
        _initializing = false;
      });
    }
  }

  Future<void> _initController(int index) async {
    // Release the current camera BEFORE opening the next one. Most devices
    // (especially Android) can't hold two camera sessions open at once, so
    // initializing the new controller while the old one still owns the
    // hardware hangs the switch — this is why the front-camera flip got stuck.
    final previous = _controller;
    _controller = null;
    await previous?.dispose();

    final camera = _cameras[index];
    log(
      'camera_capture: init ${camera.lensDirection} '
      '(index $index of ${_cameras.length})',
    );
    final controller = CameraController(
      camera,
      ResolutionPreset.high,
      enableAudio: true,
    );
    _controller = controller;
    // On only while this camera is being built, so a selfie video records the
    // way the preview shows it and no other camera picks the setting up.
    await setFrontVideoMirrored(true);
    try {
      // Some devices hang instead of throwing when a lens can't open at this
      // resolution — cap the wait so we surface an error rather than spin.
      await controller.initialize().timeout(const Duration(seconds: 8));
      // Re-apply the chosen flash mode; front lenses usually have no flash and
      // throw here, which is fine — the flash button is hidden for them anyway.
      try {
        await controller.setFlashMode(_flashMode);
      } catch (e) {
        log('camera_capture: setFlashMode(${_flashMode.name}) failed: $e');
      }
      if (mounted) setState(() => _initializing = false);
    } catch (e) {
      log('camera_capture: init failed for ${camera.lensDirection}: $e');
      if (mounted) {
        setState(() {
          _error = 'Camera unavailable';
          _initializing = false;
        });
      }
    } finally {
      await setFrontVideoMirrored(false);
    }
  }

  Future<void> _flipCamera() async {
    // Ignore taps while a switch is already in flight, else two concurrent
    // _initController calls race over the camera hardware.
    if (_cameras.length < 2 || _isRecording || _initializing) return;
    final next = oppositeLensCameraIndex(_cameras, _cameraIndex);
    if (next < 0) return;
    _cameraIndex = next;
    setState(() => _initializing = true);
    await _initController(_cameraIndex);
  }

  /// Cycles the photo flash mode and applies it to the lens if it has one.
  ///
  /// The chosen mode is committed to state *before* the hardware call, not
  /// after: `setFlashMode` throws on a front lens, and doing it the other way
  /// round left the button visually stuck on Off however many times it was
  /// tapped. On the front lens the mode is ours to honour, not the camera's.
  Future<void> _toggleFlash() async {
    final next = nextFlashMode(_flashMode, hasLensFlash: _hasLensFlash);
    setState(() => _flashMode = next);
    try {
      await _controller?.setFlashMode(next);
    } catch (e) {
      log('camera_capture: setFlashMode(${next.name}) failed: $e');
    }
  }

  /// Icon reflecting the current [_flashMode].
  IconData _flashIcon() {
    switch (_flashMode) {
      case FlashMode.always:
        return Icons.flash_on;
      case FlashMode.auto:
        return Icons.flash_auto;
      default:
        return Icons.flash_off;
    }
  }

  /// What the flash button says it is set to, matching [_flashIcon].
  String _flashTooltip() {
    switch (_flashMode) {
      case FlashMode.always:
        return 'Flash on';
      case FlashMode.auto:
        return 'Flash auto';
      default:
        return 'Flash off';
    }
  }

  /// Whether the active lens has a real flash lamp (back cameras, in practice).
  bool get _hasLensFlash =>
      _cameras.isNotEmpty &&
      _cameras[_cameraIndex].lensDirection == CameraLensDirection.back;

  /// Whether the flash control should be offered at all.
  ///
  /// Both lenses now: the back one drives the lamp, the front one drives the
  /// white screen. Previously this was back-only, which is why a selfie taken
  /// in a dim room came out dark with no way to fix it.
  bool get _flashSupported => _cameras.isNotEmpty;

  /// Whether this shot should light the subject with the screen.
  ///
  /// Front lens, photo mode, flash explicitly on. Video is excluded — holding
  /// the screen white for the length of a clip would blind the subject and
  /// wreck the recording.
  bool get _usesScreenFlash =>
      !_hasLensFlash && !_isVideoMode && _flashMode == FlashMode.always;

  Future<void> _capture() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    try {
      if (_isVideoMode) {
        if (_isRecording) {
          final file = await c.stopVideoRecording();
          if (!mounted) return;
          Navigator.of(context).pop(CameraCaptureResult(file, 'video'));
        } else {
          await c.startVideoRecording();
          setState(() => _isRecording = true);
        }
      } else {
        await _capturePhoto(c);
      }
    } catch (e) {
      ToastUtil.showErrorMessage('Capture failed');
    }
  }

  /// Takes the photo, lighting the subject with the screen when the front lens
  /// is selected and flash is on.
  ///
  /// A front-lens photo is handed on mirrored, so it matches what the preview
  /// showed (see [photoMatchingPreview]).
  ///
  /// The white overlay is painted and given a beat before the shutter: the
  /// sensor's auto-exposure needs a few frames of the brighter scene, and
  /// firing immediately produces exactly the dark selfie this exists to fix.
  ///
  /// ponytail: an overlay, not a screen-brightness plugin. A white fill is most
  /// of the light and costs no dependency. Add `screen_brightness` only if a
  /// dim-set phone proves it is not enough.
  Future<void> _capturePhoto(CameraController c) async {
    if (_savingPhoto) return;
    _savingPhoto = true;
    // Read before the first await: the lens the shot was framed with.
    final lens = _cameras[_cameraIndex].lensDirection;
    final lightWithScreen = _usesScreenFlash;
    if (lightWithScreen) {
      setState(() => _screenFlashOn = true);
      await Future<void>.delayed(_screenFlashWarmUp);
      if (!mounted) return;
    }

    try {
      final file = await photoMatchingPreview(await c.takePicture(), lens);
      if (!mounted) return;
      Navigator.of(context).pop(CameraCaptureResult(file, 'image'));
    } finally {
      _savingPhoto = false;
      // Always clears, including when takePicture throws — a screen left white
      // is a bricked-looking camera.
      if (mounted && lightWithScreen) {
        setState(() => _screenFlashOn = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(child: _preview(c)),
          // Close.
          SafeArea(
            child: Align(
              alignment: Alignment.topLeft,
              child: IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close, color: Colors.white, size: 28),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
          ),
          // Controls.
          if (_error == null)
            SafeArea(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: EdgeInsets.only(bottom: 24.h),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!_isRecording) _modeToggle(),
                      SizedBox(height: 20.h),
                      _bottomRow(),
                    ],
                  ),
                ),
              ),
            ),
          // Last in the stack so it covers the preview and the controls, the
          // way a real flash would.
          if (_screenFlashOn)
            const Positioned.fill(child: ColoredBox(color: Colors.white)),
        ],
      ),
    );
  }

  Widget _preview(CameraController? c) {
    if (_error != null) {
      return Center(
        child: Text(
          _error!,
          style: const TextStyle(color: Colors.white70, fontSize: 16),
        ),
      );
    }
    if (_initializing || c == null || !c.value.isInitialized) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }
    // Cover-fit the preview so it fills the screen without distortion.
    final size = c.value.previewSize!;
    return FittedBox(
      fit: BoxFit.cover,
      child: SizedBox(
        width: size.height,
        height: size.width,
        child: CameraPreview(c),
      ),
    );
  }

  Widget _modeToggle() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _modeLabel('Photo', selected: !_isVideoMode, videoMode: false),
        SizedBox(width: 28.w),
        _modeLabel('Video', selected: _isVideoMode, videoMode: true),
      ],
    );
  }

  Widget _modeLabel(
    String text, {
    required bool selected,
    required bool videoMode,
  }) {
    // Selected is announced, not only shown by the lime colour and weight.
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: GestureDetector(
        onTap:
            _isRecording
                ? null
                : () => setState(() => _isVideoMode = videoMode),
        behavior: HitTestBehavior.opaque,
        child: Text(
          text,
          style: TextStyle(
            color: selected ? context.reacti.brandFill : Colors.white70,
            fontSize: 15.sp,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
          ),
        ),
      ),
    );
  }

  Widget _bottomRow() {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 32.w),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child:
                  _flashSupported && !_isRecording
                      ? IconButton(
                        tooltip: _flashTooltip(),
                        icon: Icon(_flashIcon(), color: Colors.white, size: 28),
                        onPressed: _toggleFlash,
                      )
                      : const SizedBox(width: 30),
            ),
          ),
          _shutter(),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child:
                  _cameras.length > 1 && !_isRecording
                      ? IconButton(
                        tooltip: 'Switch camera',
                        icon: const Icon(
                          Icons.flip_camera_ios_rounded,
                          color: Colors.white,
                          size: 30,
                        ),
                        onPressed: _flipCamera,
                      )
                      : const SizedBox(width: 30),
            ),
          ),
        ],
      ),
    );
  }

  /// What a screen reader says for the shutter in its current state.
  String get _shutterLabel {
    if (_isRecording) return 'Stop recording';
    return _isVideoMode ? 'Start recording' : 'Take photo';
  }

  Widget _shutter() {
    final recording = _isRecording;
    return Semantics(
      button: true,
      label: _shutterLabel,
      child: GestureDetector(
        onTap: _capture,
        child: Container(
          width: 72.w,
          height: 72.w,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 4.w),
          ),
          child: Center(
            child: Container(
              width: recording ? 28.w : 56.w,
              height: recording ? 28.w : 56.w,
              decoration: BoxDecoration(
                color: recording ? Colors.red : Colors.white,
                shape: recording ? BoxShape.rectangle : BoxShape.circle,
                borderRadius: recording ? BorderRadius.circular(6.r) : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

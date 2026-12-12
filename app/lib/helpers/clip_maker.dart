import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../features/chat/logic/clip_recipe.dart';
import 'clip_end_card.dart';

/// Why a clip could not be made.
class ClipFailure implements Exception {
  /// A failure for [reason].
  const ClipFailure(this.reason);

  /// One of `cancelled` (the person stopped it), `download`, `read`, `write`,
  /// `stuck` (it stopped moving and was given up) or `failed` (anything
  /// else).
  final String reason;

  /// Whether the person stopped it themselves: nothing to show or retry.
  bool get cancelled => reason == 'cancelled';

  @override
  String toString() => 'ClipFailure($reason)';
}

/// Makes the shared clip: one tall video holding a media and the reaction to
/// it, side by side and in step.
///
/// The phone's own video tools do the work (iPhone: `ClipMaker.swift`,
/// Apple's AVFoundation; Android: `ClipMaker.kt`, Google's Media3) following
/// a [ClipRecipe]. A finished clip is kept on the phone under its key, so
/// sharing the same moment again is instant.
///
/// ponytail: kept clips live in the phone's cache folder and are removed by
/// the phone when it needs space, not when their message is deleted (after
/// that no screen leads to them). Delete them with the message if that ever
/// matters.
class ClipMaker {
  static const _channel = MethodChannel('reacti/clip_maker');

  /// Whether this phone can make clips: iPhone and Android. The Share button
  /// is hidden anywhere else.
  bool get available =>
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.android;

  /// Makes the clip and returns the path of the finished mp4.
  ///
  /// [key] names the kept file (letters, digits and dashes). [mediaUrl] is
  /// the photo or video ([mediaIsVideo] says which) and [reactionUrl] the
  /// reaction; [recipe] says where each sits and what plays when. The clip
  /// ends on the end card ([clipEndCard]). [onProgress] gets 0 to 1 while it
  /// works. Throws [ClipFailure].
  Future<String> make({
    required String key,
    required String mediaUrl,
    required bool mediaIsVideo,
    required String reactionUrl,
    required ClipRecipe recipe,
    void Function(double fraction)? onProgress,
  }) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'progress') {
        onProgress?.call((call.arguments as num).toDouble());
      }
    });
    try {
      final path = await _channel.invokeMethod<String>('make', {
        ...recipe.toMap(),
        'key': key,
        'mediaUrl': mediaUrl,
        'mediaIsVideo': mediaIsVideo,
        'reactionUrl': reactionUrl,
        'endCard': await clipEndCard(),
      });
      if (path == null) throw const ClipFailure('failed');
      return path;
    } on PlatformException catch (error) {
      throw ClipFailure(error.code);
    } on MissingPluginException {
      throw const ClipFailure('failed');
    } finally {
      _channel.setMethodCallHandler(null);
    }
  }

  /// Where the face is in the video at [url]: its middle, as fractions of
  /// the picture from the top-left corner. Null when no face was found or
  /// the phone could not look.
  ///
  /// The phone's own face finder looks at a few moments of the video
  /// (iPhone: Apple's Vision; Android: its built-in finder). An answer is
  /// remembered, so the screen and the clip made from it agree and nothing
  /// is looked up twice.
  ///
  /// ponytail: remembered for as long as the app runs, a few numbers per
  /// reaction watched. Cap it if a session ever watches thousands.
  Future<Offset?> findFace(String url) => _faces[url] ??= _lookForFace(url);

  final Map<String, Future<Offset?>> _faces = {};

  Future<Offset?> _lookForFace(String url) async {
    Offset? face;
    try {
      final found =
          available
              ? await _channel.invokeMethod<List<Object?>>('findFace', url)
              : null;
      if (found != null && found.length == 2) {
        face = Offset(
          (found[0]! as num).toDouble().clamp(0.0, 1.0),
          (found[1]! as num).toDouble().clamp(0.0, 1.0),
        );
      }
    } catch (_) {
      // No face finder here, or it broke: the middle of the picture is used.
    }
    // "Not found" may be a bad connection: look again next time.
    if (face == null) unawaited(_faces.remove(url));
    return face;
  }

  /// Stops the clip being made; its [make] then throws a cancelled
  /// [ClipFailure].
  Future<void> cancel() => _channel.invokeMethod<void>('cancel');

  /// Adds the clip at [path] to the phone's Photos (on Android the gallery's
  /// Movies/Reacti folder). iPhone asks once for permission to add; Android
  /// asks only on version 9 and older. False when that was refused or the
  /// save failed.
  Future<bool> saveToPhotos(String path) async {
    try {
      return await _channel.invokeMethod<bool>('saveToPhotos', path) ?? false;
    } catch (_) {
      return false;
    }
  }
}

/// Shared [ClipMaker]; tests reassign it to a fake, like `callStatus`.
ClipMaker clipMaker = ClipMaker();

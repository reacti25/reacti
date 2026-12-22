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
        'endCard': await clipEndCard(recipe.height),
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

  /// Where the face is through the video at [source] (an address or a file
  /// on the phone), as [FaceFraming.fromRaw] reads it: how many moments were
  /// looked at, then the time and the face's box for each moment that showed
  /// one. Null when the phone could not look at all (no face finder here, or
  /// the video could not be read), which is not the same as "no face".
  ///
  /// The phone's own face finder does the looking, twice a second (iPhone:
  /// Apple's Vision; Android: Google's ML Kit). Nothing leaves the phone.
  Future<List<double>?> trackFace(String source) async {
    if (!available) return null;
    try {
      final found = await _channel.invokeMethod<List<Object?>>(
        'trackFace',
        source,
      );
      return found?.map((value) => (value! as num).toDouble()).toList();
    } catch (_) {
      return null;
    }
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

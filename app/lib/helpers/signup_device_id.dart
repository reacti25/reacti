/// The phone's own id, sent once with sign-up so the server can limit how
/// many accounts one phone creates.
///
/// This is not the id kept under `kKeyDeviceID`: on Android that one is the
/// OS build id, which every phone of the same model shares.
library;

import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/services.dart';

/// Answered natively in `MainActivity.kt` with `Settings.Secure.ANDROID_ID`.
const _channel = MethodChannel('reacti/device');

/// Returns this phone's id for the sign-up account limit, or null when the
/// phone gives none.
///
/// Android: `ANDROID_ID` (per phone and per app signing key). iOS:
/// `identifierForVendor`. Any other platform, an empty id, a slow answer or
/// an error gives null, and the server then skips the limit: a missing id
/// must never stop a sign-up.
///
/// [os] is `Platform.operatingSystem` unless a test passes its own.
Future<String?> signupDeviceId({String? os}) async {
  try {
    final id = switch (os ?? Platform.operatingSystem) {
      'android' => await _channel
          .invokeMethod<String>('androidId')
          .timeout(const Duration(seconds: 1)),
      'ios' => (await DeviceInfoPlugin().iosInfo).identifierForVendor,
      _ => null,
    };
    return (id == null || id.isEmpty) ? null : id;
  } catch (_) {
    return null;
  }
}

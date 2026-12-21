// Pins the Android push wiring that no widget test can see (plan Step 6).
//
// Three places must name the same notification channels: the channels the app
// creates (kAndroidPushChannelId and one per kind), the manifest's default
// channel (Android's fallback), and the backend's payload. If they
// drift apart, pushes quietly fall back to a low-importance channel: no banner,
// and nothing fails loudly. Reads the source files directly; the built-APK side
// is checked in CI (flutter-ci.yml).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/helpers/notification_services.dart';

void main() {
  final manifest =
      File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

  /// The android:value / android:resource of the meta-data named [name].
  String? metaData(String name) => RegExp(
    'android:name="${RegExp.escape(name)}"\\s+android:(?:value|resource)="([^"]+)"',
  ).firstMatch(manifest)?.group(1);

  test('manifest default channel matches the channel the app creates', () {
    expect(
      metaData('com.google.firebase.messaging.default_notification_channel_id'),
      kAndroidPushChannelId,
    );
  });

  test('manifest default icon is the silhouette the app uses', () {
    expect(
      metaData('com.google.firebase.messaging.default_notification_icon'),
      kAndroidPushIcon,
    );
  });

  test('the silhouette icon exists at every density', () {
    final name = kAndroidPushIcon.split('/').last;
    for (final dpi in ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
      final png = File('android/app/src/main/res/drawable-$dpi/$name.png');
      expect(png.existsSync(), isTrue, reason: '${png.path} is missing');
    }
  });

  final helper = File('../backend/app/Helpers/Helper.php').readAsStringSync();

  test('the backend falls back to the same channel', () {
    expect(helper, contains("'$kAndroidPushChannelId'"));
  });

  test('the backend names the same channel for each kind', () {
    final kinds = RegExp(r"KIND_CHANNELS = \[([^\]]*)\]").firstMatch(helper)!;
    expect(
      RegExp(r"'([a-z_]+)'").allMatches(kinds.group(1)!).map((m) => m.group(1)),
      kAndroidKindChannels.keys,
    );
  });
}

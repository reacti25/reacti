// The iPhone files that Google and Apple sign-in need outside the Dart code.
// Without them the buttons show but signing in fails, and no Dart test notices.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final build in ['Debug', 'Profile', 'Release']) {
    test('the $build iPhone build may use Sign in with Apple', () {
      final entitlements =
          File('ios/Runner/Runner$build.entitlements').readAsStringSync();
      expect(
        entitlements,
        matches(
          RegExp(
            r'<key>com\.apple\.developer\.applesignin</key>\s*'
            r'<array>\s*<string>Default</string>\s*</array>',
          ),
        ),
      );
    });
  }

  test('the iPhone app accepts the return link from Google', () {
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    final identity =
        File('ios/Flutter/AppIdentity.xcconfig').readAsStringSync();
    expect(plist, contains(r'<string>$(GOOGLE_URL_SCHEME)</string>'));
    // Never empty: the App Store refuses an app with an empty link type.
    expect(
      identity,
      matches(RegExp(r'^GOOGLE_URL_SCHEME = \S+', multiLine: true)),
    );
  });
}

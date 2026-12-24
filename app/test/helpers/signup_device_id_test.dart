// Tests for the phone id sent with sign-up (lib/helpers/signup_device_id.dart).
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/helpers/signup_device_id.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('reacti/device');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  /// Makes the native side answer `androidId` with [answer].
  void nativeAnswers(Future<Object?> Function() answer) {
    messenger.setMockMethodCallHandler(
      channel,
      (call) => call.method == 'androidId' ? answer() : null,
    );
  }

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('Android returns the id the native side gives', () async {
    nativeAnswers(() async => 'a1b2c3d4e5f60718');

    expect(await signupDeviceId(os: 'android'), 'a1b2c3d4e5f60718');
  });

  test('Android returns null for an empty id', () async {
    nativeAnswers(() async => '');

    expect(await signupDeviceId(os: 'android'), isNull);
  });

  test('Android returns null when the native side fails', () async {
    nativeAnswers(() async => throw PlatformException(code: 'boom'));

    expect(await signupDeviceId(os: 'android'), isNull);
  });

  test('Android returns null when the channel is missing', () async {
    expect(await signupDeviceId(os: 'android'), isNull);
  });

  test('a platform without an id returns null', () async {
    expect(await signupDeviceId(os: 'windows'), isNull);
  });
}

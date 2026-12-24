// Unit tests for the redactSensitive helper used by the Dio Logger
// interceptor. The interceptor itself is gated on kDebugMode in
// production, but redaction is defence-in-depth: bearer tokens, OTPs,
// and passwords should never appear in any log output.

import 'package:reacti_app/networks/dio/log.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('redactSensitive', () {
    test('redacts an Authorization header (case-insensitive)', () {
      final result = redactSensitive({
        'Authorization': 'Bearer abc.def.ghi',
        'Accept': 'application/json',
      });

      expect(result['Authorization'], '<redacted>');
      expect(result['Accept'], 'application/json');
    });

    test('redacts authorization with lowercase key too', () {
      final result = redactSensitive({'authorization': 'Bearer xyz'});
      expect(result['authorization'], '<redacted>');
    });

    test('redacts password, otp, token in a request body', () {
      final result = redactSensitive({
        'email': 'a@b.com',
        'password': 'hunter2',
        'otp': '0421',
        'token': 'reset-token-here',
      });

      expect(result['email'], 'a@b.com');
      expect(result['password'], '<redacted>');
      expect(result['otp'], '<redacted>');
      expect(result['token'], '<redacted>');
    });

    test('walks into nested maps and lists', () {
      final result = redactSensitive({
        'data': {
          'user': {'email': 'a@b.com', 'access_token': 'jwt-here'},
          'logs': [
            {'msg': 'ok'},
            {'msg': 'failed', 'otp': '1234'},
          ],
        },
      });

      expect(result['data']['user']['email'], 'a@b.com');
      expect(result['data']['user']['access_token'], '<redacted>');
      expect(result['data']['logs'][1]['otp'], '<redacted>');
      expect(result['data']['logs'][0]['msg'], 'ok');
    });

    test('redacts the reset token and every password field', () {
      final result = redactSensitive({
        'email': 'a@b.com',
        'reset_password_token': 'reset-here',
        'current_password': 'old-secret',
        'new_password': 'new-secret',
        'new_password_confirmation': 'new-secret',
      });

      expect(result['email'], 'a@b.com');
      expect(result['reset_password_token'], '<redacted>');
      expect(result['current_password'], '<redacted>');
      expect(result['new_password'], '<redacted>');
      expect(result['new_password_confirmation'], '<redacted>');
    });

    test('leaves scalars and non-collection types alone', () {
      expect(redactSensitive('hello'), 'hello');
      expect(redactSensitive(42), 42);
      expect(redactSensitive(null), isNull);
    });
  });

  group('isSensitiveKey', () {
    test('covers the listed keys, any password, and any token or otp', () {
      for (final key in [
        'Authorization',
        'OTP',
        'signup_otp',
        'fcm_token',
        'Reset_Password_Token',
        'old_password',
        'authorization_code',
        'id_token',
      ]) {
        expect(isSensitiveKey(key), isTrue, reason: key);
      }
    });

    test('leaves ordinary fields readable', () {
      for (final key in [
        'email',
        'message',
        'chat_id',
        'tokens_left',
        'code',
      ]) {
        expect(isSensitiveKey(key), isFalse, reason: key);
      }
    });
  });
}

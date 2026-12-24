// Tests for asking Google or Apple who somebody is (social_proof.dart).

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:reacti_app/features/auth/data/social_proof.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

/// Google without a phone: answers [authenticate] with [idToken] or [error].
class _FakeGoogle extends Fake
    with MockPlatformInterfaceMixin
    implements GoogleSignInPlatform {
  /// What the account window answers with.
  String? idToken = 'google-token';

  /// Thrown by the account window instead of answering, when set.
  Object? error;

  /// Thrown while starting up, when set.
  Object? initError;

  /// How often the plugin was started.
  int inits = 0;

  @override
  Future<void> init(InitParameters params) async {
    inits++;
    if (initError != null) throw initError!;
  }

  @override
  Stream<AuthenticationEvent>? get authenticationEvents => null;

  @override
  bool supportsAuthenticate() => true;

  @override
  Future<AuthenticationResults> authenticate(
    AuthenticateParameters params,
  ) async {
    if (error != null) throw error!;
    return AuthenticationResults(
      user: const GoogleSignInUserData(email: 'maya@gmail.test', id: '1'),
      authenticationTokens: AuthenticationTokenData(idToken: idToken),
    );
  }
}

/// Makes Apple's window answer with [answer] until the test ends.
void _appleAnswers(Future<Object?> Function() answer) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    SignInWithApple.channel,
    (call) => answer(),
  );
  addTearDown(
    () => messenger.setMockMethodCallHandler(SignInWithApple.channel, null),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Google', () {
    // The plugin is started once per app run, so these share one fake.
    final google = _FakeGoogle();
    setUpAll(() => GoogleSignInPlatform.instance = google);
    setUp(() {
      google
        ..idToken = 'google-token'
        ..error = null
        ..initError = null;
    });

    // Must stay first: after one good start the plugin is never started again.
    test('a failed start is tried again on the next tap', () async {
      google.initError = PlatformException(code: 'broken');
      await expectLater(
        askProvider(SocialProvider.google),
        throwsA(isA<PlatformException>()),
      );

      google.initError = null;
      final proof = await askProvider(SocialProvider.google);

      expect(proof?.idToken, 'google-token');
      expect(google.inits, 2);
    });

    test('gives the signed proof, and starts the plugin only once', () async {
      final before = google.inits;
      await askProvider(SocialProvider.google);
      final proof = await askProvider(SocialProvider.google);

      expect(proof?.provider, SocialProvider.google);
      expect(proof?.idToken, 'google-token');
      expect(proof?.authorizationCode, isNull);
      expect(google.inits, before);
    });

    test('closing the window is not an error', () async {
      google.error = const GoogleSignInException(
        code: GoogleSignInExceptionCode.canceled,
      );

      expect(await askProvider(SocialProvider.google), isNull);
    });

    test('any other failure is passed on', () async {
      google.error = const GoogleSignInException(
        code: GoogleSignInExceptionCode.clientConfigurationError,
      );

      await expectLater(
        askProvider(SocialProvider.google),
        throwsA(isA<GoogleSignInException>()),
      );
    });

    test('an answer without a proof is a failure', () async {
      google.idToken = null;

      await expectLater(askProvider(SocialProvider.google), throwsStateError);
    });

    test('is not offered in a build without its Google ids', () {
      expect(googleConfigured, isFalse);
    });
  });

  group('Apple', () {
    /// Apple's answer on the first sign-in, the only one with the name.
    Map<String, Object?> answer({String? token = 'apple-token'}) => {
      'type': 'appleid',
      'userIdentifier': '001',
      'givenName': 'Maya',
      'familyName': 'Levi',
      'identityToken': token,
      'authorizationCode': 'apple-code',
    };

    test('gives the proof, the one-time code and the name', () async {
      _appleAnswers(() async => answer());

      final proof = await askProvider(SocialProvider.apple);

      expect(proof?.provider, SocialProvider.apple);
      expect(proof?.idToken, 'apple-token');
      expect(proof?.authorizationCode, 'apple-code');
      expect(proof?.firstName, 'Maya');
      expect(proof?.lastName, 'Levi');
    });

    test('closing the window is not an error', () async {
      _appleAnswers(
        () async =>
            throw PlatformException(code: 'authorization-error/canceled'),
      );

      expect(await askProvider(SocialProvider.apple), isNull);
    });

    test('any other failure is passed on', () async {
      _appleAnswers(
        () async => throw PlatformException(code: 'authorization-error/failed'),
      );

      await expectLater(
        askProvider(SocialProvider.apple),
        throwsA(isA<SignInWithAppleException>()),
      );
    });

    test('an answer without a proof is a failure', () async {
      _appleAnswers(() async => answer(token: null));

      await expectLater(askProvider(SocialProvider.apple), throwsStateError);
    });
  });
}

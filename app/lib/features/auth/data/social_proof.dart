// Asks Google or Apple who is holding the phone. The phone's own sign-in sheet
// does the asking; this file only turns its answer into a [SocialProof] the
// server can check.

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

/// A company that can vouch for a person. The enum's `name` is what the server
/// expects in the `provider` field.
enum SocialProvider {
  /// "Continue with Google".
  google('Google'),

  /// "Continue with Apple".
  apple('Apple');

  const SocialProvider(this.label);

  /// The company's name as the user reads it.
  final String label;
}

/// What the sign-in sheet handed back, ready to send to the server.
///
/// [idToken] and [authorizationCode] are credentials: never log or store them.
class SocialProof {
  /// Creates a proof; only Apple gives an [authorizationCode].
  const SocialProof({
    required this.provider,
    required this.idToken,
    this.authorizationCode,
    this.firstName,
    this.lastName,
  });

  /// Who vouches for the person.
  final SocialProvider provider;

  /// The signed statement the server verifies.
  final String idToken;

  /// Apple's one-time code, which lets the server cancel the link when the
  /// account is deleted. Null for Google.
  final String? authorizationCode;

  /// First name, when the provider shared it. Apple does so only the first time.
  final String? firstName;

  /// Last name, when the provider shared it.
  final String? lastName;
}

/// Google's id for our server. Android needs it to issue a token at all.
const _googleServerClientId = String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID');

/// Google's id for the iPhone app. Unused on Android.
const _googleIosClientId = String.fromEnvironment('GOOGLE_IOS_CLIENT_ID');

/// Whether this build carries the Google ids it needs on this phone. Without
/// them the Google sheet can only fail, so its button is hidden.
bool get googleConfigured =>
    _googleServerClientId.isNotEmpty &&
    (defaultTargetPlatform != TargetPlatform.iOS ||
        _googleIosClientId.isNotEmpty);

/// The one start-up call Google's package allows per app run.
Future<void>? _googleReady;

/// Shows [provider]'s sign-in sheet and returns its proof.
///
/// Returns null when the person closes the sheet. Throws when the sheet fails
/// or hands back no id token.
Future<SocialProof?> askProvider(SocialProvider provider) => switch (provider) {
  SocialProvider.google => _askGoogle(),
  SocialProvider.apple => _askApple(),
};

/// Prepares Google's package once; a failed start is forgotten so the next tap
/// can try again.
Future<void> _startGoogle() async {
  try {
    await (_googleReady ??= GoogleSignIn.instance.initialize(
      clientId: _googleIosClientId.isEmpty ? null : _googleIosClientId,
      serverClientId:
          _googleServerClientId.isEmpty ? null : _googleServerClientId,
    ));
  } catch (_) {
    _googleReady = null;
    rethrow;
  }
}

/// Runs Google's sheet; see [askProvider] for the outcomes.
Future<SocialProof?> _askGoogle() async {
  await _startGoogle();
  try {
    final account = await GoogleSignIn.instance.authenticate();
    return SocialProof(
      provider: SocialProvider.google,
      idToken: _required(account.authentication.idToken),
    );
  } on GoogleSignInException catch (error) {
    if (error.code == GoogleSignInExceptionCode.canceled) return null;
    rethrow;
  }
}

/// Runs Apple's sheet; see [askProvider] for the outcomes.
Future<SocialProof?> _askApple() async {
  try {
    final credential = await SignInWithApple.getAppleIDCredential(
      scopes: [
        AppleIDAuthorizationScopes.email,
        AppleIDAuthorizationScopes.fullName,
      ],
    );
    return SocialProof(
      provider: SocialProvider.apple,
      idToken: _required(credential.identityToken),
      authorizationCode: credential.authorizationCode,
      firstName: credential.givenName,
      lastName: credential.familyName,
    );
  } on SignInWithAppleAuthorizationException catch (error) {
    if (error.code == AuthorizationErrorCode.canceled) return null;
    rethrow;
  }
}

/// Returns [idToken], or throws: a proof without one proves nothing.
String _required(String? idToken) =>
    idToken ?? (throw StateError('The provider returned no id token'));

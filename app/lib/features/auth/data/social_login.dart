// Trades a Google or Apple proof for a Reacti session (POST /social-login).
//
// One call covers both cases: someone the server knows is logged in, and a new
// person is asked for a birthday and an @name first, then sent through again.

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../../analytics/activation_funnel.dart';
import '../../../analytics/analytics_buckets.dart';
import '../../../analytics/analytics_locator.dart';
import '../../../analytics/events.dart';
import '../../../helpers/signup_device_id.dart';
import '../../../networks/api_error.dart';
import '../../../networks/dio/dio.dart';
import '../../../networks/endpoints.dart';
import '../model/login_response.dart';
import 'social_proof.dart';
import 'start_session.dart';

/// How a [socialLogin] call ended.
sealed class SocialLoginResult {
  const SocialLoginResult();
}

/// The person is logged in and the session is stored.
final class SocialSignedIn extends SocialLoginResult {
  /// Creates the result around the server's answer.
  const SocialSignedIn(this.response);

  /// The server's answer, with the account that is now logged in.
  final LoginResponse response;
}

/// Nobody has this account yet: ask for a birthday and an @name.
final class SocialNeedsDetails extends SocialLoginResult {
  /// Creates the result with what to fill in for the person.
  const SocialNeedsDetails({this.firstName, this.lastName, this.username});

  /// The first name the provider knows, if any.
  final String? firstName;

  /// The last name the provider knows, if any.
  final String? lastName;

  /// A free @name the server suggests, without the @, if any.
  final String? username;
}

/// The server said no, or could not be reached.
final class SocialLoginFailed extends SocialLoginResult {
  /// Creates the result with a line that is safe to show.
  const SocialLoginFailed(this.message);

  /// What to tell the person.
  final String message;
}

/// What a new person adds to their proof to get an account.
class SocialDetails {
  /// Creates the details; [dateOfBirth] is `yyyy-MM-dd`.
  const SocialDetails({
    required this.firstName,
    required this.username,
    required this.dateOfBirth,
    this.lastName,
  });

  /// At least 2 letters.
  final String firstName;

  /// At least 2 letters, or null when left empty.
  final String? lastName;

  /// The @name the person chose, without the @; the server says if it is taken.
  final String username;

  /// Birthday as `yyyy-MM-dd`; the server applies the minimum age to it.
  final String dateOfBirth;
}

/// Sends [proof] to the server, with [details] when a new account is made.
///
/// Stores the session when the server gives one. Never throws: every failure
/// comes back as a [SocialLoginFailed].
Future<SocialLoginResult> socialLogin(
  SocialProof proof, {
  SocialDetails? details,
}) async {
  try {
    final response = await postHttp(
      EndPoints.socialLogin(),
      await _body(proof, details),
    );
    final answer = LoginResponse.fromJson(response.data);
    final data = answer.data!;
    if (data.signupRequired) {
      unawaited(_track(() => _reach(Events.registerStarted, proof)));
      // Apple shares the name only once, on the phone, so the proof's copy is
      // the fallback for a server that found none in the id token.
      return SocialNeedsDetails(
        firstName: data.firstName ?? proof.firstName,
        lastName: data.lastName ?? proof.lastName,
        username: _withoutAt(data.username),
      );
    }
    await startSession(data);
    unawaited(
      _track(
        () =>
            details == null ? _reportLogin(proof) : _reportSignUp(proof, data),
      ),
    );
    return SocialSignedIn(answer);
  } catch (error) {
    if (details == null) {
      unawaited(_track(() => _reportFailedLogin(proof, error)));
    }
    return SocialLoginFailed(
      error is DioException
          ? apiErrorMessage(error)
          : "Something went wrong. Please try again.",
    );
  }
}

/// Builds the request; optional fields are left out rather than sent empty.
Future<Map<String, String>> _body(
  SocialProof proof,
  SocialDetails? details,
) async {
  final deviceId = await signupDeviceId();
  return {
    "provider": proof.provider.name,
    "id_token": proof.idToken,
    if (proof.authorizationCode != null)
      "authorization_code": proof.authorizationCode!,
    if (deviceId != null) "device_id": deviceId,
    if (details != null) ...{
      "first_name": details.firstName,
      if (details.lastName != null) "last_name": details.lastName!,
      "username": details.username,
      "date_of_birth": details.dateOfBirth,
    } else ...{
      // Apple tells the name only to the phone, and the server suggests the
      // @name from it. Shorter names are left out: the server refuses them.
      if (_isName(proof.firstName)) "first_name": proof.firstName!,
      if (_isName(proof.lastName)) "last_name": proof.lastName!,
    },
  };
}

/// Whether [name] is long enough for the server to accept it as a name.
bool _isName(String? name) => (name ?? '').length >= 2;

/// The server's `username` without its leading @, or null when there is none.
String? _withoutAt(Object? username) =>
    username is String && username.isNotEmpty
        ? username.replaceFirst('@', '')
        : null;

/// Runs [report] and swallows its errors: measurement must never break a
/// sign-in.
Future<void> _track(FutureOr<void> Function() report) async {
  try {
    await report();
  } catch (error) {
    if (kDebugMode) debugPrint('social login analytics failed: $error');
  }
}

/// Marks a sign-up step, with the provider as its method.
Future<void> _reach(String event, SocialProof proof) =>
    ActivationFunnel.reach(event, extra: {Props.method: proof.provider.name});

/// Counts the account in [data], made a moment ago, as a finished sign-up.
Future<void> _reportSignUp(SocialProof proof, Data data) {
  analytics.identify(data.id.toString());
  return _reach(Events.signupCompleted, proof);
}

/// Counts a known account coming back as a login.
void _reportLogin(SocialProof proof) {
  analytics.track(Events.loginResult, {
    Props.method: proof.provider.name,
    Props.result: 'success',
  });
}

/// Records a refused or broken login with a coarse reason.
void _reportFailedLogin(SocialProof proof, Object error) {
  analytics.track(Events.loginResult, {
    Props.method: proof.provider.name,
    Props.result: 'failure',
    Props.failureReason: failureReasonFromError(error),
  });
}

import '../../../networks/dio/dio.dart';
import '../../../networks/endpoints.dart';

/// Asks the server to email a new sign-up code.
///
/// The server keeps a pending registration for five minutes; after that it
/// answers that there is nothing to resend and the person has to sign up
/// again. Not `final`, so a test can pass a fake that `implements` it.
class ResendSignupCodeApi {
  /// Creates the data source.
  const ResendSignupCodeApi();

  /// Requests a new code for the pending registration of [email].
  ///
  /// Returns whether the server sent one. It never throws: no connection, an
  /// expired registration and a rate limit all come back as `false`.
  Future<bool> resend(String email) async {
    try {
      final response = await postHttp(EndPoints.resendRegisterOtp(), {
        'email': email,
      });
      return response.statusCode == 200 || response.statusCode == 201;
    } catch (_) {
      return false;
    }
  }
}

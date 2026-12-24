import 'dart:convert';

import 'package:dio/dio.dart';

import '/networks/endpoints.dart';
import '../../../../../networks/dio/dio.dart';
import '../../../../../networks/exception_handler/data_source.dart';

/// HTTP data source for the account-registration step.
///
/// Wraps the `POST` call that creates a new user account; the backend then
/// sends a verification OTP that must be confirmed via [SignUpVerifyApi].
/// Implemented as a lazy singleton so callers share one instance.
/// Not `final` so a test can supply a fake via `implements SignUpApi`.
class SignUpApi {
  /// The single shared [SignUpApi] instance.
  static final SignUpApi _singleton = SignUpApi._internal();

  /// Private constructor backing the singleton; prevents external creation.
  SignUpApi._internal();

  /// The lazily-created shared [SignUpApi] instance.
  static SignUpApi get instance => _singleton;

  /// Registers a new user account.
  ///
  /// [fName] and [lName] are the user's first/last name, [email] their
  /// address, [dateOfBirth] their birthdate as `yyyy-MM-dd` (the backend's
  /// age gate rejects anything under the minimum age) and [password] the
  /// chosen password. [deviceId] identifies this phone so the server can
  /// limit how many accounts one phone creates; it is left out when null.
  /// Returns the decoded response map on HTTP 200. Throws the default
  /// [Failure] for any other status code and rethrows transport
  /// errors.
  Future<Map> signup({
    required String fName,
    required String lName,
    required String email,
    required String dateOfBirth,
    required String password,
    String? deviceId,
  }) async {
    try {
      Map data = {
        "first_name": fName,
        "last_name": lName,
        "email": email,
        "date_of_birth": dateOfBirth,
        "password": password,
        // The form has one password field (with a show/hide eye), but
        // servers already live still require the confirmation to match.
        "password_confirmation": password,
        if (deviceId != null) "device_id": deviceId,
      };

      Response response = await postHttp(EndPoints.signup(), data);

      if (response.statusCode == 200) {
        final data = json.decode(json.encode(response.data));
        return data;
      } else {
        throw const Failure();
      }
    } catch (error) {
      rethrow;
    }
  }
}

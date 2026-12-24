// Turns a server answer that carries an access token into a logged-in app.
// Every way in (password, email code, Google, Apple) goes through here, so
// they cannot drift apart in what they store.

import '../../../constants/app_constants.dart';
import '../../../helpers/di.dart';
import '../../../networks/auth_token_store.dart';
import '../../../networks/dio/dio.dart';
import '../model/login_response.dart';

/// Stores the session in [data] and authenticates every later request.
///
/// The access token goes to the secure store ([AuthTokenStore]); GetStorage is
/// plain text, so it only gets the logged-in flag and the user id. Throws when
/// [data] has no token, because there is no session to start.
Future<void> startSession(Data data) async {
  final token = data.token!;
  await AuthTokenStore.instance.save(token);
  appData.write(kKeyIsLoggedIn, true);
  appData.write(kKeyUserId, data.id);
  DioSingleton.instance.update(token);
}

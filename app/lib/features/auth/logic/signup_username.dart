// The decision behind the "Your @name" screen: whether a fresh sign-up gets
// it, and with which name filled in.
import '../model/login_response.dart';

/// The @name (without the @) to offer right after the sign-up code, or null
/// to go straight into the app.
///
/// Null when [response] lacks the server's `can_pick_username` marker: an
/// older server has no free first pick, so a change there would use up the
/// user's one change per 14 days.
String? usernameToOffer(LoginResponse? response) {
  final data = response?.data;
  if (data == null || !data.canPickUsername) return null;
  final name = data.username;
  return name is String && name.isNotEmpty ? name.replaceFirst('@', '') : null;
}

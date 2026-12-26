// Where a brand-new account goes first, however it was made (email code,
// Google, Apple).

import '../../../constants/app_constants.dart';
import '../../../helpers/all_routes.dart';
import '../../../helpers/di.dart';
import '../../../helpers/navigation_service.dart';
import '../logic/signup_username.dart';
import '../model/login_response.dart';

/// Takes the owner of a new account into the app.
///
/// Goes to the "Your @name" screen when [response] offers the free first pick,
/// else straight into the app (older server).
void enterNewAccount(LoginResponse? response) {
  // Mark this as a fresh sign-up so the first entry to the app offers the
  // one-time appearance picker.
  appData.write(kKeyJustSignedUp, true);
  final name = usernameToOffer(response);
  if (name == null) {
    NavigationService.navigateToReplacementUntil(Routes.navigationScreen);
    return;
  }
  NavigationService.navigateToWithArgs(Routes.signupUsernameRoute, {
    'suggested': name,
  });
}

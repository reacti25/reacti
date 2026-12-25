import 'dart:io';

import 'package:reacti_app/features/auth/presentation/forgot_pass/forgot_password_screen.dart';
import 'package:reacti_app/features/auth/presentation/reset_pass/reset_password_screen.dart';
import 'package:reacti_app/features/auth/presentation/signup/signup_screen.dart';
import 'package:reacti_app/features/auth/presentation/verify_otp/verify_otp_screen.dart';
import 'package:reacti_app/features/block/presentation/block_screen.dart';
import 'package:reacti_app/features/change_password/presentation/change_password_screen.dart';
import 'package:reacti_app/features/analytics_settings/presentation/analytics_settings_screen.dart';
import 'package:reacti_app/features/profile/presentation/appearance_settings_screen.dart';
import 'package:reacti_app/features/profile/presentation/settings_screen.dart';
import 'package:reacti_app/features/profile/presentation/read_receipts_settings_screen.dart';
import 'package:reacti_app/features/profile/presentation/notification_settings_screen.dart';
import 'package:reacti_app/features/chat/presentation/group_inbox_screen.dart';
import 'package:reacti_app/features/chat/presentation/inbox_screen.dart';
import 'package:reacti_app/features/create_group/presentation/create_group_screen.dart';
import 'package:reacti_app/features/edit_group/presentation/edit_group_screen.dart';
import 'package:reacti_app/features/edit_profile/presentation/edit_profile_screen.dart';
import 'package:reacti_app/features/group_details/presentation/group_details_screen.dart';
import 'package:reacti_app/features/navigation/presentation/navigation_screen.dart';
import 'package:reacti_app/features/permission/presentation/permission_list_screen.dart';
import 'package:reacti_app/features/privacy/presentation/privacy_screen.dart';
import 'package:reacti_app/features/report/presentation/report_screen.dart';
import 'package:reacti_app/features/search/presentation/search_screen.dart';
import 'package:reacti_app/features/terms/presentation/terms_screen.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show MaterialPageRoute;

import '../features/auth/presentation/login/login_screen.dart';
import '../features/auth/presentation/signup_username/signup_username_screen.dart';
import '../features/auth/presentation/social_details/social_details_screen.dart';
import '../features/auth/presentation/signup_verify_otp/signup_verify_otp_screen.dart';
import '../features/group_member/presentation/add_member_screen.dart';

/// Central registry of named route strings used throughout the app.
///
/// Exists so screen navigation references symbolic constants instead of
/// loose string literals, keeping route names consistent and refactor-safe.
final class Routes {
  Routes._();

  /// Route for the main bottom-navigation host screen.
  static const String navigationScreen = '/navigation_screen';

  /// Route for the login screen.
  static const String loginScreen = '/login_screen';

  /// Route for the account sign-up screen.
  static const String signupScreen = '/signup_screen';

  /// Route for the OTP verification step that follows sign-up.
  static const String signupVerifyOtpRoute = '/signupVerifyOtpRoute';

  /// The "Your @name" screen shown once, right after the sign-up code.
  static const String signupUsernameRoute = '/signupUsernameRoute';

  /// Name, birthday and terms for a new Google or Apple user.
  static const String socialDetailsRoute = '/socialDetailsRoute';

  /// Route for the forgot-password screen.
  static const String forgetPassRoute = '/forget_pass_screen';

  /// Route for verifying the OTP sent during password recovery.
  static const String verifyOtpRoute = '/verify_otp_screen';

  /// Route for the privacy policy screen.
  static const String privacyRoute = '/privacy_screen';

  /// Route for the analytics opt-out (usage data) settings screen.
  static const String analyticsSettingsRoute = '/analytics_settings_screen';
  static const String appearanceRoute = '/appearance_settings_screen';
  static const String settingsRoute = '/settings_screen';
  static const String readReceiptsRoute = '/read_receipts_settings_screen';

  /// Route for the sound & vibration settings screen.
  static const String notificationSettingsRoute =
      '/notification_settings_screen';

  /// Route for the terms-of-service screen.
  static const String termsRoute = '/terms_screen';

  /// Route for the reset-password screen reached via a recovery token.
  static const String resetPassScreen = '/resetPassScreen';

  /// Route for the user/group search screen.
  static const String searchRoute = '/searchScreen';

  /// Route for the one-to-one chat inbox screen.
  static const String inboxRoute = '/inboxScreen';

  /// Route for the group chat inbox screen.
  static const String groupInboxRoute = '/groupInboxScreen';

  /// Route for the group details screen.
  static const String groupDetailsRoute = '/groupDetailsScreen';

  /// Route for the edit-profile screen.
  static const String editProfileRoute = '/edit_profile_screen';

  /// Route for the change-password screen.
  static const String changePasswordRoute = '/change_password_screen';

  /// Route for the permission list screen.
  static const String permissionRoute = '/permission_screen';

  /// Route for the create-group screen.
  static const String createGroupRoute = '/create_group_screen';

  /// Route for the report-user screen.
  static const String reportUserRoute = '/report_user_screen';

  /// Route for the blocked-users screen.
  static const String blockRoute = '/block_screen';

  /// Route for the add-member-to-group screen.
  static const String addMemberRoute = '/add_member_screen';

  /// Route for the edit-group screen.
  static const String editGroupRoute = '/edit_group_screen';
}

/// Builds [Route] objects for the named routes declared in [Routes].
///
/// Wired into `MaterialApp.onGenerateRoute` so every `Navigator.pushNamed`
/// call resolves to the correct screen. Each platform gets its own native
/// screen transition: [MaterialPageRoute] on Android (it used to be a 1 ms
/// fade, so screens just snapped), [CupertinoPageRoute] on iOS.
final class RouteGenerator {
  RouteGenerator._();

  /// Resolves [settings] into a concrete [Route] for the requested screen.
  ///
  /// Matches `settings.name` against the constants in [Routes], forwarding
  /// any `settings.arguments` map entries into the target screen's
  /// constructor. Returns `null` for unrecognised route names so the
  /// navigator can apply its default unknown-route handling.
  static Route<dynamic>? generateRoute(RouteSettings settings) {
    // Read lazily, so a route that takes no arguments never casts them.
    dynamic arg(String key) => (settings.arguments as Map?)?[key];

    final Widget Function()? screen = switch (settings.name) {
      Routes.navigationScreen => () => const NavigationScreen(),
      Routes.loginScreen => () => const LoginScreen(),
      Routes.signupScreen => () => const SignupScreen(),
      Routes.signupVerifyOtpRoute =>
        () => SignupVerifyOtpScreen(email: arg('email')),
      Routes.signupUsernameRoute =>
        () => SignupUsernameScreen(suggested: arg('suggested')),
      Routes.socialDetailsRoute =>
        () => SocialDetailsScreen(
          proof: arg('proof'),
          firstName: arg('firstName'),
          lastName: arg('lastName'),
          username: arg('username'),
        ),
      Routes.inboxRoute =>
        () => InboxScreen(
          id: arg('id'),
          roomId: arg('roomId'),
          name: arg('name'),
          image: arg('image'),
          unreadOnOpen: arg('unreadOnOpen') ?? 0,
          openAtMessageId: arg('messageId'),
        ),
      Routes.forgetPassRoute => () => const ForgotPasswordScreen(),
      Routes.groupInboxRoute =>
        () => GroupInboxScreen(
          roomId: arg('roomId'),
          name: arg('name'),
          groupImage: arg('groupImage'),
          unreadOnOpen: arg('unreadOnOpen') ?? 0,
          openAtMessageId: arg('messageId'),
        ),
      Routes.editGroupRoute => () => EditGroupScreen(groupId: arg('groupId')),
      Routes.groupDetailsRoute => () => GroupDetailsScreen(id: arg('id')),
      Routes.addMemberRoute =>
        () => AddMemberScreen(
          groupId: arg('groupId'),
          memberIds: arg('memberIds') ?? const {},
        ),
      Routes.editProfileRoute => () => const EditProfileScreen(),
      Routes.privacyRoute => () => const PrivacyScreen(),
      Routes.analyticsSettingsRoute => () => const AnalyticsSettingsScreen(),
      Routes.readReceiptsRoute => () => const ReadReceiptsSettingsScreen(),
      Routes.notificationSettingsRoute =>
        () => const NotificationSettingsScreen(),
      Routes.appearanceRoute => () => const AppearanceSettingsScreen(),
      Routes.settingsRoute => () => const SettingsScreen(),
      Routes.termsRoute => () => const TermsScreen(),
      Routes.changePasswordRoute => () => const ChangePasswordScreen(),
      Routes.createGroupRoute => () => const CreateGroupScreen(),
      Routes.reportUserRoute =>
        () => ReportScreen(id: arg('id'), name: arg('name')),
      Routes.blockRoute => () => const BlockScreen(),
      Routes.verifyOtpRoute => () => VerifyOtpScreen(email: arg('email')),
      Routes.resetPassScreen =>
        () => ResetPasswordScreen(email: arg('email'), token: arg('token')),
      Routes.searchRoute => () => SearchScreen(),
      Routes.permissionRoute => () => PermissionListScreen(),
      _ => null,
    };
    if (screen == null) return null;

    // Both routes carry `settings` so AnalyticsRouteObserver can read the
    // screen name on iOS too (it logged none there before 2026-10-25).
    return Platform.isAndroid
        ? MaterialPageRoute(builder: (context) => screen(), settings: settings)
        : CupertinoPageRoute(
          builder: (context) => screen(),
          settings: settings,
        );
  }
}

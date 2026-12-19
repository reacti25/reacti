import 'package:reacti_app/features/profile/presentation/last_seen_settings_screen.dart';
import 'package:reacti_app/common_widget/confirm_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import 'package:reacti_app/constants/text_font_style.dart';
import 'package:reacti_app/gen/assets.gen.dart';
import 'package:reacti_app/helpers/all_routes.dart';
import 'package:reacti_app/helpers/loading_helper.dart';
import 'package:reacti_app/helpers/navigation_service.dart';
import 'package:reacti_app/helpers/toast.dart';
import 'package:reacti_app/helpers/ui_helpers.dart';
import 'package:reacti_app/networks/api_access.dart';
import 'package:reacti_app/theme/app_theme.dart';

import 'package:reacti_app/common_widget/settings_group.dart';
import 'package:reacti_app/common_widget/settings_row.dart';
import 'package:provider/provider.dart';
import 'package:reacti_app/analytics/analytics_consent.dart';
import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/helpers/di.dart';
import 'package:reacti_app/theme/theme_controller.dart';

/// The dedicated settings screen reached from the profile tab.
///
/// Groups the app's preferences by intent — Account, Privacy, Appearance,
/// About & Data — with the sign-out and delete-account actions isolated at the
/// bottom. Each row reuses an existing sub-screen; this screen only organises
/// the entry points.
class SettingsScreen extends StatefulWidget {
  /// Creates the settings screen.
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  /// Opens a sub-screen ([open]) and redraws on the way back, so each row's
  /// value shows what was just chosen there.
  Future<void> _visit(Future<dynamic> Function() open) async {
    await open();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = context.watch<ThemeController>().themeMode;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Settings',
          style: TextFontStyle.headline18w400CFFFFFFPoppins.copyWith(
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 24.h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SettingsGroup(
                title: 'ACCOUNT',
                children: [
                  SettingsRow(
                    title: 'Change Password',
                    materialIcon: Icons.key_outlined,
                    onTap:
                        () => NavigationService.navigateTo(
                          Routes.changePasswordRoute,
                        ),
                  ),
                ],
              ),
              SettingsGroup(
                title: 'PRIVACY',
                children: [
                  SettingsRow(
                    title: 'Read Receipts',
                    materialIcon: Icons.done_all_rounded,
                    value: readReceiptsValue(),
                    onTap:
                        () => _visit(
                          () => NavigationService.navigateTo(
                            Routes.readReceiptsRoute,
                          ),
                        ),
                  ),
                  SettingsRow(
                    title: 'Last Seen and Online',
                    materialIcon: Icons.access_time_rounded,
                    value: lastSeenValue(),
                    onTap:
                        () => _visit(
                          () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const LastSeenSettingsScreen(),
                            ),
                          ),
                        ),
                  ),
                  SettingsRow(
                    title: 'Blocked Users',
                    materialIcon: Icons.block_rounded,
                    onTap:
                        () => NavigationService.navigateTo(Routes.blockRoute),
                  ),
                  SettingsRow(
                    title: 'Permissions',
                    materialIcon: Icons.shield_outlined,
                    onTap:
                        () => NavigationService.navigateTo(
                          Routes.permissionRoute,
                        ),
                  ),
                ],
              ),
              SettingsGroup(
                title: 'PREFERENCES',
                children: [
                  SettingsRow(
                    title: 'Appearance',
                    materialIcon: Icons.contrast_rounded,
                    value: appearanceValue(themeMode),
                    onTap:
                        () => NavigationService.navigateTo(
                          Routes.appearanceRoute,
                        ),
                  ),
                  SettingsRow(
                    title: 'Notifications',
                    materialIcon: Icons.notifications_none_rounded,
                    onTap:
                        () => NavigationService.navigateTo(
                          Routes.notificationSettingsRoute,
                        ),
                  ),
                ],
              ),
              SettingsGroup(
                title: 'ABOUT & DATA',
                children: [
                  SettingsRow(
                    title: 'Usage Data',
                    materialIcon: Icons.bar_chart_rounded,
                    value: usageDataValue(),
                    onTap:
                        () => _visit(
                          () => NavigationService.navigateTo(
                            Routes.analyticsSettingsRoute,
                          ),
                        ),
                  ),
                  SettingsRow(
                    title: 'Privacy Policy',
                    materialIcon: Icons.description_outlined,
                    onTap:
                        () => NavigationService.navigateTo(Routes.privacyRoute),
                  ),
                ],
              ),

              UIHelper.verticalSpace(32.h),
              _outlinedAction(
                label: 'Log Out',
                color: context.reacti.textPrimary,
                outline: context.reacti.outline,
                onTap: () => _confirmLogout(context),
              ),
              UIHelper.verticalSpace(16.h),
              _outlinedAction(
                label: 'Delete Account',
                color: context.reacti.error,
                outline: context.reacti.error,
                onTap: () => _confirmDelete(context),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// A full-width outlined action at the foot of the page: [label] in
  /// [color] inside an [outline] border. Quieter than the lime button, which
  /// is kept for things the user is meant to do.
  Widget _outlinedAction({
    required String label,
    required Color color,
    required Color outline,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(12.r),
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 12.h),
        width: double.maxFinite,
        decoration: BoxDecoration(
          border: Border.all(width: 1.w, color: outline),
          borderRadius: BorderRadius.circular(12.r),
        ),
        child: Text(
          label,
          style: TextFontStyle.headline16w500CFFFFFFPoppins.copyWith(
            color: color,
          ),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  /// Asks first, then logs out and returns to the login screen.
  Future<void> _confirmLogout(BuildContext context) async {
    final confirmed = await confirmAction(
      context,
      title: 'Log out of Reacti?',
      confirmLabel: 'Log out',
    );
    if (!confirmed) return;
    final success = await logoutRx.userLogout().waitingForSuccess();
    if (success) {
      NavigationService.navigateToReplacementUntil(Routes.loginScreen);
    }
  }

  /// Asks first, in the error colour, then deletes the account and returns
  /// to the login screen.
  Future<void> _confirmDelete(BuildContext context) async {
    final confirmed = await confirmAction(
      context,
      title: 'Delete your account?',
      message: 'Once you delete your account, there is no going back.',
      confirmLabel: 'Delete account',
      destructive: true,
    );
    if (!confirmed) return;
    final success = await deleteAccountRx.deleteAccount().waitingForSuccess();
    if (success) {
      ToastUtil.showSuccessMessage('Your account was deleted');
      NavigationService.navigateToReplacementUntil(Routes.loginScreen);
    }
  }
}

/// "On" or "Off" for [on].
String _onOff(bool on) => on ? 'On' : 'Off';

/// The Read Receipts row's value, from the choice mirrored on the phone
/// (on unless turned off).
String readReceiptsValue() => _onOff(appData.read(kKeyReadReceipts) != false);

/// The Last Seen row's value: who may see it, as its own screen words it.
String lastSeenValue() =>
    appData.read(kKeyLastSeenPrivacy) == 'nobody' ? 'Nobody' : 'My friends';

/// The Appearance row's value for [mode].
String appearanceValue(ThemeMode mode) => switch (mode) {
  ThemeMode.light => 'Light',
  ThemeMode.dark => 'Dark',
  ThemeMode.system => 'System',
};

/// The Usage Data row's value: off once the user opted out.
String usageDataValue() => _onOff(!locator<AnalyticsConsent>().isOptedOut);

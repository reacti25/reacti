import 'package:reacti_app/features/profile/presentation/camera_explained_screen.dart';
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

/// The dedicated settings screen reached from the profile tab.
///
/// Groups the app's preferences by intent — Account, Privacy, Appearance,
/// About & Data — with the sign-out and delete-account actions isolated at the
/// bottom. Each row reuses an existing sub-screen; this screen only organises
/// the entry points.
class SettingsScreen extends StatelessWidget {
  /// Creates the settings screen.
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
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
                    icon: Assets.icons.passwordIcon,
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
                    icon: Assets.icons.privacyIcon,
                    onTap:
                        () => NavigationService.navigateTo(
                          Routes.readReceiptsRoute,
                        ),
                  ),
                  SettingsRow(
                    title: 'Last Seen and Online',
                    icon: Assets.icons.privacyIcon,
                    onTap:
                        () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const LastSeenSettingsScreen(),
                          ),
                        ),
                  ),
                  SettingsRow(
                    key: const Key('settings-camera-explained'),
                    title: 'How Reacti uses your camera',
                    icon: Assets.icons.privacyIcon,
                    onTap:
                        () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const CameraExplainedScreen(),
                          ),
                        ),
                  ),
                  SettingsRow(
                    title: 'Blocked Users',
                    icon: Assets.icons.blockIcon,
                    onTap:
                        () => NavigationService.navigateTo(Routes.blockRoute),
                  ),
                  SettingsRow(
                    title: 'Permissions',
                    icon: Assets.icons.passwordIcon,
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
                    icon: Assets.icons.privacyIcon,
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
                    icon: Assets.icons.privacyIcon,
                    onTap:
                        () => NavigationService.navigateTo(
                          Routes.analyticsSettingsRoute,
                        ),
                  ),
                  SettingsRow(
                    title: 'Privacy Policy',
                    icon: Assets.icons.privacyIcon,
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

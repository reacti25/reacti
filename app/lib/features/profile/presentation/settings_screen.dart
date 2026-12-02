import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import 'package:reacti_app/common_widget/custom_button.dart';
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
                    title: 'Sound & Vibration',
                    materialIcon: Icons.volume_up_rounded,
                    onTap:
                        () => NavigationService.navigateTo(
                          Routes.soundVibrationRoute,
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
              CustomButton(
                onTap: () => _logout(),
                btnName: 'Log Out',
                borderRadius: 10.r,
              ),
              UIHelper.verticalSpace(16.h),
              _deleteAccountButton(context),
            ],
          ),
        ),
      ),
    );
  }

  void _logout() {
    logoutRx.userLogout().waitingForSuccess().then((success) {
      if (success) {
        ToastUtil.showSuccessMessage('Logout Successful');
        NavigationService.navigateToReplacementUntil(Routes.loginScreen);
      }
    });
  }

  /// The bordered "Delete Account" action that opens a confirm sheet.
  Widget _deleteAccountButton(BuildContext context) {
    return InkWell(
      onTap: () => _confirmDelete(context),
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 12.h),
        width: double.maxFinite,
        decoration: BoxDecoration(
          border: Border.all(width: 1.w, color: context.reacti.brandFill),
          borderRadius: BorderRadius.circular(12.r),
        ),
        child: Text(
          'Delete Account',
          style: TextFontStyle.headline16w500CFFFFFFPoppins.copyWith(
            color: context.reacti.textPrimary,
          ),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  void _confirmDelete(BuildContext context) {
    showModalBottomSheet(
      context: context,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16.r)),
      ),
      builder:
          (sheetContext) => Container(
            padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 24.h),
            decoration: BoxDecoration(
              color: sheetContext.reacti.card,
              borderRadius: BorderRadius.vertical(top: Radius.circular(16.r)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Are you sure you want to delete your account?',
                  style: TextFontStyle.headline18w400CFFFFFFPoppins.copyWith(
                    color: sheetContext.reacti.textPrimary,
                  ),
                  textAlign: TextAlign.center,
                ),
                UIHelper.verticalSpace(12.h),
                Text(
                  'Once you delete your account, there is no going back. '
                  'Please be certain.',
                  style: TextFontStyle.headline14w400C666666Poppins.copyWith(
                    color: sheetContext.reacti.textSecondary,
                  ),
                  textAlign: TextAlign.center,
                ),
                UIHelper.verticalSpace(12.h),
                Row(
                  spacing: 12.w,
                  children: [
                    Expanded(
                      child: CustomButton(
                        onTap: () {
                          NavigationService.goBack;
                          _deleteAccount();
                        },
                        btnName: 'Delete',
                        borderRadius: 10.r,
                      ),
                    ),
                    Expanded(
                      child: InkWell(
                        onTap: () => NavigationService.goBack,
                        child: Container(
                          padding: EdgeInsets.symmetric(vertical: 12.h),
                          width: double.maxFinite,
                          decoration: BoxDecoration(
                            border: Border.all(
                              width: 1.w,
                              color: sheetContext.reacti.brandFill,
                            ),
                            borderRadius: BorderRadius.circular(12.r),
                          ),
                          child: Text(
                            'Cancel',
                            style: TextFontStyle.headline16w500CFFFFFFPoppins
                                .copyWith(
                                  color: sheetContext.reacti.textPrimary,
                                ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
    );
  }

  void _deleteAccount() {
    deleteAccountRx.deleteAccount().waitingForSuccess().then((success) {
      if (success) {
        ToastUtil.showSuccessMessage('Account Deleted Successfully');
        NavigationService.navigateToReplacementUntil(Routes.loginScreen);
      }
    });
  }
}

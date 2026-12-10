import 'package:reacti_app/features/profile/model/profile_response.dart';
import 'package:reacti_app/theme/app_theme.dart';
import 'package:reacti_app/helpers/all_routes.dart';
import 'package:reacti_app/helpers/navigation_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../common_widget/avatar_circle.dart';
import '../../../common_widget/settings_group.dart';
import '../../../common_widget/settings_row.dart';
import '../../chat/presentation/full_screen_image_viewer.dart';
import '../../../analytics/analytics_locator.dart';
import '../../../analytics/events.dart';
import '../../app_lock/app_lock_settings_sheet.dart';
import '../../demo/presentation/demo_reacti_screen.dart';
import '../../invite/data/invite_service.dart';
import '../../invite/presentation/connect_inviter_screen.dart';
import '../../invite/presentation/my_qr_screen.dart';
import '../../../networks/api_access.dart';
import 'package:reacti_app/features/tour/first_run_tour.dart';

/// Screen that renders the signed-in user's own profile.
///
/// A [ProfileHeader] (avatar, name, bio, counts, Edit Profile) over two
/// grouped cards of rows in the iOS Settings style: getting started (demo,
/// walkthrough, inviter) and privacy and app (App Lock, Settings). Log out
/// and account deletion live on the Settings screen.
class ProfileScreen extends StatefulWidget {
  /// Creates the profile screen.
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

/// State for [ProfileScreen]; builds the UI from the profile stream.
class _ProfileScreenState extends State<ProfileScreen> {
  /// Prompts for an invite link/code, then opens the connect screen (Feature 5
  /// manual-entry fallback until a deep-link provider auto-carries the code).
  Future<void> _promptInviteCode(BuildContext context) async {
    final controller = TextEditingController();
    final input = await showDialog<String>(
      context: context,
      builder:
          (ctx) => AlertDialog(
            title: const Text('Have an invite?'),
            content: TextField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'Paste invite link or code',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(controller.text),
                child: const Text('Continue'),
              ),
            ],
          ),
    );

    if (input == null) return;
    final code = InviteService.instance.codeFromInput(input);
    if (!context.mounted) return;

    if (code == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("That doesn't look like a valid invite.")),
      );
      return;
    }

    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => ConnectInviterScreen(code: code)));
  }

  /// Builds the scrollable profile layout on the plain canvas.
  ///
  /// The body subscribes to `getProfileRx.getProfileStream`: it shows a
  /// spinner while loading, the header and the grouped action rows once data
  /// arrives, and an empty box otherwise.
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          // SafeArea already clears the floating tab bar: the navigation
          // scaffold extends its body, which adds the bar to the inset.
          padding: EdgeInsets.fromLTRB(16.w, 16.h, 16.w, 24.h),
          child: StreamBuilder(
            stream: getProfileRx.getProfileStream,
            builder: (context, asyncSnapshot) {
              if (asyncSnapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (!asyncSnapshot.hasData) return const SizedBox.shrink();
              final ProfileResponse response = asyncSnapshot.data;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ProfileHeader(data: response.data),
                  SettingsGroup(
                    title: 'GET STARTED',
                    children: [
                      // Your invite as a QR code, for a friend standing next
                      // to you (plan phase 3, #6).
                      SettingsRow(
                        onTap:
                            () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder:
                                    (_) => MyQrScreen(
                                      name: response.data?.fullName ?? '',
                                      username: response.data?.username,
                                    ),
                              ),
                            ),
                        title: 'My QR code',
                        materialIcon: Icons.qr_code,
                      ),
                      ..._getStartedRows(context),
                    ],
                  ),
                  SettingsGroup(
                    title: 'PRIVACY AND APP',
                    children: [
                      // Face ID / passcode in front of the app. Sits with the
                      // privacy rows rather than the walkthrough ones: it
                      // protects the reactions friends sent, which are the
                      // most private thing Reacti holds.
                      SettingsRow(
                        onTap: () => showAppLockSettings(context),
                        title: 'App Lock',
                        materialIcon: Icons.lock_outline,
                      ),
                      SettingsRow(
                        onTap:
                            () => NavigationService.navigateTo(
                              Routes.settingsRoute,
                            ),
                        title: 'Settings',
                        materialIcon: Icons.settings,
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// The "get started" rows: demo Reacti, walkthrough replay, inviter link.
  List<Widget> _getStartedRows(BuildContext context) => [
    // Re-runs the local practice ("demo") Reacti on demand, the only way back
    // in once it has auto-fired once.
    SettingsRow(
      onTap: () {
        Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const DemoReactiScreen()));
      },
      title: 'Try a demo Reacti',
      materialIcon: Icons.camera_outlined,
    ),
    // Replays the whole walkthrough. Resets every tour flag first, so the
    // contextual marks re-arm and fire again; replaying only the card would
    // show a fraction of it.
    //
    // Which tab to land on is start()'s decision, not this row's: it depends
    // on whether the account has chats. Switching to Chat here first would
    // jump twice for anyone it then sends to Friends.
    SettingsRow(
      onTap: () {
        // Asked for, not shown to a newcomer. Two different behaviours that
        // would otherwise sit in one number.
        analytics.track(Events.walkthroughReplayed);
        FirstRunTour.resetAll();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          FirstRunTour.start(force: true);
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Walkthrough restarted. The Contacts and '
              'chat tips will show again too.',
            ),
          ),
        );
      },
      title: 'Replay walkthrough',
      materialIcon: Icons.map_outlined,
    ),
    // Manual "who invited you?" entry (Feature 5). The v1 fallback until a
    // deferred-deep-link provider auto-carries the code through a fresh
    // install (D4).
    SettingsRow(
      onTap: () => _promptInviteCode(context),
      title: 'Connect with an inviter',
      materialIcon: Icons.link,
    ),
  ];
}

/// The top of the profile: a large avatar, the name, the username, the bio,
/// the friend and group counts, and the Edit Profile button.
///
/// Tapping the avatar enlarges the photo (nothing happens without one).
class ProfileHeader extends StatelessWidget {
  /// Creates the header for the signed-in user's profile [data].
  const ProfileHeader({super.key, required this.data});

  /// The profile payload; null draws an empty header rather than throwing.
  final Data? data;

  /// The one-line stats under the bio, e.g. "48 friends · 3 groups".
  static String statsLine(int friends, int groups) =>
      '$friends friend${friends == 1 ? '' : 's'} · '
      '$groups group${groups == 1 ? '' : 's'}';

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    final data = this.data;
    final avatar = data?.avatar ?? '';
    // The API types bio loosely (it has come back as a non-string).
    final bio = (data?.bio ?? '').toString().trim();
    return Column(
      children: [
        GestureDetector(
          onTap:
              avatar.isEmpty
                  ? null
                  : () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => FullScreenImageViewer(url: avatar),
                    ),
                  ),
          child: AvatarCircle(
            size: 88.r,
            url: avatar,
            firstName: data?.firstName ?? data?.fullName,
            lastName: data?.lastName,
          ),
        ),
        SizedBox(height: 12.h),
        Text(
          data?.fullName ?? '',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 22.sp,
            fontWeight: FontWeight.w700,
            color: reacti.textPrimary,
          ),
        ),
        SizedBox(height: 4.h),
        Text(
          data?.username ?? '',
          style: TextStyle(fontSize: 15.sp, color: reacti.textSecondary),
        ),
        if (bio.isNotEmpty) ...[
          SizedBox(height: 4.h),
          Text(
            bio,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15.sp, color: reacti.textPrimary),
          ),
        ],
        SizedBox(height: 4.h),
        Text(
          statsLine(data?.totalFriends ?? 0, data?.totalGroups ?? 0),
          style: TextStyle(fontSize: 14.sp, color: reacti.textSecondary),
        ),
        SizedBox(height: 12.h),
        Material(
          color: reacti.card,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => NavigationService.navigateTo(Routes.editProfileRoute),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 22.w, vertical: 10.h),
              child: Text(
                'Edit Profile',
                style: TextStyle(
                  fontSize: 15.sp,
                  fontWeight: FontWeight.w600,
                  color: reacti.textPrimary,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

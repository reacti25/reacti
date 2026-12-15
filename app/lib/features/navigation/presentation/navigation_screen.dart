import 'package:reacti_app/features/invite/data/invite_deep_links.dart';
import 'package:reacti_app/features/update_prompt/update_prompt.dart';
import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/features/chat/presentation/chat_screen.dart';
import 'package:reacti_app/common_widget/count_badge.dart';
import 'package:reacti_app/features/demo/presentation/demo_reacti_screen.dart';
import 'package:reacti_app/features/friends/model/get_request_response.dart';
import 'package:reacti_app/features/friends/presentation/friends_tab_screen.dart';
import 'package:reacti_app/features/navigation/presentation/widget/floating_nav_bar.dart';
import 'package:reacti_app/features/profile/presentation/profile_screen.dart';
import 'package:reacti_app/features/tour/first_run_tour.dart';
import 'package:reacti_app/gen/assets.gen.dart';
import 'package:reacti_app/helpers/di.dart';
import 'package:reacti_app/theme/app_theme.dart';
import 'package:reacti_app/theme/appearance_picker_dialog.dart';
import 'package:reacti_app/theme/reacti_scale.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/svg.dart';

import '../../../networks/api_access.dart';
import '../../request/presentation/request_screen.dart';

/// Bottom-navigation shell hosting the app's primary tabs.
///
/// Swaps between the Chat, Friends, Request and Profile screens via a
/// [FloatingNavBar], and bootstraps the user profile, the pending friend
/// requests (for the Requests badge) and the FCM token on first display.
/// Creating a group is reached from the Chats screen header, not the bottom
/// bar.
class NavigationScreen extends StatefulWidget {
  /// Creates the bottom-navigation shell.
  const NavigationScreen({super.key});

  /// Switches the visible tab from outside the shell, or does nothing when no
  /// shell is mounted.
  ///
  /// Exists for one caller: Profile's "How to use Reacti" replay, which has to
  /// get back to the Chat tab before the coach marks can point at anything.
  /// ponytail: a static hook set by the state, not a state-management
  /// dependency for a single cross-tab jump.
  static void Function(int index)? goToTab;

  @override
  State<NavigationScreen> createState() => _NavigationScreenState();
}

/// State for [NavigationScreen]; tracks the active tab and builds the shell.
class _NavigationScreenState extends State<NavigationScreen> {
  /// Index of the currently selected bottom-navigation tab.
  int selectedIndex = 0;

  /// The tab screens, indexed to match the bottom-navigation items.
  final List<Widget> pages = const [
    ChatScreen(),
    FriendsTabScreen(),
    RequestScreen(),
    ProfileScreen(),
  ];

  /// Switches the visible tab to the one at [index].
  void onItemTapped(int index) {
    if (!mounted) return;
    setState(() {
      selectedIndex = index;
    });
  }

  /// Releases the static tab hook if this shell still owns it.
  @override
  void dispose() {
    if (NavigationScreen.goToTab == onItemTapped) {
      NavigationScreen.goToTab = null;
    }
    super.dispose();
  }

  /// Loads the user profile and registers the device's push token on startup.
  ///
  /// The FCM token is only sent when both a stored device id and token are
  /// available; otherwise registration is skipped until they exist.
  @override
  void initState() {
    NavigationScreen.goToTab = onItemTapped;
    getProfileRx.getProfile();
    // An invite opened before signing in (a link, or one copied by the
    // invite page before installing) shows now.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => InviteDeepLinks.resumePending(),
    );
    // Feeds the Requests tab badge from the existing incoming-requests list.
    // One fetch here; the Requests screen and accept/decline refetch it, and
    // every refetch updates the badge through the same stream. Silent: a
    // failed badge fetch only hides the badge, never shows a toast on launch.
    getRequestRx.getRequestSilently();

    final deviceId = appData.read(kKeyDeviceID);
    final token = appData.read(kKeyFCMToken);

    if (deviceId != null && token != null) {
      addTokenRx.addToken(deviceId: deviceId, token: token);
    }

    // First entry after a fresh sign-up (once permissions have been prompted
    // contextually): offer the one-time appearance picker. Returning logins
    // never set the fresh-signup flag, so they don't see it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Only the home screen on top opens first-run screens: one being
      // replaced (or a stray copy under another) would open a second demo.
      if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
      // One-time practice ("demo") Reacti: any first-timer who hasn't completed
      // it sees it once (kKeyDemoSeen is set when they finish). Fully local —
      // never sends. Takes precedence over the appearance picker this frame;
      // the picker (kKeyJustSignedUp) survives to a later entry.
      if (appData.read(kKeyDemoSeen) != true) {
        Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const DemoReactiScreen()))
        // Demo teaches the idea, the tour teaches the mechanics — run them
        // back to back rather than making the user wait a whole launch.
        .then((_) {
          if (mounted) FirstRunTour.start();
        });
        return;
      }
      // Anyone who already finished the demo (before the tour shipped) still
      // gets the tour once.
      if (!FirstRunTour.seen) {
        FirstRunTour.start();
        return;
      }
      if (shouldPromptAppearance(appData)) {
        appData.remove(kKeyJustSignedUp);
        showAppearancePickerDialog(context);
        return;
      }
      // Last, so it never stacks on a first-run screen (a fresh install is
      // the newest version anyway).
      UpdatePrompt.showIfOutdated(context);
    });

    // _requestPermissions();
    super.initState();
  }

  /// Builds the scaffold: the active tab body under the floating nav bar.
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // The bar floats: the body runs underneath it so content shows through
      // the blur. Scaffold then reports the bar's height as bottom padding.
      extendBody: true,
      body: Builder(builder: _buildTabBody),
      bottomNavigationBar: StreamBuilder(
        stream: getRequestRx.getRequestStream,
        builder:
            (context, snapshot) => FloatingNavBar(
              children: [
                _buildNavItem(index: 0, icon: Assets.icons.chat, label: "Chat"),
                _buildNavItem(
                  index: 1,
                  icon: Assets.icons.friends,
                  label: "Friends",
                  markKey: FirstRunTour.friendsTabKey,
                  markTitle: "Start here",
                  markDescription:
                      "Add or invite a friend to send your first Reacti.",
                ),
                _buildNavItem(
                  index: 2,
                  icon: Assets.icons.notification,
                  label: "Requests",
                  badgeCount: pendingRequestCount(snapshot.data),
                ),
                _buildNavItem(
                  index: 3,
                  icon: Assets.icons.profile,
                  label: "Profile",
                ),
              ],
            ),
      ),
    );
  }

  /// The active tab's screen, laid out for the floating bar.
  ///
  /// Chat scrolls under the bar (its list pads itself by the bottom padding
  /// Scaffold reports). The other tabs were built for a solid bar, so they
  /// get that height as real padding and end above the bar exactly as they
  /// did before, with nothing hidden or unreachable behind it.
  Widget _buildTabBody(BuildContext context) {
    final page = pages[selectedIndex];
    if (selectedIndex == 0) return page;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
      child: MediaQuery.removePadding(
        context: context,
        removeBottom: true,
        child: page,
      ),
    );
  }

  /// Builds a single bottom-navigation item, filling its share of the row.
  ///
  /// [badgeCount] shows a lime count on the icon (zero hides it). When
  /// [markKey] is supplied the item is wrapped in a first-run coach mark.
  /// The wrap happens *inside* the [Expanded] on purpose: `Expanded` has to
  /// stay a direct child of the enclosing [Row], so it cannot be the thing
  /// that gets wrapped.
  Widget _buildNavItem({
    required int index,
    required String icon,
    required String label,
    int badgeCount = 0,
    GlobalKey? markKey,
    String? markTitle,
    String? markDescription,
  }) {
    final item = NavBarItem(
      icon: icon,
      label: label,
      selected: selectedIndex == index,
      badgeCount: badgeCount,
      onTap: () => onItemTapped(index),
    );

    return Expanded(
      child:
          markKey == null
              ? item
              : TourMark(
                markKey: markKey,
                title: markTitle ?? '',
                description: markDescription ?? '',
                child: item,
              ),
    );
  }
}

/// The number of incoming friend requests in a [GetRequestResponse], for the
/// Requests tab badge.
///
/// [data] is whatever the requests stream last held; anything that is not a
/// response (nothing loaded yet, or an error) counts as zero, so a failed
/// fetch hides the badge instead of showing a stale or wrong number. The
/// endpoint returns every pending request on one page, so the list length is
/// the full count.
int pendingRequestCount(Object? data) =>
    data is GetRequestResponse ? data.data?.requests?.length ?? 0 : 0;

/// A single bottom-navigation item: an icon above a label that switches the
/// active tab on tap.
///
/// The [selected] item sits on a rounded pill: a faint lime tint behind a lime
/// icon and label in dark, a solid `brandFill` pill with `onBrandFill` content
/// in light (where lime text on white would not be legible). A positive
/// [badgeCount] puts a lime [CountBadge] on the icon's top corner.
class NavBarItem extends StatelessWidget {
  /// Creates a bottom-navigation item.
  const NavBarItem({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badgeCount = 0,
  });

  /// SVG asset path for the item's icon.
  final String icon;

  /// Caption shown beneath the icon.
  final String label;

  /// Whether this item is the currently active tab.
  final bool selected;

  /// Invoked when the item is tapped.
  final VoidCallback onTap;

  /// Count shown in a badge on the icon; zero or less shows none.
  final int badgeCount;

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final Color fg =
        selected
            ? (isDark ? reacti.brandAccent : reacti.onBrandFill)
            : reacti.textSecondary;
    final Color pill =
        selected
            ? (isDark
                ? reacti.brandAccent.withValues(alpha: 0.13)
                : reacti.brandFill)
            : Colors.transparent;
    final shape = BorderRadius.circular(ReactiRadius.pill);

    // The current tab is announced as selected, not only shown by the pill.
    return Semantics(
      button: true,
      selected: selected,
      child: _buildTappable(context, fg, pill, shape),
    );
  }

  /// The tappable pill: the icon (with its badge) above the label, tinted
  /// [fg] on a [pill] fill with corners [shape].
  Widget _buildTappable(
    BuildContext context,
    Color fg,
    Color pill,
    BorderRadius shape,
  ) {
    return InkWell(
      focusColor: Colors.transparent,
      hoverColor: Colors.transparent,
      highlightColor: Colors.transparent,
      splashColor: Colors.transparent,
      borderRadius: shape,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: EdgeInsets.symmetric(vertical: 6.h),
        decoration: BoxDecoration(color: pill, borderRadius: shape),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 3.h,
          children: [
            _iconWithBadge(context, fg),
            // Bolder when selected: lime on a white bar is too faint to
            // mark the state by colour alone.
            Text(
              label,
              style: ReactiType.tabLabel.copyWith(
                color: fg,
                fontWeight: selected ? FontWeight.w700 : null,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The tab icon tinted [fg], with the count badge pinned to its top end
  /// corner when [badgeCount] is positive.
  Widget _iconWithBadge(BuildContext context, Color fg) {
    final svg = SvgPicture.asset(
      icon,
      key: ValueKey(icon + selected.toString()),
      semanticsLabel: label,
      colorFilter: ColorFilter.mode(fg, BlendMode.srcIn),
    );
    if (badgeCount <= 0) return svg;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        svg,
        PositionedDirectional(
          top: -7.h,
          start: 12.w,
          child: CountBadge(
            key: const ValueKey('nav-item-badge'),
            count: badgeCount,
            // Ringed in the bar colour so it reads as cut out of the bar.
            borderColor: context.reacti.card,
          ),
        ),
      ],
    );
  }
}

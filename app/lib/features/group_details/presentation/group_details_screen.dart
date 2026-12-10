import 'dart:developer';

import 'package:reacti_app/common_widget/avatar_circle.dart';
import 'package:reacti_app/common_widget/confirm_dialog.dart';
import 'package:reacti_app/common_widget/custom_network_image.dart';
import 'package:reacti_app/common_widget/group_avatar.dart';
import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/features/group_details/model/group_details_response.dart';
import 'package:reacti_app/features/group_details/model/group_media_response.dart';
import 'package:reacti_app/gen/assets.gen.dart';
import 'package:reacti_app/gen/colors.gen.dart';
import 'package:reacti_app/theme/app_theme.dart';
import 'package:reacti_app/helpers/all_routes.dart';
import 'package:reacti_app/helpers/di.dart';
import 'package:reacti_app/helpers/navigation_service.dart';
import 'package:reacti_app/helpers/ui_helpers.dart';
import 'package:reacti_app/helpers/video_controller_cache.dart';
import 'package:reacti_app/networks/api_access.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/svg.dart';

import '../../../constants/text_font_style.dart';
import '../../../helpers/loading_helper.dart';
import '../../chat/presentation/full_screen_image_viewer.dart';
import '../../chat/presentation/full_screen_video_viewer.dart';
import '../../profile/presentation/friend_profile_screen.dart';

/// Screen showing a group's profile with two tabs: members and shared media.
///
/// Renders the group avatar, name and member count in the app bar, an
/// overflow menu whose entries depend on the viewer's role, a scrollable
/// member list, and a grid of shared media.
class GroupDetailsScreen extends StatefulWidget {
  /// Identifier of the group whose details are displayed.
  final int id;

  /// Creates a [GroupDetailsScreen] for the group [id].
  const GroupDetailsScreen({super.key, required this.id});

  @override
  State<GroupDetailsScreen> createState() => _GroupDetailsScreenState();
}

/// State for [GroupDetailsScreen]; triggers the media fetch on first build.
class _GroupDetailsScreenState extends State<GroupDetailsScreen> {
  @override
  void initState() {
    apiCall();
    super.initState();
  }

  /// Fetches the group's media list so the media tab has data to show.
  Future<void> apiCall() async {
    await getGroupMediaRx.groupMediaList(id: widget.id);
  }

  /// Confirms, then leaves the group and returns to the chat list.
  ///
  /// Leaving is not undoable without another member adding you back, so it
  /// asks first — and it asks before the request, not after, because there is
  /// nothing to undo once the membership row is gone.
  Future<void> _confirmAndLeave() async {
    final confirmed = await confirmAction(
      context,
      title: 'Leave group?',
      message:
          "You'll stop receiving messages from this group. Someone in it "
          'would have to add you back.',
      confirmLabel: 'Leave',
      destructive: true,
    );
    if (!confirmed || !mounted) return;

    final ok = await leaveGroupRx.leaveGroup(groupId: widget.id);
    if (!mounted) return;

    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't leave the group. Try again.")),
      );
      return;
    }

    // Refresh the chat list so the group disappears, then leave the screen —
    // staying on the details of a group you are no longer in shows stale
    // members and a composer that would 403.
    getAllChatRx.getAllChat();
    NavigationService.navigateToReplacementUntil(Routes.navigationScreen);
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: StreamBuilder(
        stream: groupDetailsRx.getGroupDetailsStream,
        builder: (context, asyncSnapshot) {
          if (asyncSnapshot.connectionState == ConnectionState.waiting) {
            return Scaffold(
              appBar: AppBar(),
              body: const Center(child: CircularProgressIndicator()),
            );
          } else if (asyncSnapshot.hasData) {
            GroupDetailsResponse response = asyncSnapshot.data;
            final group = response.data?.group;
            final myRole = groupRoleOf(
              appData.read(kKeyUserId),
              group?.members,
            );
            final canEdit = myRole == 'owner' || myRole == 'admin';
            return Scaffold(
              appBar: AppBar(
                centerTitle: false,
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 3.h,
                  children: [
                    Text(
                      group?.name ?? "",
                      style: TextFontStyle.headline16w500CFFFFFFPoppins
                          .copyWith(color: context.reacti.textPrimary),
                    ),
                    Text(
                      '${group?.memberCount ?? 0} Members',
                      style: TextFontStyle.headline12w400CFFFFFFPoppins
                          .copyWith(color: context.reacti.textSecondary),
                    ),
                  ],
                ),
                actions: [
                  Builder(
                    builder: (context) {
                      return PopupMenuButton<String>(
                        onSelected: (String value) {
                          switch (value) {
                            case 'edit':
                              log('Edit group');
                              NavigationService.navigateToWithArgs(
                                Routes.editGroupRoute,
                                {'groupId': widget.id},
                              );
                              break;
                            case 'add_member':
                              // The picker closes with `true` once people
                              // were added: show them in the list.
                              NavigationService.navigateToWithArgs(
                                Routes.addMemberRoute,
                                {
                                  'groupId': widget.id,
                                  'memberIds': {
                                    for (final m
                                        in group?.members ?? <Member>[])
                                      if (m.user?.id != null) m.user!.id!,
                                  },
                                },
                              ).then((added) {
                                if (added == true) {
                                  groupDetailsRx.getGroupDetails(id: widget.id);
                                }
                              });
                              break;
                            case 'leave':
                              _confirmAndLeave();
                              break;
                          }
                        },
                        itemBuilder: (BuildContext context) {
                          final List<PopupMenuEntry<String>> menuItems = [];

                          // Owner/Admin: Edit & Add Member
                          if (canEdit) {
                            menuItems.addAll([
                              const PopupMenuItem<String>(
                                value: 'edit',
                                child: Text('Edit Group'),
                              ),
                              const PopupMenuDivider(),
                              const PopupMenuItem<String>(
                                value: 'add_member',
                                child: Text('Add Member'),
                              ),
                            ]);
                          }

                          // 🚫 Owner should NOT see Leave Group
                          if (myRole != 'owner') {
                            menuItems.addAll([
                              const PopupMenuDivider(),
                              const PopupMenuItem<String>(
                                value: 'leave',
                                child: Text(
                                  'Leave Group',
                                  style: TextStyle(color: Colors.red),
                                ),
                              ),
                            ]);
                          }

                          return menuItems;
                        },

                        icon: Icon(
                          Icons.more_vert,
                          color: context.reacti.iconPrimary,
                        ),
                      );
                    },
                  ),
                ],
              ),
              body: Padding(
                padding: EdgeInsets.symmetric(horizontal: 16.w),
                child: Column(
                  children: [
                    UIHelper.verticalSpace(14.h),
                    Center(
                      child: Stack(
                        children: [
                          Container(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: context.reacti.brandAccent,
                                width: 2.sp,
                              ),
                            ),
                            child: GroupAvatar(url: group?.avatar, size: 90.w),
                          ),

                          // The camera badge opens Edit group, where the
                          // photo is changed. It looked tappable and did
                          // nothing; members, who cannot edit, do not see it.
                          if (canEdit)
                            Positioned(
                              bottom: 0,
                              right: 0,
                              child: InkWell(
                                key: const Key('group-photo-edit'),
                                customBorder: const CircleBorder(),
                                onTap:
                                    () => NavigationService.navigateToWithArgs(
                                      Routes.editGroupRoute,
                                      {'groupId': widget.id},
                                    ),
                                child: Container(
                                  padding: EdgeInsets.all(6.sp),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: AppColors.allPrimaryColor,
                                  ),
                                  child: SvgPicture.asset(
                                    Assets.icons.cameraIcon,
                                    height: 16.h,
                                    width: 16.w,
                                    semanticsLabel: 'Change group photo',
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),

                    UIHelper.verticalSpace(20.h),

                    TabBar(
                      indicator: UnderlineTabIndicator(
                        borderSide: BorderSide(
                          width: 2.4.w,
                          color: context.reacti.brandAccent,
                        ),
                        borderRadius: BorderRadius.vertical(
                          top: Radius.circular(5.r),
                        ),
                      ),
                      labelStyle: TextFontStyle.headline16w500CFFFFFFPoppins,
                      labelColor: context.reacti.textPrimary,
                      unselectedLabelColor: context.reacti.textSecondary,
                      tabs: [
                        Tab(text: "Members (${group?.memberCount ?? 0})"),
                        Tab(text: "Media"),
                      ],
                    ),

                    Container(
                      color: context.reacti.hairline,
                      height: 1.h,
                      width: double.infinity,
                    ),

                    Expanded(
                      child: TabBarView(
                        children: [
                          ListView.builder(
                            itemCount: group?.members?.length ?? 0,
                            padding: EdgeInsets.only(top: 16.h),
                            physics: BouncingScrollPhysics(),
                            shrinkWrap: true,
                            itemBuilder: (context, index) {
                              final data = group?.members?[index];
                              return GroupMemberListTile(
                                id: widget.id,
                                data: data,
                                members: group?.members,
                              );
                            },
                          ),
                          StreamBuilder(
                            stream: getGroupMediaRx.getGroupMediaStream,
                            builder: (context, asyncSnapshot2) {
                              if (asyncSnapshot2.connectionState ==
                                  ConnectionState.waiting) {
                                return Center(
                                  child: CircularProgressIndicator(),
                                );
                              } else if (asyncSnapshot2.hasData) {
                                GroupMediaResponse response =
                                    asyncSnapshot2.data;
                                return GroupImageGrid(response: response);
                              } else {
                                return SizedBox.shrink();
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          } else {
            // The group could not be loaded: it was a blank screen with no
            // way back.
            return Scaffold(
              appBar: AppBar(),
              body: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      "Couldn't open this group.",
                      style: TextStyle(
                        fontSize: 15.sp,
                        color: context.reacti.textSecondary,
                      ),
                    ),
                    TextButton(
                      onPressed:
                          () => groupDetailsRx.getGroupDetails(id: widget.id),
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              ),
            );
          }
        },
      ),
    );
  }
}

/// Three-column grid of the group's media that this member may see.
///
/// Used as the content of the group-details "Media" tab. The server already
/// leaves out anything still sealed for this member (photos they have not
/// opened, reactions they have not unlocked), so every tile can open: a photo
/// full screen, a video in the player. Videos show a play mark instead of a
/// picture, since there is no still frame to draw.
class GroupImageGrid extends StatelessWidget {
  /// Creates a [GroupImageGrid] from a resolved [response].
  const GroupImageGrid({super.key, required this.response});

  /// The media response whose items are laid out in the grid.
  final GroupMediaResponse response;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      padding: EdgeInsets.symmetric(vertical: 16.h),
      physics: BouncingScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 4.h,
        crossAxisSpacing: 4.w,
      ),
      itemCount: response.data?.media?.length,
      itemBuilder: (context, index) {
        final media = response.data?.media?[index];
        final url = media?.fileUrl ?? "";
        final isVideo = media?.fileType == 'video';
        final opens = url.isNotEmpty && (isVideo || media?.fileType == 'image');
        return GestureDetector(
          key: Key('group-media-$index'),
          onTap: opens ? () => _open(context, url, isVideo) : null,
          child: Container(
            decoration: BoxDecoration(color: context.reacti.card),
            child:
                isVideo
                    ? Center(
                      child: Icon(
                        Icons.play_circle_fill,
                        size: 34.sp,
                        color: context.reacti.textSecondary,
                      ),
                    )
                    : CustomNetworkImage(borderRadius: 4.r, urls: url),
          ),
        );
      },
    );
  }
}

/// Opens one Media tab item full screen: a video in the shared player (owned
/// by [VideoControllerCache], as in the chat), a photo in the image viewer.
void _open(BuildContext context, String url, bool isVideo) {
  if (!isVideo) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => FullScreenImageViewer(url: url)),
    );
    return;
  }
  final manager = VideoControllerCache.getFlickManager(url);
  manager.flickControlManager?.play();
  Navigator.of(context)
      .push(
        MaterialPageRoute<void>(
          builder: (_) => FullScreenVideoViewer(flickManager: manager),
        ),
      )
      // No bubble shows this player here, so closing must stop it, or its
      // sound would carry on behind the group screen.
      .then((_) => manager.flickControlManager?.pause());
}

/// List tile for one group member, with a role badge and a moderation menu.
///
/// The overflow menu (make admin, remove admin, remove from group) is only
/// shown when the viewer's role grants permission over the target member.
class GroupMemberListTile extends StatelessWidget {
  /// Creates a [GroupMemberListTile] for member [data] within group [id].
  const GroupMemberListTile({
    super.key,
    required this.data,
    required this.members,
    required this.id,
  });

  /// Identifier of the group this member belongs to.
  final int id;

  /// The member rendered by this tile.
  final Member? data;

  /// The full member list, used to resolve the viewer's own role.
  final List<Member>? members;

  @override
  Widget build(BuildContext context) {
    final myUserId = appData.read(kKeyUserId);

    // Resolve the viewer's role from the member list to decide which
    // moderation actions are permitted; default to 'member' if absent.
    final myRole = groupRoleOf(myUserId, members);

    final memberRole = data?.role ?? 'member';
    final isMyself = myUserId == data?.user?.id;

    final tile = Container(
      margin: EdgeInsets.only(bottom: 16.h),
      padding: EdgeInsets.all(10.sp),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12.r),
        color: context.reacti.card,
      ),
      child: Row(
        spacing: 12.w,
        children: [
          AvatarCircle(
            url: data?.user?.avatar,
            firstName: data?.user?.firstName,
            lastName: data?.user?.lastName,
            size: 40.w,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4.h,
              children: [
                Row(
                  spacing: 12.w,
                  children: [
                    Flexible(
                      child: Text(
                        memberDisplayName(
                          data?.user?.firstName,
                          data?.user?.lastName,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextFontStyle.headline16w500CFFFFFFPoppins
                            .copyWith(color: context.reacti.textPrimary),
                      ),
                    ),
                    memberRole == 'member'
                        ? SizedBox.shrink()
                        : Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 6.w,
                            vertical: 1.h,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.allPrimaryColor,
                            borderRadius: BorderRadius.circular(20.r),
                          ),
                          child: Text(
                            memberRoleLabel(memberRole),
                            style: TextFontStyle.headline12w400CFFFFFFPoppins
                                .copyWith(color: AppColors.c000000),
                          ),
                        ),
                  ],
                ),
              ],
            ),
          ),

          // 🚫 Hide menu if:
          // 1️⃣ It's me (isMyself)
          // 2️⃣ OR myRole == 'member' (no permission)
          if (!isMyself &&
              myRole != 'member' &&
              !(myRole == 'admin' && memberRole == 'owner'))
            SizedBox(
              height: 25.h,
              width: 25.w,
              child: PopupMenuButton<String>(
                icon: Icon(Icons.more_vert, color: context.reacti.iconPrimary),
                padding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16.r),
                ),
                onSelected: (value) => _onMemberAction(context, value),
                itemBuilder: (context) {
                  final List<PopupMenuEntry<String>> menuItems = [];

                  // 👑 Owner permissions
                  if (myRole == 'owner') {
                    if (memberRole == 'admin') {
                      menuItems.addAll([
                        PopupMenuItem(
                          value: 'remove_admin',
                          child: Text(
                            "Remove Admin",
                            style: _menuStyle(context),
                          ),
                        ),
                        PopupMenuItem(
                          value: 'remove',
                          child: Text(
                            "Remove from Group",
                            style: _menuStyle(context),
                          ),
                        ),
                      ]);
                    } else if (memberRole == 'member') {
                      menuItems.addAll([
                        PopupMenuItem(
                          value: 'make_admin',
                          child: Text("Make Admin", style: _menuStyle(context)),
                        ),
                        PopupMenuItem(
                          value: 'remove',
                          child: Text(
                            "Remove from Group",
                            style: _menuStyle(context),
                          ),
                        ),
                      ]);
                    }
                  }
                  // 🧩 Admin permissions
                  else if (myRole == 'admin') {
                    if (memberRole == 'member') {
                      menuItems.add(
                        PopupMenuItem(
                          value: 'remove',
                          child: Text(
                            "Remove from Group",
                            style: _menuStyle(context),
                          ),
                        ),
                      );
                    }
                  }

                  return menuItems;
                },
              ),
            ),
        ],
      ),
    );

    // Tap someone to see their profile, as in a WhatsApp group's member
    // list. Not yourself: your own profile is the Profile tab.
    final user = data?.user;
    final userId = user?.id;
    if (isMyself || user == null || userId == null) return tile;
    return GestureDetector(
      key: Key('group-member-$userId'),
      behavior: HitTestBehavior.opaque,
      onTap:
          () => FriendProfileScreen.open(
            context,
            userId: userId,
            name: memberDisplayName(user.firstName, user.lastName),
            avatar: user.avatar,
          ),
      child: tile,
    );
  }

  /// Runs the member-menu [action] ('make_admin', 'remove_admin' or
  /// 'remove') after the user confirms it, then reloads the group so the
  /// list shows the new role or the member gone.
  ///
  /// Each of these changes what another person can do in the group, and all
  /// three used to run on the first tap of a small menu.
  Future<void> _onMemberAction(BuildContext context, String action) async {
    final userId = data?.user?.id;
    if (userId == null) return;
    final name = data?.user?.firstName?.trim();
    final who = (name == null || name.isEmpty) ? 'this member' : name;

    final confirmed = await switch (action) {
      'make_admin' => confirmAction(
        context,
        title: 'Make $who an admin?',
        message: 'Admins can add and remove members.',
        confirmLabel: 'Make admin',
      ),
      'remove_admin' => confirmAction(
        context,
        title: 'Remove $who as admin?',
        message: 'They stay in the group as a member.',
        confirmLabel: 'Remove admin',
        destructive: true,
      ),
      _ => confirmAction(
        context,
        title: 'Remove $who from the group?',
        message: "They won't get this group's messages any more.",
        confirmLabel: 'Remove',
        destructive: true,
      ),
    };
    if (!confirmed) return;

    final request = switch (action) {
      'make_admin' => makeGroupAdminRx.makeGroupAdmin(
        groupId: id,
        userId: userId,
      ),
      'remove_admin' => makeGroupAdminRx.removeGroupAdmin(
        groupId: id,
        userId: userId,
      ),
      _ => removeMemberRx.removeMember(groupId: id, userId: userId),
    };
    if (await request.waitingForSuccess()) {
      groupDetailsRx.getGroupDetails(id: id);
    }
  }

  /// Text style for the member menu entries, in the theme's text colour (it
  /// was black, unreadable on the dark menu).
  TextStyle _menuStyle(BuildContext context) => TextFontStyle
      .headline12w400CFFFFFFPoppins
      .copyWith(color: context.reacti.textPrimary);
}

/// A member's name as shown in the list: the parts that exist, joined by a
/// space. A missing part used to print as the word "null".
String memberDisplayName(String? firstName, String? lastName) => [
  firstName?.trim(),
  lastName?.trim(),
].where((part) => part != null && part.isNotEmpty).join(' ');

/// The badge text for a server [role] ("owner", "admin"): first letter in
/// upper case, the way a person would write it.
String memberRoleLabel(String role) =>
    role.isEmpty ? role : role[0].toUpperCase() + role.substring(1);

/// The role ("owner", "admin" or "member") of user [userId] in [members];
/// "member" when they are not in the list.
String groupRoleOf(Object? userId, List<Member>? members) {
  for (final m in members ?? const <Member>[]) {
    if (m.user?.id == userId) return m.role ?? 'member';
  }
  return 'member';
}

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../common_widget/avatar_circle.dart';
import '../../../helpers/text_direction.dart';
import '../../../theme/app_theme.dart';
import '../../chat/presentation/full_screen_image_viewer.dart';
import '../data/public_profile_service.dart';
import '../model/public_profile.dart';
import 'widget/between_you.dart';

/// Another user's profile, the way WhatsApp shows a contact's info: a large
/// photo (tap to enlarge), the name, the @username and what they wrote
/// about themselves under "About".
///
/// Opened from the 1:1 chat header, the friends list and a group's member
/// list. The caller passes the [name] and [avatar] it already shows, so the
/// screen draws at once; the username and bio fill in when the server
/// answers. If it never does (offline, or a block between the two), the
/// name and photo stay and nothing else appears.
class FriendProfileScreen extends StatefulWidget {
  /// Creates the profile screen for user [userId].
  const FriendProfileScreen({
    super.key,
    required this.userId,
    required this.name,
    this.avatar,
    this.fromChat = false,
  });

  /// The user whose profile is shown.
  final int userId;

  /// The name the caller already shows, drawn until the server answers.
  final String name;

  /// The photo URL the caller already has, if any.
  final String? avatar;

  /// Opened from your chat with them: Message goes back to it.
  final bool fromChat;

  /// Pushes the profile of [userId] over the current screen.
  static Future<void> open(
    BuildContext context, {
    required int userId,
    required String name,
    String? avatar,
    bool fromChat = false,
  }) => Navigator.of(context).push(
    MaterialPageRoute(
      builder:
          (_) => FriendProfileScreen(
            userId: userId,
            name: name,
            avatar: avatar,
            fromChat: fromChat,
          ),
    ),
  );

  @override
  State<FriendProfileScreen> createState() => _FriendProfileScreenState();
}

/// Holds the one profile request so a rebuild does not repeat it.
class _FriendProfileScreenState extends State<FriendProfileScreen> {
  /// The profile request, started once when the screen opens.
  late final Future<PublicProfile?> _profile = PublicProfileService.instance
      .fetch(widget.userId);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: FutureBuilder<PublicProfile?>(
        future: _profile,
        builder: (context, snapshot) {
          final profile = snapshot.data;
          final name = profile?.displayName ?? '';
          return ListView(
            padding: EdgeInsets.symmetric(horizontal: 24.w, vertical: 16.h),
            children: [
              _ProfilePhoto(
                url: profile?.avatar ?? widget.avatar,
                name: name.isEmpty ? widget.name : name,
              ),
              SizedBox(height: 16.h),
              _NameBlock(
                name: name.isEmpty ? widget.name : name,
                username: profile?.username,
              ),
              if (snapshot.connectionState == ConnectionState.waiting)
                Padding(
                  padding: EdgeInsets.only(top: 24.h),
                  child: const Center(
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              if (profile != null) ...[
                if (profile.friendsSince case final since?) ...[
                  SizedBox(height: 8.h),
                  Text(
                    friendsSinceLabel(since),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 14.sp,
                      color: context.reacti.textSecondary,
                    ),
                  ),
                ],
                SizedBox(height: 24.h),
                MessageAndMute(profile: profile, fromChat: widget.fromChat),
              ],
              if (profile != null && profile.bio.isNotEmpty) ...[
                SizedBox(height: 24.h),
                _AboutCard(bio: profile.bio),
              ],
              if (profile != null && profile.commonGroups.isNotEmpty) ...[
                SizedBox(height: 16.h),
                CommonGroups(groups: profile.commonGroups),
              ],
              if (profile != null) ...[
                SizedBox(height: 24.h),
                TextButton.icon(
                  key: const Key('friend-profile-block-report'),
                  style: TextButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                  ),
                  onPressed: () async {
                    final choice = await showBlockOrReport(context, name);
                    if (choice != null) await runTrustChoice(choice, profile);
                  },
                  icon: const Icon(Icons.block),
                  label: const Text('Block or report'),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// The large round photo; tapping a real photo opens it full screen.
class _ProfilePhoto extends StatelessWidget {
  /// Creates the photo for [url], with [name]'s initials when there is none.
  const _ProfilePhoto({required this.url, required this.name});

  /// Photo URL; null, empty or the server's default image shows initials.
  final String? url;

  /// The person's name, for the initials fallback.
  final String name;

  @override
  Widget build(BuildContext context) {
    final url = this.url;
    final words = name.trim().split(RegExp(r'\s+'));
    final circle = AvatarCircle(
      size: 132.r,
      url: url,
      firstName: words.first,
      lastName: words.length > 1 ? words.last : null,
    );
    return Center(
      child:
          AvatarCircle.isRealPhotoUrl(url)
              ? GestureDetector(
                key: const Key('friend-profile-photo'),
                onTap:
                    () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => FullScreenImageViewer(url: url!),
                      ),
                    ),
                child: circle,
              )
              : circle,
    );
  }
}

/// The name, large and centred, with the @username under it.
class _NameBlock extends StatelessWidget {
  /// Creates the block for [name] and an optional [username].
  const _NameBlock({required this.name, this.username});

  /// The display name.
  final String name;

  /// The @username; nothing is drawn when null or empty.
  final String? username;

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    final username = this.username;
    return Column(
      children: [
        Text(
          name,
          textAlign: TextAlign.center,
          textDirection: directionOfText(name),
          style: TextStyle(
            fontSize: 24.sp,
            fontWeight: FontWeight.w700,
            color: reacti.textPrimary,
          ),
        ),
        if (username != null && username.isNotEmpty) ...[
          SizedBox(height: 4.h),
          Text(
            username,
            style: TextStyle(fontSize: 15.sp, color: reacti.textSecondary),
          ),
        ],
      ],
    );
  }
}

/// The "About" card holding what the person wrote about themselves.
class _AboutCard extends StatelessWidget {
  /// Creates the card for [bio].
  const _AboutCard({required this.bio});

  /// The text they wrote; Hebrew reads right to left.
  final String bio;

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    return Container(
      padding: EdgeInsets.all(16.r),
      decoration: BoxDecoration(
        color: reacti.card,
        borderRadius: BorderRadius.circular(14.r),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'About',
            style: TextStyle(
              fontSize: 13.sp,
              fontWeight: FontWeight.w600,
              color: reacti.textSecondary,
            ),
          ),
          SizedBox(height: 6.h),
          Text(
            bio,
            textDirection: directionOfText(bio),
            style: TextStyle(fontSize: 16.sp, color: reacti.textPrimary),
          ),
        ],
      ),
    );
  }
}

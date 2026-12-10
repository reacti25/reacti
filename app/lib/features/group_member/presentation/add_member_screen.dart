import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../common_widget/avatar_circle.dart';
import '../../../common_widget/custom_button.dart';
import '../../../constants/text_font_style.dart';
import '../../../theme/app_theme.dart';
import '../../friends/model/friend_list_response.dart';
import '../data/add_group_members_api.dart';

/// Lets a group's owner or admin pick friends and add them to the group.
///
/// Lists the friends who are not in the group yet, each with a tick box, and
/// an "Add" button that is off until someone is picked. It closes with `true`
/// once the server added them, so the group screen can reload its members.
class AddMemberScreen extends StatefulWidget {
  /// The group the picked friends join.
  final int groupId;

  /// User ids already in the group; these friends are left out of the list.
  final Set<int> memberIds;

  /// Where the friends come from and the add request goes; tests pass a fake.
  final AddGroupMembersApi api;

  /// Creates the screen for group [groupId].
  const AddMemberScreen({
    super.key,
    required this.groupId,
    this.memberIds = const {},
    this.api = const AddGroupMembersApi(),
  });

  @override
  State<AddMemberScreen> createState() => _AddMemberScreenState();
}

/// State for [AddMemberScreen]: the loaded friends, the picked ids and the
/// progress of the add request.
class _AddMemberScreenState extends State<AddMemberScreen> {
  /// The friends that can still be added; completes with an error when the
  /// friend list cannot be loaded.
  late Future<List<Datum>> _friends;

  /// User ids ticked so far.
  final Set<int> _picked = {};

  /// Whether the add request is on its way.
  bool _adding = false;

  /// Whether the last add request failed.
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Loads the friends and leaves out the ones already in the group.
  void _load() {
    _friends = widget.api.friends().then(
      (all) => [
        for (final friend in all)
          if (friend.id != null && !widget.memberIds.contains(friend.id))
            friend,
      ],
    );
  }

  /// Adds the picked friends and closes the screen when the server took them.
  Future<void> _add() async {
    setState(() {
      _adding = true;
      _failed = false;
    });
    final added = await widget.api.add(
      groupId: widget.groupId,
      memberIds: _picked.toList(),
    );
    if (!mounted) return;
    if (added) return Navigator.of(context).pop(true);
    setState(() {
      _adding = false;
      _failed = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Add members',
          style: TextFontStyle.headline16w500CF7F7F7Poppins.copyWith(
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
      ),
      body: FutureBuilder<List<Datum>>(
        future: _friends,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return _message(
              "Couldn't load your friends.",
              action: TextButton(
                onPressed: () => setState(_load),
                child: const Text('Try again'),
              ),
            );
          }
          final friends = snapshot.data!;
          if (friends.isEmpty) {
            return _message('All your friends are already in this group.');
          }
          return _buildPicker(friends);
        },
      ),
    );
  }

  /// One centred line of [text], with an optional [action] under it.
  Widget _message(String text, {Widget? action}) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(24.w),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15.sp,
                color: context.reacti.textSecondary,
              ),
            ),
            if (action != null) action,
          ],
        ),
      ),
    );
  }

  /// The tick list of [friends] above the "Add" button.
  Widget _buildPicker(List<Datum> friends) {
    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            itemCount: friends.length,
            itemBuilder: (context, index) => _buildRow(friends[index]),
          ),
        ),
        if (_failed)
          Padding(
            padding: EdgeInsets.only(bottom: 8.h),
            child: Text(
              "Couldn't add them. Try again.",
              key: const Key('add-members-error'),
              style: TextStyle(fontSize: 14.sp, color: context.reacti.error),
            ),
          ),
        SafeArea(
          minimum: EdgeInsets.fromLTRB(20.w, 0, 20.w, 16.h),
          child: CustomButton(
            onTap: _picked.isEmpty || _adding ? null : _add,
            btnName: _picked.isEmpty ? 'Add' : 'Add ${_picked.length}',
          ),
        ),
      ],
    );
  }

  /// One friend with a tick box; tapping anywhere on the row toggles it.
  Widget _buildRow(Datum friend) {
    final id = friend.id!;
    return CheckboxListTile(
      value: _picked.contains(id),
      onChanged:
          (ticked) => setState(
            () => ticked == true ? _picked.add(id) : _picked.remove(id),
          ),
      secondary: AvatarCircle(
        url: friend.avatar,
        firstName: friend.name,
        size: 40.w,
      ),
      title: Text(friend.name ?? ''),
      subtitle:
          (friend.username ?? '').isEmpty ? null : Text('@${friend.username}'),
    );
  }
}

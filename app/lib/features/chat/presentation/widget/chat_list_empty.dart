import 'package:flutter/material.dart';

import '../../../../common_widget/empty_state.dart';
import '../../../navigation/presentation/navigation_screen.dart';
import '../../../tour/first_run_tour.dart';

/// What the Chats list shows when it has no rows.
///
/// With no chats at all ([noChatsAtAll]) it is a new person's first look at
/// the app, so it says what Reacti is for and takes them to Friends, where
/// the first Reacti starts. When a search or a filter hides every chat it
/// says only that.
class ChatListEmpty extends StatelessWidget {
  /// Creates the empty list; [noChatsAtAll] picks the first-run version.
  const ChatListEmpty({super.key, required this.noChatsAtAll});

  /// True when the account has no chats, not just none that match.
  final bool noChatsAtAll;

  @override
  Widget build(BuildContext context) {
    if (!noChatsAtAll) {
      return const EmptyState(
        icon: Icons.search_off_rounded,
        title: 'No chats match',
        message: 'Try another name, or show all chats.',
      );
    }
    return EmptyState(
      icon: Icons.chat_bubble_outline_rounded,
      title: 'No chats yet',
      message:
          'Send a friend a sealed photo. When they open it, you see their '
          'face.',
      actions: [
        EmptyState.mainAction(
          context,
          key: const Key('chats-empty-action'),
          label: 'Send your first Reacti',
          onPressed:
              () =>
                  NavigationScreen.goToTab?.call(FirstRunTour.friendsTabIndex),
        ),
      ],
    );
  }
}

import 'package:flutter/material.dart';

import '../../model/chat_list_response.dart';

/// What a long press on a chat row can do, as in WhatsApp.
enum ChatRowAction {
  mute8h,
  mute1w,
  muteAlways,
  unmute,
  markUnread,
  markRead,
  delete,
}

/// The mute value the server takes for [action], or null if not a mute.
String? muteValueOf(ChatRowAction action) => switch (action) {
  ChatRowAction.mute8h => '8h',
  ChatRowAction.mute1w => '1w',
  ChatRowAction.muteAlways => 'always',
  ChatRowAction.unmute => 'off',
  _ => null,
};

/// Shows the long-press sheet for [chat] and returns the picked action.
/// Delete is offered for 1:1 chats only: you leave a group from its own
/// screen.
Future<ChatRowAction?> showChatRowActions(BuildContext context, Chat chat) {
  Widget item(ChatRowAction a, IconData icon, String label) => ListTile(
    key: Key('chat-action-${a.name}'),
    leading: Icon(icon),
    title: Text(label),
    onTap: () => Navigator.of(context).pop(a),
  );

  return showModalBottomSheet<ChatRowAction>(
    context: context,
    showDragHandle: true,
    builder:
        (_) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (chat.muted)
                item(ChatRowAction.unmute, Icons.volume_up_rounded, 'Unmute')
              else ...[
                item(
                  ChatRowAction.mute8h,
                  Icons.volume_off_rounded,
                  'Mute for 8 hours',
                ),
                item(
                  ChatRowAction.mute1w,
                  Icons.volume_off_rounded,
                  'Mute for 1 week',
                ),
                item(
                  ChatRowAction.muteAlways,
                  Icons.volume_off_rounded,
                  'Mute always',
                ),
              ],
              // ponytail: "Mark as read" clears only your own mark; opening the
              // chat reads its messages (and tells the friend), as it should.
              if (chat.markedUnread)
                item(
                  ChatRowAction.markRead,
                  Icons.mark_chat_read_outlined,
                  'Mark as read',
                )
              else
                item(
                  ChatRowAction.markUnread,
                  Icons.mark_chat_unread_outlined,
                  'Mark as unread',
                ),
              if (chat.type != 'group')
                item(
                  ChatRowAction.delete,
                  Icons.delete_outline_rounded,
                  'Delete chat',
                ),
            ],
          ),
        ),
  );
}

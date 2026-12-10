import '../model/chat_list_response.dart';

/// Pure presentation logic for the conversations screen.
///
/// Extracted from `ChatScreen` so it can be unit-tested without booting
/// the widget. These functions are side-effect free.

/// Filters [chats] to the conversations whose name contains [query],
/// matched case-insensitively.
///
/// @param  chats  The full conversation list.
/// @param  query  The search text; an empty string matches everything.
/// @return  A new list of the matching conversations, order preserved.
List<Chat> filterChatsByName(List<Chat> chats, String query) {
  return chats
      .where((chat) => chat.name!.toLowerCase().contains(query.toLowerCase()))
      .toList();
}

/// The top-of-list conversation filters. The visible label for [unseen] is
/// "Unseen"; the underlying data field stays `unreadCount`.
enum ChatFilter { all, direct, groups, unseen }

/// Returns the conversations from [chats] that match [filter].
///
/// `all` returns everything; `direct` keeps non-group conversations; `groups`
/// keeps groups (`type == "group"`); `unseen` keeps conversations with any
/// unseen messages (`unreadCount > 0`). Order is preserved.
List<Chat> applyChatFilter(List<Chat> chats, ChatFilter filter) {
  switch (filter) {
    case ChatFilter.all:
      return chats;
    case ChatFilter.direct:
      return chats.where((c) => c.type != "group").toList();
    case ChatFilter.groups:
      return chats.where((c) => c.type == "group").toList();
    case ChatFilter.unseen:
      return chats.where(isUnread).toList();
  }
}

/// Sums the unseen-message count across [chats] for the Unseen badge.
int totalUnread(List<Chat> chats) =>
    chats.fold(0, (sum, c) => sum + c.unreadCount);

/// Number of conversations with anything unseen — the app-icon badge count.
///
/// Counts CONVERSATIONS, not messages: several unopened items in one chat still
/// add just 1, and a chat with nothing unseen adds 0. Kept calm on purpose,
/// since Reacti's unseen folds in unopened media and unwatched reactions.
int unseenConversationCount(List<Chat> chats) =>
    chats.where((c) => isUnread(c) && !c.muted).length;

/// Unread, as WhatsApp's "Unread" filter: something new, or marked unread.
bool isUnread(Chat c) => c.unreadCount > 0 || c.markedUnread;

import 'dart:async';
import 'dart:convert';
import 'dart:developer';

import 'package:reacti_app/features/chat/data/chat_settings_api.dart';
import 'package:reacti_app/features/chat/presentation/widget/chat_row_actions.dart';
import 'package:reacti_app/features/chat/presentation/widget/peer_presence.dart';
import 'package:reacti_app/common_widget/confirm_dialog.dart';
import 'package:reacti_app/common_widget/load_error_retry.dart';
import 'package:reacti_app/constants/text_font_style.dart';
import 'package:reacti_app/features/chat/data/chat_realtime_service.dart';
import 'package:reacti_app/features/chat/data/pending_reactions.dart';
import 'package:reacti_app/features/tour/first_run_tour.dart';
import 'package:reacti_app/features/chat/model/chat_list_response.dart';
import 'package:reacti_app/features/chat/presentation/widget/chat_filter_pill.dart';
import 'package:reacti_app/features/chat/presentation/widget/chat_list_header.dart';
import 'package:reacti_app/features/chat/presentation/widget/chat_list_row.dart';
import 'package:reacti_app/theme/app_theme.dart';
import 'package:reacti_app/helpers/all_routes.dart';
import 'package:reacti_app/helpers/loading_helper.dart';
import 'package:reacti_app/helpers/navigation_service.dart';
import 'package:reacti_app/networks/api_access.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../constants/app_constants.dart';
import '../../../helpers/app_badge.dart';
import '../../../helpers/di.dart';
import '../../../networks/auth_token_store.dart';
import '../logic/chat_list_logic.dart';

/// Top-level conversations screen listing every chat and group the user
/// participates in.
///
/// Shows a [ChatListHeader] (large "Chats" title, New group, inline search),
/// [ChatFilterPill]s, then a [StreamBuilder]-driven list of conversation
/// rows. Subscribes to
/// Pusher private channels so the list refreshes whenever a new direct or
/// group message arrives, and routes to [InboxScreen] or [GroupInboxScreen]
/// when a row is tapped.
class ChatScreen extends StatefulWidget {
  /// Creates the conversations screen.
  const ChatScreen({super.key});

  /// Creates the mutable state managing the Pusher connection and search.
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

/// State for [ChatScreen]; owns the realtime connection, the search state
/// and the cached conversation lists.
class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  /// Tracks whether the soft keyboard is currently visible.
  bool isKeyboardVisible = false;

  /// Listens to the chat-list stream to keep the app-icon badge in sync with
  /// the number of conversations that have anything unseen.
  StreamSubscription? _badgeSub;

  /// Controller for the (unused) inline chat input.
  final TextEditingController chatController = TextEditingController();

  /// Scroll controller for the conversation list.
  final ScrollController _scrollController = ScrollController();

  /// Owns the Pusher realtime connection for this screen.
  final ChatRealtimeService _realtime = ChatRealtimeService();

  /// The current user's access token, used to authorize private channels.
  late final String userToken;

  /// Rows someone is typing in, keyed `single:<userId>` / `group:<groupId>`,
  /// with the line to show; each clears itself after [kTypingShowFor].
  final Map<String, String> _typing = {};
  final Map<String, Timer> _typingTimers = {};

  /// Shows [line] on the row [key] for a few seconds.
  void _showTyping(String key, String line) {
    _typingTimers[key]?.cancel();
    _typingTimers[key] = Timer(kTypingShowFor, () {
      if (mounted) setState(() => _typing.remove(key));
    });
    setState(() => _typing[key] = line);
  }

  /// Loads the chat list, reads the auth token and opens the Pusher
  /// connection.
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    userToken = AuthTokenStore.instance.token ?? '';
    // getAllMessageRx.getAllMessage();
    // getAllRoomRx.getRoomList();
    getAllChatRx.getAllChat();

    // Keep the app-icon badge in sync with the live chat list: every emission
    // (initial load, realtime message, or refresh-on-return) recomputes the
    // count of conversations with anything unseen. Fail-safe inside [AppBadge].
    _badgeSub = getAllChatRx.getChatStream.listen((data) {
      if (data is ChatListResponse) {
        AppBadge.set(unseenConversationCount(data.data?.chats ?? []));
      }
    });

    connect();
    unawaited(pendingReactions.resend());
  }

  /// On resume, refresh the chat list so the badge reflects anything that
  /// arrived (and any reads) while the app was backgrounded.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      getAllChatRx.getAllChat();
      // Reactions cut off when the app was left go out again now.
      unawaited(pendingReactions.resend());
    }
  }

  /// Cancels the Pusher subscriptions, disconnects the client and disposes
  /// the controllers.
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _badgeSub?.cancel();
    _scrollController.dispose();
    chatController.dispose();
    // _keyboardVisibilitySubscription.cancel();
    _realtime.dispose();
    for (final t in _typingTimers.values) {
      t.cancel();
    }
    super.dispose();
  }

  /// Opens the Pusher websocket connection and subscribes to the user's
  /// private direct-message and group-message channels.
  ///
  /// When either channel broadcasts a message-send event the chat list is
  /// reloaded via `getAllChatRx.getAllChat()` so previews stay current.
  void connect() async {
    _realtime.connect(
      authToken: userToken,
      subscriptions: [
        ChatChannelSubscription(
          channelName: "private-chat-receiver.${appData.read(kKeyUserId)}",
          eventName: 'App\\Events\\MessageSendEvent',
        ),
        ChatChannelSubscription(
          channelName: "private-group-message.${appData.read(kKeyUserId)}",
          eventName: 'App\\Events\\GroupMessageSendEvent',
        ),
        ChatChannelSubscription(
          channelName: "private-chat-receiver.${appData.read(kKeyUserId)}",
          eventName: 'TypingEvent',
        ),
      ],
      onEvent: (event) {
        if (event.name.contains('Typing')) {
          final t = json.decode(event.data);
          final groupId = t['groupId'];
          if (groupId == null) {
            _showTyping('single:${t['senderId']}', presenceLine(typing: true)!);
          } else {
            _showTyping(
              'group:$groupId',
              presenceLine(typing: true, typingName: '${t['senderName']}')!,
            );
          }
          return;
        }
        // A message landed: whoever was typing has sent it.
        if (_typing.isNotEmpty) setState(_typing.clear);
        log("===========Come Here==========");
        getAllChatRx.getAllChat();
        // final messageData = json.decode(event.data);
        // log("Received data: $messageData");
      },
    );
  }

  /// Controller for the inline conversation search field.
  final _searchController = TextEditingController();

  /// Focus node used to focus the search field when search mode opens.
  final _searchFocusNode = FocusNode();

  /// Whether the header is currently in search mode.
  bool _isSearching = false;

  /// All conversations as returned by the API.
  List<Chat> allChats = [];

  /// The active top-of-list filter (All / 1:1 / Groups / Unseen).
  ChatFilter _activeFilter = ChatFilter.all;

  /// Rebuilds the list when the search query changes; the displayed list is
  /// recomputed in [build] from the search text and [_activeFilter] via the
  /// pure [filterChatsByName] / [applyChatFilter] helpers.
  void _filterChatList(String query) {
    setState(() {});
  }

  /// Opens search (focusing the field) or closes it (clearing the query).
  void _toggleSearch() {
    setState(() {
      _isSearching = !_isSearching;
      if (_isSearching) {
        _searchFocusNode.requestFocus();
      } else {
        _searchController.clear();
      }
    });
  }

  /// Builds the screen: the large-title header with search, the filter
  /// pills, and the conversation list driven by the chat stream, with
  /// skeleton rows while it loads.
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          ChatListHeader(
            searching: _isSearching,
            searchController: _searchController,
            searchFocusNode: _searchFocusNode,
            onQueryChanged: _filterChatList,
            onToggleSearch: _toggleSearch,
            // New-group action, re-homed here from the removed bottom-bar
            // center button. No coach mark: groups are for someone who has
            // already sent a Reacti, and they find "+" on their own.
            onNewGroup:
                () => NavigationService.navigateTo(Routes.createGroupRoute),
          ),
          SizedBox(height: 8.h),
          // Drive the chips off the same chat stream so the Unseen badge updates
          // LIVE on every emission — a new message (Pusher → getAllChat) or the
          // refresh-on-return after opening a chat — not only when the whole
          // screen happens to rebuild.
          StreamBuilder(
            stream: getAllChatRx.getChatStream,
            builder: (context, asyncSnapshot) {
              if (asyncSnapshot.hasData) {
                final ChatListResponse response = asyncSnapshot.data;
                allChats = response.data?.chats ?? [];
              }
              return _buildFilterChips();
            },
          ),
          SizedBox(height: 4.h),
          Expanded(child: _buildChatList()),
        ],
      ),
    );
  }

  /// Builds the conversation list driven by the chat stream, with shimmer
  /// placeholders while loading and an error/empty state otherwise.
  Widget _buildChatList() {
    return StreamBuilder(
      stream: getAllChatRx.getChatStream,
      builder: (context, asyncSnapshot) {
        if (asyncSnapshot.connectionState == ConnectionState.waiting) {
          return ListView.builder(
            physics: BouncingScrollPhysics(),
            padding: _listPadding(context),
            itemCount: 10, // number of shimmer items
            itemBuilder: (context, index) => const ChatListRowSkeleton(),
          );
        } else if (asyncSnapshot.hasData) {
          ChatListResponse response = asyncSnapshot.data;
          allChats = response.data?.chats ?? [];
          final searched = filterChatsByName(
            allChats,
            _isSearching ? _searchController.text : '',
          );
          final displayed = applyChatFilter(searched, _activeFilter);
          return displayed.isEmpty
              ? Center(
                child: Text(
                  "No chats found",
                  style: TextFontStyle.headline14w500CFFFFFFPoppins.copyWith(
                    color: context.reacti.textPrimary,
                  ),
                ),
              )
              : ListView.builder(
                physics: BouncingScrollPhysics(),
                padding: _listPadding(context),
                itemCount: displayed.length,
                itemBuilder: (context, index) {
                  final data = displayed[index];
                  final row = ChatListRow(
                    chat: data,
                    typing: _typing['${data.type}:${data.id}'],
                    onTap: () => _openChat(data),
                    // Long-press for WhatsApp's chat actions: mute, mark as
                    // unread, and delete (1:1 only).
                    onLongPress: () => _onRowLongPress(data),
                  );

                  // The step after "Send my first Reacti" for anyone who
                  // already has friends: they get no Friends mark, so without
                  // this the card's button drops them here with nothing to do
                  // next. Only the top row carries it — one mark, one key.
                  if (index != 0) return row;
                  return TourMark(
                    markKey: FirstRunTour.firstChatKey,
                    showOnceKey: kKeyTourFirstChatSeen,
                    title: "Pick someone",
                    description:
                        "Open a chat to send your first Reacti to them.",
                    child: row,
                  );
                },
              );
        } else if (asyncSnapshot.hasError) {
          // A failed load previously rendered a blank screen; show a
          // message and a retry that re-runs the chat-list fetch.
          return LoadErrorRetry(
            message: "Couldn't load your chats.",
            onRetry: () => getAllChatRx.getAllChat(),
          );
        } else {
          return SizedBox.shrink();
        }
      },
    );
  }

  /// Padding for the conversation list (and its shimmer): rows run edge to
  /// edge, and the bottom clears the floating nav bar, which the shell draws
  /// over the body (it reports its height as bottom padding).
  EdgeInsets _listPadding(BuildContext context) => EdgeInsets.only(
    top: 4.h,
    bottom: MediaQuery.paddingOf(context).bottom + 16.h,
  );

  /// Opens the conversation behind [data]: loads its thread first, then
  /// pushes the 1:1 or group inbox, and refreshes the list on return.
  void _openChat(Chat data) {
    if (data.type == "group") {
      log("Room Id is =====> ${data.id}");
      getGroupInboxRx
          .getGroupInboxMessage(id: data.id ?? 0)
          .waitingForSuccess()
          .then((success) {
            if (success) {
              // Refresh on return so the unseen counts / Unseen filter update
              // once the thread is opened (the backend marks it read).
              NavigationService.navigateToWithArgs(Routes.groupInboxRoute, {
                'roomId': data.roomId,
                'name': data.name ?? "",
                'groupImage': data.avatar ?? "",
                'unreadOnOpen': data.unreadCount,
              }).then((_) => getAllChatRx.getAllChat());
            }
          });
    } else {
      getInboxMessageRx.getInboxMessage(id: data.id!).waitingForSuccess().then((
        success,
      ) {
        // Refresh on return so unseen counts update.
        NavigationService.navigateToWithArgs(Routes.inboxRoute, {
          'id': data.id,
          'roomId': data.roomId,
          'name': data.name ?? "",
          'image': data.avatar ?? "",
          'unreadOnOpen': data.unreadCount,
        }).then((_) => getAllChatRx.getAllChat());
      });
    }
  }

  /// Confirms, then deletes the whole conversation with [chat].
  ///
  /// Runs the long-press action picked for [chat]; a failed save says so.
  Future<void> _onRowLongPress(Chat chat) async {
    final id = chat.id;
    final action = await showChatRowActions(context, chat);
    if (action == null || id == null || !mounted) return;
    if (action == ChatRowAction.delete) return _confirmAndDeleteChat(chat);

    final ok = await updateChatSettings(
      type: chat.type == 'group' ? 'group' : 'single',
      id: id,
      mute: muteValueOf(action),
      unread: switch (action) {
        ChatRowAction.markUnread => true,
        ChatRowAction.markRead => false,
        _ => null,
      },
    );
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't save. Try again.")),
      );
      return;
    }
    getAllChatRx.getAllChat();
  }

  /// Asks first, and says plainly that it cannot be undone: this removes every
  /// message in the thread, including reactions the other person recorded, and
  /// there is nothing anywhere to bring them back.
  Future<void> _confirmAndDeleteChat(Chat chat) async {
    final id = chat.id;
    if (id == null) return;
    final name = chat.name ?? 'this chat';

    final confirmed = await confirmAction(
      context,
      title: 'Delete chat with $name?',
      message:
          'Every message and reaction in this chat will be deleted for '
          'you. This cannot be undone.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!confirmed || !mounted) return;

    final ok = await deleteChatRx.deleteChat(receiverId: id);
    if (!mounted) return;

    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't delete the chat. Try again.")),
      );
      return;
    }
    // Refresh so the row goes rather than lingering until the next visit.
    getAllChatRx.getAllChat();
  }

  /// Builds the horizontal filter-chip row (All / 1:1 / Groups / Unseen).
  ///
  /// Scrolls horizontally so it never overflows, and follows the ambient
  /// text direction (RTL for Hebrew). The Unseen chip carries a count badge
  /// summed across all conversations.
  Widget _buildFilterChips() {
    final unseen = totalUnread(allChats);
    return SizedBox(
      height: 32.r,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: 16.w),
        children: [
          _filterChip(label: "All", filter: ChatFilter.all),
          _filterChip(label: "1:1", filter: ChatFilter.direct),
          _filterChip(label: "Groups", filter: ChatFilter.groups),
          _filterChip(
            label: "Unread",
            filter: ChatFilter.unseen,
            badge: unseen,
          ),
        ],
      ),
    );
  }

  /// Builds one filter pill; [badge] is the count shown after the label.
  Widget _filterChip({
    required String label,
    required ChatFilter filter,
    int badge = 0,
  }) {
    return Padding(
      padding: EdgeInsetsDirectional.only(end: 8.w),
      child: ChatFilterPill(
        label: label,
        selected: _activeFilter == filter,
        count: badge,
        onTap: () => setState(() => _activeFilter = filter),
      ),
    );
  }
}

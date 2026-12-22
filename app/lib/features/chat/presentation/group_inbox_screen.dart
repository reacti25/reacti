import 'package:reacti_app/features/chat/presentation/widget/emoji_reactions.dart';
import 'package:reacti_app/features/chat/presentation/widget/unread_divider.dart';
import 'package:reacti_app/features/chat/data/presence_api.dart';
import 'package:reacti_app/features/chat/presentation/widget/peer_presence.dart';
import 'dart:async';
import 'dart:convert';

import 'package:reacti_app/features/chat/data/chat_realtime_service.dart';
import 'package:reacti_app/features/chat/data/group_mark_read_api.dart';
import 'package:reacti_app/features/chat/logic/edit_window.dart';
import 'package:reacti_app/features/chat/logic/group_thread_rows.dart';
import 'package:reacti_app/features/chat/logic/message_reconciler.dart';
import 'package:reacti_app/features/chat/model/group_inbox_response.dart';
import 'package:reacti_app/features/chat/presentation/widget/receiver_message_widget.dart';
import 'package:reacti_app/features/chat/presentation/widget/sender_message_widget.dart';
import 'package:reacti_app/helpers/all_routes.dart';
import 'package:reacti_app/helpers/feedback_service.dart';
import 'package:reacti_app/helpers/notification_route.dart';
import 'package:reacti_app/helpers/notification_services.dart';
import 'package:reacti_app/helpers/loading_helper.dart';
import 'package:reacti_app/helpers/media_prefetch.dart';
import 'package:reacti_app/helpers/navigation_service.dart';
import 'package:reacti_app/helpers/toast.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../analytics/media_seal_analytics.dart';
import '../../../analytics/message_delivery_analytics.dart';
import '../../../constants/app_constants.dart';
import '../../../common_widget/load_error_retry.dart';
import '../../../helpers/di.dart';
import '../../../networks/auth_token_store.dart';
import '../../../networks/api_access.dart';
import '../../group_details/model/group_details_response.dart'
    show GroupDetailsResponse;
import 'forward_picker_screen.dart';
import 'media_picker_mixin.dart';
import 'media_seal.dart';
import 'watch_together_screen.dart';
import 'widget/chat_app_bar_title.dart';
import 'widget/chat_bubble_layout.dart';
import 'widget/day_pill.dart';
import 'widget/chat_reply_banner.dart';
import 'widget/delete_choice_sheet.dart';
import 'widget/group_reaction_cluster.dart';
import 'widget/reactions_waiting_strip.dart';
import 'widget/message_action_menu.dart';
import 'widget/message_details_sheet.dart';
import 'widget/message_edit_bar.dart';
import 'widget/message_thread_skeleton.dart';
import 'widget/one_time_notice.dart';
import 'widget/scroll_to_bottom_button.dart';
import 'widget/sealed_status_tracker.dart';
import 'widget/send_message_widget.dart';

/// Full-screen group conversation view.
///
/// Shows the message thread for a group, the composer ([SendMessageWidget])
/// and supports the reaction flow on received media. Subscribes to the
/// user's group-message Pusher channel so incoming messages append in
/// realtime and reconciles optimistic local messages with their
/// server-confirmed counterparts. Opened by [ChatScreen] for group rows.
class GroupInboxScreen extends StatefulWidget {
  /// Identifier of the group room, used for the API and realtime channel.
  final int roomId;

  /// Display name of the group, shown in the app bar.
  final String name;

  /// Avatar image URL of the group.
  final String groupImage;

  /// How many messages were unread when opened, for the "N unread
  /// messages" line (from the chats list; 0 shows none).
  final int unreadOnOpen;

  /// The message a tapped notification points at; the chat scrolls to it.
  final int? openAtMessageId;

  /// Creates the group inbox screen.
  const GroupInboxScreen({
    super.key,
    required this.roomId,
    required this.name,
    required this.groupImage,
    this.unreadOnOpen = 0,
    this.openAtMessageId,
  });

  /// Creates the mutable state managing the thread and realtime connection.
  @override
  State<GroupInboxScreen> createState() => _GroupInboxScreenState();
}

/// State for [GroupInboxScreen]; owns the message list, the Pusher
/// connection, media selection and the reply/highlight state.
class _GroupInboxScreenState extends State<GroupInboxScreen>
    with MediaPickerMixin<GroupInboxScreen> {
  /// Controller backing the composer's text field.
  final _messageController = TextEditingController();

  /// "Dana is typing…" under the group name, in place of the members.
  final _typers = PeerPresence();

  /// Tells the other members we are typing, at most every few seconds.
  late final _typingSignal = TypingSignal(
    () => PresenceApi.typing(groupId: widget.roomId),
  );

  /// Forwards composer edits to [_typingSignal].
  void _onComposerChanged() => _typingSignal.changed(_messageController.text);

  /// Scroll controller for the (reversed) message list.
  final ScrollController _scrollController = ScrollController();

  /// Owns the Pusher realtime connection for this screen.
  final ChatRealtimeService _realtime = chatRealtimeServiceFactory();

  /// The current user's access token, used to authorize the private channel.
  late final String userToken;

  /// Local, mutable copy of the group messages, newest-first.
  List<Message> cList = [];

  /// Read receipts are always on in groups (WhatsApp's rule): the 1:1
  /// setting never hides who read a group message.
  static const _readReceiptsEnabled = true;

  // MediaPickerMixin hooks: group sends target the room id and are a group.
  @override
  int get mediaConversationId => widget.roomId;

  @override
  bool get isGroupConversation => true;

  @override
  int insertOptimisticMedia(XFile file, String mediaType, String caption) {
    final tempId = nextOptimisticId();
    final localMessage = Message(
      id: tempId,
      senderId: appData.read(kKeyUserId),
      groupId: widget.roomId,
      text: caption,
      file: file.path,
      localPath: file.path,
      mediaType: mediaType,
      isLocal: true,
      createdAt: "Just now",
      sender: Sender(id: appData.read(kKeyUserId), firstName: "Me"),
      isOneTime: oneTimeArmed.value,
    );
    setState(() => cList.insert(0, localMessage));
    return tempId;
  }

  @override
  void reconcileOptimisticMedia(int tempId, bool success) {
    if (success) {
      setState(() {
        final i = cList.indexWhere((c) => c.id == tempId);
        if (i != -1) cList[i] = cList[i].copyWith(isLocal: false);
      });
    } else {
      setState(() => cList.removeWhere((c) => c.id == tempId));
      getGroupInboxRx.getGroupInboxMessage(id: widget.roomId, limit: _pageSize);
    }
  }

  /// The last server response already folded into [cList]. Tracked so we
  /// re-sync only when a genuinely new response arrives (not on every
  /// rebuild), which is what lets a re-entered screen adopt the fresh fetch
  /// instead of the stale value the shared stream replays first.
  GroupInboxResponse? _lastAppliedResponse;

  /// Cursor lazy-load: how many messages a page holds (newest page on open,
  /// then older pages as the user scrolls up).
  static const int _pageSize = 6;

  /// id of the oldest message currently loaded — the cursor for the next older
  /// page. Null until the first page lands.
  int? _oldestLoadedId;

  /// Whether older messages remain (from the server's `has_more`). Stops the
  /// scroll-to-load once the start of the thread is reached.
  bool _hasMoreOlder = true;

  /// Whether the signed-in user is an admin of this group, as the latest
  /// loaded thread reported it. An admin may delete anyone's message for
  /// everyone.
  bool _isAdmin = false;

  /// Guards against firing more than one older-page fetch at a time.
  bool _loadingOlder = false;

  /// Text of the message being replied to, shown in the reply banner.
  String? _replyMessage;

  /// Media URL of the message being replied to.
  String? _replyImage;

  /// Media kind of the message being replied to.
  String? _replyMediaType;

  /// Identifier of the message being replied to.
  int? _replyToId;

  /// Full quoted-message model attached to the outgoing reply.
  ReplyTo? _replyToData;

  /// Identifier of the message currently highlighted after a reply jump.
  int? _highlightedMessageId;

  /// The group message currently being edited, or null when not in edit mode.
  /// While set, the composer is replaced by the [MessageEditBar].
  Message? _editingMessage;

  /// Whether the scroll-to-bottom button should be shown.
  bool _showScrollToBottom = false;

  /// Original whose cluster just gained a live reaction while scrolled out of
  /// view; drives the "New reaction" pill that jumps to it. Reactions fold
  /// under their original instead of landing at the bottom, so without this
  /// a reaction to an older media could go unnoticed.
  int? _newReactionOriginalId;

  /// Per-message [GlobalKey]s used to scroll a message into view on a reply
  /// jump.
  final Map<int, GlobalKey> _messageKeys = {};

  /// Stages a reply to a message, recording its [text], optional [imageUrl]
  /// and [mediaType], the [replyToId] and the full [replyToData] model, then
  /// rebuilds to show the reply banner.
  void _setReplyMessage(
    String text, {
    String? imageUrl,
    String? mediaType,
    int? replyToId,
    ReplyTo? replyToData,
  }) {
    setState(() {
      _replyMessage = text;
      _replyImage = imageUrl; // Store network image URL
      _replyMediaType = mediaType;
      _replyToId = replyToId;
      _replyToData = replyToData;
    });
  }

  /// Opens the WhatsApp-style action menu for [data] at the press [position].
  ///
  /// Group messages offer reply, forward, copy (text only), edit, details and
  /// delete.
  void _showMessageMenu(
    BuildContext context,
    Offset position,
    Message data, {
    required bool isMine,
  }) {
    final hasText = (data.text ?? "").trim().isNotEmpty;
    // A one-timer is never quoted or forwarded: either would be a second
    // viewing (the server refuses both too).
    final isOneTime = data.isOneTime;
    final actions = <MessageAction>[
      // A reaction's own rows first (Watch together, Full screen, Replay):
      // its bubble holds the player they need.
      ...menuExtrasOf(_messageKeys[data.id]),
      if (!isOneTime)
        MessageAction(
          icon: Icons.reply_rounded,
          label: "Reply",
          onTap: () => _replyToMessage(data),
        ),
      if (!isOneTime)
        MessageAction(
          icon: Icons.forward_rounded,
          label: "Forward",
          onTap: () => _forwardMessage(data),
        ),
      if (hasText)
        MessageAction(
          icon: Icons.copy_rounded,
          label: "Copy",
          onTap: () => _copyMessage(data),
        ),
      // Edit is offered for the user's own text messages (never reactions),
      // and only while still inside the 10-minute window — evaluated as the
      // menu opens, so it disappears once the window has passed rather than
      // showing then failing. The server still enforces the window.
      if (isMine &&
          hasText &&
          data.messageType != 'reaction' &&
          canEditMessageAt(data.sentAtUtc, DateTime.now().toUtc()))
        MessageAction(
          icon: Icons.edit_outlined,
          label: "Edit",
          onTap: () => _startEditing(data),
        ),
      MessageAction(
        icon: Icons.info_outline_rounded,
        label: "Details",
        onTap: () => _showMessageDetails(data, isMine: isMine),
      ),
      MessageAction(
        icon: Icons.delete_outline_rounded,
        label: "Delete",
        isDestructive: true,
        onTap: () => _deleteMessageDialog(data, isMine: isMine),
      ),
    ];
    // WhatsApp's emoji row; never on one-time media (nothing of it stays).
    final canEmoji = !isOneTime && data.id != null;
    showMessageActionMenu(
      context,
      tapPosition: position,
      actions: actions,
      onEmoji: canEmoji ? (e) => _setEmoji(data.id!, e) : null,
      myEmoji: _myEmojiOn(data.emojis),
    );
  }

  /// Opens the recipient picker to forward [data] to other conversations.
  void _forwardMessage(Message data) {
    if (data.id == null) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder:
            (_) => ForwardPickerScreen(
              sourceMessageId: data.id!,
              sourceType: 'group',
            ),
      ),
    );
  }

  /// Shows the delete-choice sheet for a group message: "Delete for me"
  /// always, and "Delete for everyone" for the user's own message ([isMine])
  /// or, when the user is a group admin, for anyone's. On success the message
  /// leaves this screen; other members stop seeing it when their chat next
  /// loads.
  // ponytail: no live removal on other members' open screens (1:1 has none
  // either); add a broadcast the app listens to if that is wanted.
  void _deleteMessageDialog(Message data, {required bool isMine}) {
    if (data.id == null) return;
    void removeWhenDone(Future<bool> request) => request.then((success) {
      if (success && mounted) {
        setState(() => cList.removeWhere((m) => m.id == data.id));
      }
    });
    showModalBottomSheet(
      context: context,
      builder:
          (_) => DeleteChoiceSheet(
            onDeleteForMe: () {
              Navigator.pop(context);
              removeWhenDone(
                deleteForMeRx.deleteGroupForMe(messageId: data.id!),
              );
            },
            onDeleteForEveryone:
                isMine || _isAdmin
                    ? () {
                      Navigator.pop(context);
                      removeWhenDone(
                        deleteMessageRx.deleteGroupMessage(
                          groupId: widget.roomId,
                          messageId: data.id!,
                        ),
                      );
                    }
                    : null,
          ),
    );
  }

  /// Stages a reply to [data] in the composer. Shared by swipe-to-reply and
  /// the action menu so both routes build the quoted preview identically.
  void _replyToMessage(Message data) {
    if (data.isOneTime) return; // swipe-to-reply too, see _showMessageMenu
    _setReplyMessage(
      data.text ?? "",
      imageUrl: data.file,
      replyToId: data.id,
      replyToData: ReplyTo(
        id: data.id,
        senderId: data.senderId,
        text: data.text,
        file: data.file,
        mediaType: data.mediaType,
        isBlurred: data.isBlurred,
        sender: data.sender,
      ),
    );
  }

  /// Copies [data]'s text to the clipboard and confirms with a toast.
  void _copyMessage(Message data) {
    Clipboard.setData(ClipboardData(text: data.text ?? ""));
    ToastUtil.showSuccessMessage("Copied");
  }

  /// Enters edit mode for [data], replacing the composer with the edit bar.
  /// Any in-progress reply is cleared so the two modes never overlap.
  void _startEditing(Message data) {
    setState(() {
      _editingMessage = data;
      _replyMessage = null;
      _replyImage = null;
      _replyMediaType = null;
      _replyToId = null;
      _replyToData = null;
    });
  }

  /// Leaves edit mode without saving.
  void _cancelEditing() {
    setState(() => _editingMessage = null);
  }

  /// Persists the edited [text] for [_editingMessage] via the group edit API
  /// and, on success, updates the local message (text + "edited" flag) and
  /// leaves edit mode. On failure the edit bar stays open (the Rx toasts the
  /// reason, e.g. past the 10-minute edit window).
  void _submitEdit(String text) {
    final data = _editingMessage;
    if (data?.id == null) return;

    editGroupMessageRx
        .editGroupMessage(
          groupId: widget.roomId,
          messageId: data!.id!,
          text: text,
        )
        .then((success) {
          if (!success || !mounted) return;
          setState(() {
            final index = cList.indexWhere((msg) => msg.id == data.id);
            if (index != -1) {
              cList[index] = cList[index].copyWith(text: text, isEdited: true);
            }
            _editingMessage = null;
          });
        });
  }

  /// Shows the message-info sheet: the send time, plus a "seen" label for the
  /// user's own messages (received messages have no outgoing status).
  void _showMessageDetails(Message data, {required bool isMine}) {
    showModalBottomSheet(
      context: context,
      builder:
          (_) => MessageDetailsSheet(
            sentAt: (data.createdAt ?? "").toString(),
            statusLabel: isMine ? _statusLabel(data) : null,
            // WhatsApp's Read by / Delivered to, for your own messages.
            people:
                isMine && data.id != null
                    ? fetchGroupMessageInfo(data.id!)
                    : null,
          ),
    );
  }

  /// Maps a group message's seen state to a human label for the details sheet.
  /// A reaction is "seen" once any recipient watched it; other messages once
  /// every other member has read them.
  String _statusLabel(Message data) {
    final seen =
        data.messageType == 'reaction' ? data.seenByOthers : data.seenByAll;
    if (seen) return "Seen";
    return data.deliveredToAll ? "Delivered" : "Sent";
  }

  /// The page shown from memory while the fresh one loads, if any.
  GroupInboxResponse? _remembered;

  /// The list a new server answer is merged into.
  ///
  /// While the screen still shows the remembered page, that page is only a
  /// stand-in: whatever the server no longer has of it (an erased one-time
  /// exchange, a deleted message) must go, even the newest message, which
  /// [mergeGroupThread] would otherwise keep as "arrived during the fetch".
  List<Message> _withoutRemembered() {
    final remembered = _remembered;
    if (remembered == null || !identical(_lastAppliedResponse, remembered)) {
      return cList;
    }
    final ids = {
      for (final m in remembered.data?.messages ?? const <Message>[]) m.id,
    };
    return [
      for (final m in cList)
        if (!ids.contains(m.id)) m,
    ];
  }

  /// Scrolls to [GroupInboxScreen.openAtMessageId] once, after the first load.
  bool _openedAtMessage = false;
  void _maybeOpenAtMessage() {
    final target = widget.openAtMessageId;
    if (_openedAtMessage || target == null) return;
    _openedAtMessage = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _jumpToMessage(target);
    });
  }

  /// Set when a server response folds in; the first one after opening
  /// places the "N unread messages" line.
  bool _markUnreadStartOnce = false;
  bool _unreadStartPlaced = false;

  /// The message the "N unread messages" line sits above, fixed on open.
  int? _firstUnreadId;

  /// My emoji on [emojis], if any.
  String? _myEmojiOn(List<MessageEmoji> emojis) {
    final me = appData.read(kKeyUserId);
    for (final e in emojis) {
      if (e.userId == me) return e.emoji;
    }
    return null;
  }

  /// Replaces the emoji on message [id] in [cList] (no-op if not loaded).
  void _putEmojis(int id, List<MessageEmoji> emojis) {
    final i = cList.indexWhere((m) => m.id == id);
    if (i == -1 || !mounted) return;
    setState(() => cList[i] = cList[i].copyWith(emojis: emojis));
  }

  /// Puts my [emoji] on message [id] (null takes it off): shown at once,
  /// put back with a note if the server says no.
  Future<void> _setEmoji(int id, String? emoji) async {
    final i = cList.indexWhere((m) => m.id == id);
    if (i == -1) return;
    final before = cList[i].emojis;
    final me = appData.read(kKeyUserId);
    if (me is! int) return;
    _putEmojis(id, withEmoji(before, me, 'You', emoji));
    final saved = await saveEmoji(type: 'group', messageId: id, emoji: emoji);
    if (!mounted) return;
    if (saved == null) {
      _putEmojis(id, before);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't react. Try again.")),
      );
      return;
    }
    _putEmojis(id, saved);
  }

  /// The chips under message [index], or [item] alone when it has none.
  Widget _withEmojiChips(int index, Widget item) {
    if (index >= cList.length || cList[index].emojis.isEmpty) return item;
    final m = cList[index];
    final mine = m.senderId == appData.read(kKeyUserId);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment:
          mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        item,
        Transform.translate(
          // Tucked under the bubble's edge, as WhatsApp does.
          offset: Offset(0, -6.h),
          child: EmojiChips(
            emojis: m.emojis,
            onTap:
                () => showEmojiWho(
                  context,
                  emojis: m.emojis,
                  myId: appData.read(kKeyUserId),
                  onRemoveMine: () => _setEmoji(m.id!, null),
                ),
          ),
        ),
      ],
    );
  }

  /// Message [index] with its emoji chips, after finding (once, on open)
  /// where the unread part starts; [_unreadLine] then draws WhatsApp's
  /// "N unread messages" line above that message, under its day pill.
  Widget _withUnreadLine(int index, Widget item) {
    if (_markUnreadStartOnce && !_unreadStartPlaced) {
      _unreadStartPlaced = true;
      _firstUnreadId = firstUnreadId(
        cList,
        widget.unreadOnOpen,
        fromOthers: (m) => m.senderId != appData.read(kKeyUserId),
        idOf: (m) => m.id,
      );
    }
    return _withEmojiChips(index, item);
  }

  /// The "N unread messages" line for the message with [id], or null when
  /// the unread part does not start there.
  Widget? _unreadLine(int? id) =>
      id != null && id == _firstUnreadId
          ? UnreadDivider(count: widget.unreadOnOpen)
          : null;

  /// Toggles [_showScrollToBottom] and triggers older-page loading.
  void _scrollListener() {
    if (!_scrollController.hasClients) {
      return;
    }

    if (_scrollController.offset > 200 && !_showScrollToBottom) {
      setState(() {
        _showScrollToBottom = true;
      });
    } else if (_scrollController.offset <= 200 && _showScrollToBottom) {
      setState(() {
        _showScrollToBottom = false;
      });
    }

    // Reversed list: nearing maxScrollExtent means scrolling UP toward older
    // messages — fetch the next older page a little before the very top.
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 300 &&
        _hasMoreOlder &&
        !_loadingOlder &&
        _oldestLoadedId != null) {
      _loadOlder();
    }
  }

  /// Fetches the next older page (messages before [_oldestLoadedId]) and
  /// appends it to the end of [cList] (the older end of the reversed list, so
  /// the visible newest area does not jump). Fire-and-forget; never throws.
  Future<void> _loadOlder() async {
    final cursor = _oldestLoadedId;
    if (cursor == null || _loadingOlder || !_hasMoreOlder) {
      return;
    }
    setState(() => _loadingOlder = true);

    final response = await getGroupInboxRx.fetchOlder(
      id: widget.roomId,
      before: cursor,
      limit: _pageSize,
    );

    if (!mounted) {
      return;
    }
    setState(() {
      _loadingOlder = false;
      final older = response?.data?.messages;
      if (older == null || older.isEmpty) {
        _hasMoreOlder = response?.data?.pagination?.hasMore ?? false;
        return;
      }
      // Older page is newest-first; append at the end (older) and dedup.
      cList = appendOlderGroupThread(cList, List<Message>.from(older));
      _oldestLoadedId = cList.isNotEmpty ? cList.last.id : cursor;
      _hasMoreOlder = response?.data?.pagination?.hasMore ?? false;
    });

    // With a small page size the loaded messages may not fill the screen, so
    // there is nothing to scroll and the scroll-to-load trigger can't fire.
    // Keep pulling older pages until the viewport is filled (or no more).
    _maybeFillViewport();
  }

  /// If the thread doesn't fill the viewport yet (nothing scrollable) and older
  /// messages remain, load another page — so a small [_pageSize] still works on
  /// tall screens where the first page wouldn't otherwise be scrollable.
  void _maybeFillViewport() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) {
        return;
      }
      if (_scrollController.position.maxScrollExtent <= 0 &&
          _hasMoreOlder &&
          !_loadingOlder &&
          _oldestLoadedId != null) {
        _loadOlder();
      }
    });
  }

  /// Flags [originalId] for the "New reaction" pill when its cluster is not
  /// built right now (scrolled out of the lazy list). A built cluster shows
  /// the new bubble by itself.
  void _noteReactionOffscreen(int? originalId) {
    if (originalId == null || !mounted) return;
    if (!cList.any((m) => m.id == originalId)) return;
    if (_messageKeys[originalId]?.currentContext != null) return;
    setState(() => _newReactionOriginalId = originalId);
  }

  /// The pill shown in the FAB slot while a reaction landed out of view.
  Widget _newReactionPill(int originalId) => Padding(
    padding: EdgeInsets.only(bottom: 70.h),
    child: FilledButton.tonalIcon(
      onPressed: () {
        setState(() => _newReactionOriginalId = null);
        _jumpToMessage(originalId);
      },
      icon: const Icon(Icons.videocam_outlined),
      label: const Text('New reaction'),
    ),
  );

  /// Animates the (reversed) list back to the newest message.
  void _scrollToBottom() {
    _scrollController.animateTo(
      0.0,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
    );
  }

  /// Scrolls the message identified by [messageId] into view and briefly
  /// highlights it.
  ///
  /// Prefers the message's registered [GlobalKey]; if that is not laid out
  /// it falls back to an estimated offset. The highlight is cleared after
  /// two seconds.
  void _jumpToMessage(int messageId) {
    setState(() {
      _highlightedMessageId = messageId;
    });

    final key = _messageKeys[messageId];
    if (key != null && key.currentContext != null) {
      Scrollable.ensureVisible(
        key.currentContext!,
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeInOut,
      );
    } else {
      final index = cList.indexWhere((m) => m.id == messageId);
      if (index != -1) {
        _scrollController.animateTo(
          index * 150.0, // Estimate height
          duration: const Duration(milliseconds: 500),
          curve: Curves.easeInOut,
        );
      }
    }

    // Reset highlight after 2 seconds
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() {
          _highlightedMessageId = null;
        });
      }
    });
  }

  /// Reads the auth token, opens the Pusher connection, loads the group
  /// conversation and attaches the scroll listener.
  ///
  /// The composer listens to its own text field, so typing does not rebuild
  /// this screen.
  @override
  void initState() {
    super.initState();
    setOpenChat('group:${widget.roomId}');

    userToken = AuthTokenStore.instance.token ?? '';
    connect();
    _messageController.addListener(_onComposerChanged);
    // What the chat list counts as unread, or the message a notification
    // points at, is newer than the remembered page: the unread line and the
    // jump are placed once, on the first page shown, so show the skeleton.
    if (widget.unreadOnOpen > 0 || widget.openAtMessageId != null) {
      getGroupInboxRx.forget(widget.roomId);
    }
    _remembered = getGroupInboxRx.open(widget.roomId);
    // Cursor lazy-load: fetch only the newest page on open; older pages load as
    // the user scrolls up (see _loadOlder). Falls back to the full thread on
    // older backends that ignore `limit`.
    getGroupInboxRx.getGroupInboxMessage(id: widget.roomId, limit: _pageSize);

    // Opening the group marks its messages read so the chat-list "Unseen"
    // count clears on return. Fire-and-forget — never blocks opening the group.
    GroupMarkReadApi.instance.markRead(widget.roomId);

    // The member names for the title line. Fire-and-forget: a failure only
    // leaves the title without its second line.
    unawaited(groupDetailsRx.getGroupDetails(id: widget.roomId));

    _scrollController.addListener(_scrollListener);
  }

  /// Detaches listeners, cancels the Pusher subscriptions, disconnects the
  /// client and clears the cached message list.
  @override
  void dispose() {
    if (openChatKey == 'group:${widget.roomId}') setOpenChat(null);
    _scrollController.removeListener(_scrollListener);
    _scrollController.dispose();
    _messageController.removeListener(_onComposerChanged);
    _typers.dispose();
    _realtime.dispose();
    cList.clear();
    // Renew what is remembered of this group, so the next open shows it as
    // it was left (the messages sent meanwhile included), not as first loaded.
    unawaited(
      getGroupInboxRx.getGroupInboxMessage(id: widget.roomId, limit: _pageSize),
    );
    super.dispose();
  }

  /// Opens the Pusher websocket connection and subscribes to the user's
  /// private group-message channel.
  ///
  /// Each `GroupMessageSendEvent` is decoded into a [Message]; if it matches
  /// an outstanding optimistic local message that entry is reconciled in
  /// place (keeping its local file as a placeholder), otherwise the message
  /// is inserted at the head of the list.
  void connect() async {
    _realtime.connect(
      authToken: userToken,
      subscriptions: [
        ChatChannelSubscription(
          channelName: "private-group-message.${appData.read(kKeyUserId)}",
          eventName: 'App\\Events\\GroupMessageSendEvent',
        ),
        ChatChannelSubscription(
          channelName: "private-group-message.${appData.read(kKeyUserId)}",
          eventName: 'GroupMessageViewedEvent',
        ),
        ChatChannelSubscription(
          channelName: "private-group-message.${appData.read(kKeyUserId)}",
          eventName: 'GroupMessageReadEvent',
        ),
        ChatChannelSubscription(
          channelName: "private-group-message.${appData.read(kKeyUserId)}",
          eventName: 'GroupOneTimeChangedEvent',
        ),
        // Someone put or took off an emoji on a message here.
        ChatChannelSubscription(
          channelName: "private-group-message.${appData.read(kKeyUserId)}",
          eventName: 'MessageEmojiEvent',
        ),
        // "Dana is typing…": sent to our own channel; filtered below.
        ChatChannelSubscription(
          channelName: "private-chat-receiver.${appData.read(kKeyUserId)}",
          eventName: 'TypingEvent',
        ),
      ],
      onEvent: (event) {
        // A one-timer in some group was erased or screenshotted: reload this
        // one if it is that group, which brings each member's own view back.
        if (event.name.contains('Typing')) {
          final t = json.decode(event.data);
          if (t['groupId'] == widget.roomId) {
            _typers.typing('${t['senderName'] ?? ''}'.trim());
          }
          return;
        }
        if (event.name.contains('MessageEmoji')) {
          final e = json.decode(event.data);
          if (e['type'] == 'group' &&
              e['chatId'] == widget.roomId &&
              e['messageId'] is int) {
            _putEmojis(e['messageId'] as int, parseEmojis(e['emojis']));
          }
          return;
        }
        if (event.name.contains('GroupOneTimeChanged')) {
          final groupId = json.decode(event.data)['groupId'];
          if (groupId == widget.roomId) _reloadThread();
          return;
        }
        // The original media sender watched one of our reactions — flip its
        // "watched" dot green live. Payload carries only the viewed message id.
        if (event.name.contains('GroupMessageViewed')) {
          final data = json.decode(event.data);
          final viewedId = data['messageId'] ?? data['message_id'];
          if (viewedId != null) {
            final index = cList.indexWhere((m) => m.id == viewedId);
            if (index != -1 && !cList[index].seenByOthers && mounted) {
              setState(() {
                cList[index] = cList[index].copyWith(seenByOthers: true);
              });
            }
          }
          return;
        }
        // All other members have now read one of our messages — flip its text
        // double-check live. Payload carries the read message id.
        if (event.name.contains('GroupMessageRead')) {
          final data = json.decode(event.data);
          final readId = data['messageId'] ?? data['message_id'];
          if (readId != null) {
            final index = cList.indexWhere((m) => m.id == readId);
            if (index != -1 && !cList[index].seenByAll && mounted) {
              setState(() {
                cList[index] = cList[index].copyWith(seenByAll: true);
              });
            }
          }
          return;
        }
        final messageData = json.decode(event.data);

        // A one-timer's broadcast carries no link (it is one payload for every
        // member, and each member has their own): fetch this member's view.
        if (messageData['message']?['is_one_time'] == true) {
          if (messageData['message']['group_id'] == widget.roomId) {
            _reloadThread();
          }
          return;
        }

        final newMessage = Message(
          id: messageData['message']['id'],
          senderId: messageData['message']['sender_id'],
          groupId: messageData['message']['group_id'],
          text: messageData['message']['text'],
          createdAt: messageData['message']['created_at'],
          sentAtUtc:
              messageData['message']['created_at_utc'] == null
                  ? null
                  : DateTime.tryParse(
                    messageData['message']['created_at_utc'],
                  )?.toUtc(),
          file: messageData['message']['file'],
          isBlurred:
              (messageData['message']['is_blurred'] == true ||
                      messageData['message']['is_blurred'] == 1)
                  ? 1
                  : 0,
          mediaType: messageData['message']['media_type'],
          sender: Sender(
            id: messageData['message']['sender']['id'],
            firstName: messageData['message']['sender']['first_name'],
            lastName: messageData["message"]['sender']['last_name'],
            avatar: messageData['message']['sender']['avatar'],
          ),
          group: Group(
            id: messageData['message']['group']['id'],
            name: messageData['message']['group']['name'],
            avatar: messageData['message']['group']['avatar'],
          ),
          messageType: messageData['message']['message_type'],
          replyTo:
              messageData['message']['reply_to'] == null
                  ? null
                  : ReplyTo(
                    id: messageData['message']['reply_to']['id'],
                    senderId: messageData['message']['reply_to']['sender_id'],
                    text: messageData['message']['reply_to']['text'],
                    file: messageData['message']['reply_to']['file'],
                    mediaType: messageData['message']['reply_to']['media_type'],
                    isBlurred: messageData['message']['reply_to']['is_blurred'],
                    sender:
                        messageData['message']['reply_to']['sender'] == null
                            ? null
                            : Sender(
                              id:
                                  messageData['message']['reply_to']['sender']['id'],
                              firstName:
                                  messageData['message']['reply_to']['sender']['first_name'],
                              lastName:
                                  messageData['message']['reply_to']['sender']['last_name'],
                              avatar:
                                  messageData['message']['reply_to']['sender']['avatar'],
                            ),
                  ),
        );

        // React-to-unlock (Feature 6): the server gate only filters the fetch,
        // so a live reaction from another member must be withheld here too until
        // the viewer has reacted to its original. Bump the original's waiting
        // count instead of inserting the reaction; it appears on the next fetch
        // once the viewer reacts. Own echoes and the original's sender pass
        // through (the original then reads viewerHasReacted == true).
        if (newMessage.messageType == 'reaction' &&
            newMessage.senderId != appData.read(kKeyUserId)) {
          final originalId = newMessage.replyTo?.id;
          _noteReactionOffscreen(originalId);
          final oi =
              originalId == null
                  ? -1
                  : cList.indexWhere((m) => m.id == originalId);
          if (oi != -1 && !cList[oi].viewerHasReacted) {
            if (mounted) {
              setState(() {
                cList[oi] = cList[oi].copyWith(
                  reactionsWaiting: cList[oi].reactionsWaiting + 1,
                );
              });
            }
            return;
          }
        }

        // Observability: a realtime group message landed for this recipient.
        // Joined with the server's message_persisted, this surfaces
        // persisted-but-not-delivered drops. Fire-and-forget.
        trackMessageReceived(
          scope: 'group',
          messageType: messageTypeFromRealtime(
            rawType: messageData['message']['message_type'],
            file: messageData['message']['file'],
          ),
        );

        // Prefetch the media now (Pusher receipt) so tapping the blurred
        // placeholder later opens it from cache. Fire-and-forget.
        MediaPrefetch.onMessageReceived(
          file: messageData['message']['file'],
          mediaType: messageData['message']['media_type'],
        );

        setState(() {
          // Merge the incoming server message into the local list,
          // reconciling any optimistic entry. See `reconcileGroupMessage`.
          cList = reconcileGroupMessage(cList, newMessage);
        });

        // Live read receipt: we're in the group, so a member's message is read
        // the moment it lands — mark it read so the sender's text double-check
        // upgrades live (not only when we re-open the group). Fire-and-forget;
        // only for others' messages, never our own echoes.
        final myId = appData.read(kKeyUserId);
        if (newMessage.senderId != null && newMessage.senderId != myId) {
          _typers.messageArrived();
          GroupMarkReadApi.instance.markRead(widget.roomId);
          // Subtle tick for a genuinely-new inbound message (not our own echo).
          FeedbackService.messageReceived();
        }
      },
    );
  }

  /// Where our own sent [data] media stands in the group (see
  /// [SealedStatusTracker]), or null when it gets no tracker: text,
  /// reactions, and media still uploading.
  ///
  /// "Opened" means at least one member opened it (the live viewed event
  /// keeps that current), shown only while our read receipts are on.
  /// "Reaction back" waits for every other member's reaction; until then
  /// the word counts them ([groupSealStatus]).
  ({SealStep step, String? label})? _sealStatusOf(Message data) {
    if ((data.file ?? '').isEmpty ||
        data.messageType == 'reaction' ||
        data.isLocal == true) {
      return null;
    }
    final myId = appData.read(kKeyUserId);
    final reactors = {
      for (final m in cList)
        if (m.messageType == 'reaction' &&
            m.replyTo?.id == data.id &&
            m.sender?.id != myId)
          m.sender?.id,
    };
    return groupSealStatus(
      opened: data.seenByOthers && _readReceiptsEnabled,
      reacted: reactors.length,
      others: _otherMemberCount(),
    );
  }

  /// How many members besides me, from the group details fetched on open;
  /// 0 until they arrive (the stream replays the last group looked at, so
  /// only this group's own details count).
  int _otherMemberCount() {
    final data = groupDetailsRx.getGroupDetailsStream.valueOrNull;
    final group = data is GroupDetailsResponse ? data.data?.group : null;
    if (group?.id != widget.roomId) return 0;
    final myId = appData.read(kKeyUserId);
    return (group?.members ?? const []).where((m) => m.user?.id != myId).length;
  }

  /// Builds the bubble for [data]: ours on the right, others' on the left,
  /// with the full reaction / reply / menu wiring. Inside a cluster the
  /// reply quote is dropped ([inCluster]): the frame already shows which
  /// media the reaction answers.
  /// [closeToNext] draws it close to the next message, as part of a run
  /// from one member; [startsRun] says it opens such a run (and so names
  /// its sender).
  Widget _buildBubble(
    Message data, {
    bool inCluster = false,
    bool closeToNext = false,
    bool startsRun = true,
  }) {
    final isMine = data.sender?.id == appData.read(kKeyUserId);
    if (!isMine) {
      // Seal-integrity signal for received media (group);
      // deduped by message id inside the tracker.
      trackMediaReceivedSealState(
        messageId: data.id,
        mediaType: data.mediaType,
        messageType: data.messageType,
        sealed: isMediaSealed(data.isBlurred),
        scope: 'group',
        file: data.file,
      );
    }
    final seal = isMine ? _sealStatusOf(data) : null;
    return isMine
        ? SenderMessageWidget(
          key: _messageKeys.putIfAbsent(data.id ?? 0, () => GlobalKey()),
          message: data.text ?? "",
          time: clockTime(
            context,
            data.sentAtUtc,
            fallback: data.createdAt ?? "",
          ),
          file: data.file ?? "",
          mediaType: data.mediaType,
          messageType: data.messageType,
          watchTogether: WatchTogetherPair.forReaction(
            original: data.replyTo,
            messageType: data.messageType,
            reactionFile: data.file,
            reactionId: data.id,
            mediaOffsetMs: data.mediaOffsetMs,
            oneTime: data.isOneTime,
            isLocal: data.isLocal == true,
            mine: true,
            isGroup: true,
          ),
          messageId: data.id ?? 0,
          isEdited: data.isEdited == true,
          isForwarded: data.isForwarded == true,
          closeToNext: closeToNext,
          onLongPress: (position) {
            _showMessageMenu(context, position, data, isMine: true);
          },
          isLocal: data.isLocal == true,
          localPath: data.localPath,
          uploadProgress: data.uploadProgress,
          isBlur: data.isBlurred,
          // Reaction dot greens once ANY recipient watched
          // it; text double-check shows only once ALL other
          // members have read it.
          isSeen:
              data.messageType == 'reaction'
                  ? data.seenByOthers
                  : data.seenByAll,
          isDelivered: data.deliveredToAll,
          oneTimeLabel: _ownOneTimeLabel(data),
          sealStep: seal?.step,
          sealLabel: seal?.label,
          readReceiptsEnabled: _readReceiptsEnabled,
          isHighlighted: _highlightedMessageId == data.id,
          onReply: () => _replyToMessage(data),
          replyTo: inCluster ? null : data.replyTo,
          onTapReply: _jumpToMessage,
        )
        : ReceiverMessageWidget(
          key: _messageKeys.putIfAbsent(data.id ?? 0, () => GlobalKey()),
          message: data.text ?? "",
          avatar: data.sender?.avatar ?? "",
          firstName: data.sender?.firstName,
          lastName: data.sender?.lastName,
          time: clockTime(
            context,
            data.sentAtUtc,
            fallback: data.createdAt ?? "",
          ),
          file: data.file,
          fileType: data.mediaType,
          messageType: data.messageType,
          watchTogether: WatchTogetherPair.forReaction(
            original: data.replyTo,
            messageType: data.messageType,
            reactionFile: data.file,
            reactionId: data.id,
            mediaOffsetMs: data.mediaOffsetMs,
            oneTime: data.isOneTime,
            isLocal: data.isLocal == true,
            mine: false,
            sealed: isMediaSealed(data.isBlurred),
            reactorName: data.sender?.firstName,
            isGroup: true,
          ),
          // Seal media tolerating both the REST bool and
          // realtime int forms of is_blurred.
          isBlurred: isMediaSealed(data.isBlurred),
          messageId: data.id,
          isHighlighted: _highlightedMessageId == data.id,
          isGroup: true,
          groupId: widget.roomId,
          onReactionSend: (tempId, file) {
            final localMessage = Message(
              id: tempId,
              senderId: appData.read(kKeyUserId),
              groupId: widget.roomId,
              text: "",
              file: file.path,
              localPath: file.path,
              mediaType: "video",
              messageType: "reaction",
              isLocal: true,
              createdAt: "Just now",
              sender: Sender(id: appData.read(kKeyUserId), firstName: "Me"),
              // Names the original so the reaction joins its
              // cluster right away (see buildGroupThreadRows).
              replyTo: ReplyTo(id: data.id, senderId: data.senderId),
              // A reaction to a one-timer is one too: my own shows as a
              // label, as the server's copy will, never as a player.
              isOneTime: data.isOneTime,
            );
            setState(() {
              cList.insert(0, localMessage);
            });
          },
          onReactionProgress: (tempId, progress) {
            setState(() {
              final index = cList.indexWhere((msg) => msg.id == tempId);
              if (index != -1) {
                cList[index] = cList[index].copyWith(uploadProgress: progress);
              }
            });
          },
          onReactionSuccess: (tempId, success, serverId) {
            if (success) {
              setState(() {
                final index = cList.indexWhere((msg) => msg.id == tempId);
                if (index != -1) {
                  // Adopt the real id now: the re-sync
                  // below returns this reaction with
                  // its server id, and the merge
                  // dedupes by id. Left on the temp
                  // id it showed twice until the
                  // send echo reconciled it.
                  cList[index] = cList[index].copyWith(
                    id: serverId ?? tempId,
                    isLocal: false,
                  );
                }
              });
              // React-to-unlock (Feature 6): the
              // server withholds other members'
              // reactions until we react. Ours just
              // landed, so re-sync the thread: the
              // waiting reactions arrive and the
              // original flips to viewerHasReacted,
              // letting later live ones through.
              // Without this it took a manual
              // refresh to see them.
              final oi = cList.indexWhere((msg) => msg.id == data.id);
              if (oi != -1 && !cList[oi].viewerHasReacted) {
                getGroupInboxRx.getGroupInboxMessage(
                  id: widget.roomId,
                  limit: _pageSize,
                );
              }
            } else {
              setState(() {
                cList.removeWhere((msg) => msg.id == tempId);
              });
            }
          },
          // userId: widget.id,
          onUnblur: () {
            setState(() {
              final messageIndex = cList.indexWhere(
                (item) => item.id == data.id,
              );
              if (messageIndex != -1) {
                cList[messageIndex].isBlurred = 0;
              }
            });
          },
          onReply: () => _replyToMessage(data),
          isEdited: data.isEdited == true,
          isForwarded: data.isForwarded == true,
          closeToNext: closeToNext,
          startsRun: startsRun,
          inCluster: inCluster,
          onLongPress: (position) {
            _showMessageMenu(context, position, data, isMine: false);
          },
          replyTo: inCluster ? null : data.replyTo,
          onTapReply: _jumpToMessage,
          oneTime: data.isOneTime,
          oneTimeErased: data.oneTimeErased,
          oneTimeTrace: groupOneTimeTrace(
            data.mediaType,
            data.oneTimeReacted,
            data.oneTimeRecipients,
          ),
          // Watched to the end: over for this member, so it leaves their chat
          // now. The others still have it until they watched it too.
          onOneTimeFinished:
              () => setState(() => cList.removeWhere((m) => m.id == data.id)),
        );
  }

  /// What the sender's own one-time bubble says instead of showing it: the
  /// trace once erased, a screenshot report, or what it is. Null for ordinary
  /// messages.
  String? _ownOneTimeLabel(Message data) {
    if (!data.isOneTime) return null;
    if (data.oneTimeErased) {
      return groupOneTimeTrace(
        data.mediaType,
        data.oneTimeReacted,
        data.oneTimeRecipients,
      );
    }
    if (data.oneTimeScreenshot) return 'Screenshot attempt';
    if (data.messageType == 'reaction') return 'One-time reaction';
    final recipients = data.oneTimeRecipients ?? 0;
    // Counts up live as members open it (the server's one-time signal
    // reloads the chat on each first opening).
    return recipients > 0
        ? '${oneTimeLabel(data.mediaType)} · opened by '
            '${data.oneTimeOpened ?? 0} of $recipients'
        : oneTimeLabel(data.mediaType);
  }

  /// Fetches the newest page again, so the thread follows the server.
  void _reloadThread() =>
      getGroupInboxRx.getGroupInboxMessage(id: widget.roomId, limit: _pageSize);

  /// Builds the group conversation screen: an app bar that opens group
  /// details, a stream-driven message list, the reply banner, the composer
  /// and a scroll-to-bottom button.
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: GestureDetector(
          onTap: () {
            groupDetailsRx
                .getGroupDetails(id: widget.roomId)
                .waitingForSuccess()
                .then((success) {
                  if (success) {
                    NavigationService.navigateToWithArgs(
                      Routes.groupDetailsRoute,
                      {'id': widget.roomId},
                    );
                  }
                });
          },
          // The member names under the title come from the group details,
          // fetched once on open. Until they arrive, or if that fails, the
          // title shows the name alone.
          child: StreamBuilder(
            stream: groupDetailsRx.getGroupDetailsStream,
            builder: (context, snapshot) {
              final data = snapshot.data;
              final group =
                  data is GroupDetailsResponse ? data.data?.group : null;
              // Someone typing replaces the member names, as in WhatsApp.
              return ListenableBuilder(
                listenable: _typers,
                builder:
                    (context, _) => ChatAppBarTitle(
                      name: widget.name,
                      imageUrl: widget.groupImage,
                      isGroup: true,
                      // The shared stream replays the last group looked at,
                      // so only this group's own details count.
                      subtitle:
                          _typers.line() ??
                          (group?.id == widget.roomId
                              ? groupMemberLine(
                                (group?.members ?? const []).map(
                                  (m) => (
                                    id: m.user?.id,
                                    firstName: m.user?.firstName,
                                  ),
                                ),
                                myId: appData.read(kKeyUserId),
                              )
                              : null),
                    ),
              );
            },
          ),
        ),
        centerTitle: true,
      ),
      body: StreamBuilder(
        stream: getGroupInboxRx.getGroupInboxStream,
        builder: (context, asyncSnapshot) {
          final GroupInboxResponse? loaded = asyncSnapshot.data;
          if (asyncSnapshot.connectionState == ConnectionState.waiting ||
              (loaded?.data == null && !asyncSnapshot.hasError)) {
            // Nothing remembered of this group yet (see ThreadMemory.open).
            return const MessageThreadSkeleton();
          } else if (asyncSnapshot.hasData) {
            GroupInboxResponse response = asyncSnapshot.data;
            // Re-sync from each NEW server response (not just the first one).
            // On re-entry the shared stream replays the stale previous
            // response before the fresh fetch lands; folding in every new
            // response — keeping in-flight optimistic entries — means the
            // screen ends on the fresh thread instead of locking onto stale
            // data and dropping messages sent in between. Same response
            // object (a plain rebuild) is skipped so realtime/optimistic
            // entries added via setState aren't clobbered.
            if (!identical(response, _lastAppliedResponse) &&
                response.data?.messages != null) {
              final current = _withoutRemembered();
              _lastAppliedResponse = response;
              _markUnreadStartOnce = true;
              _maybeOpenAtMessage();
              // Cursor mode returns messages newest-first; full-thread mode
              // (and ancient backends) return oldest-first and must be
              // reversed. The backend sends has_more in BOTH modes, so detect
              // cursor by the absence of the full-thread `per_page` key — see
              // isCursorGroupResponse. Using has_more here mis-classified the
              // full-thread response as cursor and showed it un-reversed,
              // pushing a just-sent message off the top (it "vanished" until
              // you left and re-entered).
              final isCursor = isCursorGroupResponse(response.data!.pagination);
              final ordered =
                  isCursor
                      ? List<Message>.from(response.data!.messages!)
                      : List<Message>.from(response.data!.messages!.reversed);
              cList = mergeGroupThread(current, ordered);
              _oldestLoadedId = cList.isNotEmpty ? cList.last.id : null;
              _hasMoreOlder = response.data!.pagination?.hasMore ?? false;
              _isAdmin = response.data!.isAdmin ?? false;
              // A small first page may not fill the screen — top up so
              // scroll-to-load still works.
              _maybeFillViewport();
            }
            // Fold reactions under their originals (one cluster per media).
            final rows = buildGroupThreadRows(cList);
            return InkWell(
              focusColor: Colors.transparent,
              highlightColor: Colors.transparent,
              splashColor: Colors.transparent,

              onTap: () {
                FocusScope.of(context).unfocus();
              },
              child: SafeArea(
                child: Column(
                  children: [
                    Expanded(
                      child: ListView.builder(
                        controller: _scrollController,
                        reverse: true,
                        padding: EdgeInsets.symmetric(horizontal: 16.w),
                        shrinkWrap: true,
                        primary: false,
                        physics: BouncingScrollPhysics(),
                        // One extra trailing slot (top of the reversed list)
                        // for the "loading older messages" spinner.
                        itemCount: rows.length + (_loadingOlder ? 1 : 0),
                        itemBuilder:
                            (context, index) => _withUnreadLine(
                              index,
                              Builder(
                                builder: (context) {
                                  if (index >= rows.length) {
                                    return Padding(
                                      padding: EdgeInsets.symmetric(
                                        vertical: 12.h,
                                      ),
                                      child: Center(
                                        child: SizedBox(
                                          height: 20.h,
                                          width: 20.h,
                                          child:
                                              const CircularProgressIndicator(
                                                strokeWidth: 2,
                                              ),
                                        ),
                                      ),
                                    );
                                  }
                                  final row = rows[index];
                                  final data = row.message;
                                  // React-to-unlock (Feature 6): others' reactions to
                                  // this original are hidden until the viewer reacts.
                                  // The sealed media itself is the "Open and react"
                                  // trigger (unchanged patent path); we only append a
                                  // strip explaining the gate + the waiting count.
                                  final reactionsLocked =
                                      data.sender?.id !=
                                          appData.read(kKeyUserId) &&
                                      !data.viewerHasReacted &&
                                      data.reactionsWaiting > 0;
                                  // A pill names each new day; the row before this
                                  // one sits one slot further up the reversed list.
                                  Widget dated(Widget bubble) => withDayPill(
                                    bubble,
                                    current: data.sentAtUtc,
                                    older:
                                        index + 1 < rows.length
                                            ? rows[index + 1].message.sentAtUtc
                                            : null,
                                    under: _unreadLine(data.id),
                                  );
                                  if (row.reactions.isEmpty &&
                                      !reactionsLocked) {
                                    // A plain message followed by another from the
                                    // same member on the same day sits close to it
                                    // (the next row is one slot down the reversed
                                    // list). A framed cluster never joins a run.
                                    final newer =
                                        index > 0
                                            ? rows[index - 1].message
                                            : null;
                                    // The row before it, when that is a plain
                                    // message too: the same member there means this
                                    // one carries on a run and needs no name.
                                    final older =
                                        index + 1 < rows.length &&
                                                rows[index + 1]
                                                    .reactions
                                                    .isEmpty
                                            ? rows[index + 1].message
                                            : null;
                                    return dated(
                                      _buildBubble(
                                        data,
                                        startsRun:
                                            !closesRun(
                                              senderId: older?.sender?.id,
                                              sentAt: older?.sentAtUtc,
                                              newerSenderId: data.sender?.id,
                                              newerSentAt: data.sentAtUtc,
                                            ),
                                        closeToNext: closesRun(
                                          senderId: data.sender?.id,
                                          sentAt: data.sentAtUtc,
                                          newerSenderId: newer?.sender?.id,
                                          newerSentAt: newer?.sentAtUtc,
                                        ),
                                      ),
                                    );
                                  }
                                  // A media with reactions (or reactions waiting)
                                  // renders as one framed cluster: the original on
                                  // top, its reactions indented beneath.
                                  return dated(
                                    GroupReactionCluster(
                                      original: _buildBubble(data),
                                      reactions: [
                                        for (final r in row.reactions)
                                          _buildBubble(r, inCluster: true),
                                      ],
                                      footer:
                                          reactionsLocked
                                              ? ReactionsWaitingStrip(
                                                waiting: data.reactionsWaiting,
                                                mediaType: data.mediaType,
                                              )
                                              : null,
                                    ),
                                  );
                                },
                              ),
                            ),
                      ),
                    ),

                    // SendMessageWidget(
                    //   messageController: _messageController,
                    //   id: widget.roomId,
                    //   // file: selectedImage.value,
                    //   // image: selectedImage,
                    //   type: 'image',
                    //   onTapMedia: () {
                    //     // pickImage();
                    //   },
                    //   isGroup: true,
                    //   // image: ValueNotifier<List<AssetEntity>>([]),
                    // ),
                    if (_replyMessage != null || _replyImage != null)
                      ChatReplyBanner(
                        chatName: widget.name,
                        replyMessage: _replyMessage,
                        replyImage: _replyImage,
                        replyMediaType: _replyMediaType,
                        onClose: () {
                          setState(() {
                            _replyMessage = null;
                            _replyImage = null;
                            _replyMediaType = null;
                            _replyToId = null;
                            _replyToData = null;
                          });
                        },
                      ),

                    if (_editingMessage != null)
                      MessageEditBar(
                        initialText: _editingMessage!.text ?? "",
                        onCancel: _cancelEditing,
                        onSubmit: _submitEdit,
                      ),

                    if (_editingMessage == null)
                      SendMessageWidget(
                        messageController: _messageController,
                        id: widget.roomId,
                        file: selectedImage.value,
                        image: selectedImage,
                        mediaType: selectedMediaType,
                        replyToId: _replyToId,
                        type: 'image',
                        onTapMedia: () {
                          showMediaPicker(context);
                        },
                        onTapCamera: () => openCamera(context),
                        isGroup: true,
                        oneTime: oneTimeChoice,
                        onSend: (text, file, mediaType, tempId) {
                          final localMessage = Message(
                            isOneTime: file != null && oneTimeArmed.value,
                            id: tempId,
                            senderId: appData.read(kKeyUserId),
                            groupId: widget.roomId,
                            text: text,
                            file: file?.path,
                            localPath: file?.path,
                            mediaType: mediaType,
                            isLocal: true,
                            createdAt: "Just now",
                            sender: Sender(
                              id: appData.read(kKeyUserId),
                              firstName: "Me",
                            ),
                            replyTo: _replyToData,
                          );
                          setState(() {
                            cList.insert(0, localMessage);
                            _replyMessage = null;
                            _replyImage = null;
                            _replyToId = null;
                            _replyToData = null;
                          });
                        },
                        onProgress: (tempId, progress) {
                          setState(() {
                            final index = cList.indexWhere(
                              (msg) => msg.id == tempId,
                            );
                            if (index != -1) {
                              cList[index] = cList[index].copyWith(
                                uploadProgress: progress,
                              );
                            }
                          });
                        },
                        onSuccess: (tempId, success) {
                          if (success) {
                            setState(() {
                              final index = cList.indexWhere(
                                (msg) => msg.id == tempId,
                              );
                              if (index != -1) {
                                // Read in the same microtask the send
                                // completed in, so a later send cannot
                                // have overwritten it yet.
                                cList[index] = confirmSentMessage(
                                  cList[index],
                                  serverId: sendGroupMessageRx.lastCreatedId,
                                  nowUtc: DateTime.now().toUtc(),
                                );
                              }
                            });
                          } else {
                            // The send reported failure, but the backend may have
                            // persisted the message anyway (row saved before its
                            // best-effort broadcast/push). Removing the optimistic
                            // bubble alone made a saved message "vanish" until the
                            // user re-opened the thread, so re-sync from the server:
                            // a saved message reappears immediately, a genuinely
                            // failed one stays gone.
                            setState(() {
                              cList.removeWhere((msg) => msg.id == tempId);
                            });
                            getGroupInboxRx.getGroupInboxMessage(
                              id: widget.roomId,
                              limit: _pageSize,
                            );
                          }
                        },
                      ),
                  ],
                ),
              ),
            );
          } else if (asyncSnapshot.hasError) {
            // A failed load previously showed a blank screen; surface a
            // message and a retry that re-fetches the conversation.
            return LoadErrorRetry(
              message: "Couldn't load this conversation.",
              onRetry:
                  () => getGroupInboxRx.getGroupInboxMessage(id: widget.roomId),
            );
          } else {
            return SizedBox.shrink();
          }
        },
      ),
      floatingActionButton:
          _newReactionOriginalId != null
              ? _newReactionPill(_newReactionOriginalId!)
              : _showScrollToBottom
              ? ScrollToBottomButton(onPressed: _scrollToBottom)
              : null,
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
    );
  }
}

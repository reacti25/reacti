import 'package:reacti_app/features/chat/presentation/widget/emoji_reactions.dart';
import 'package:reacti_app/features/chat/presentation/widget/unread_divider.dart';
import 'package:reacti_app/features/chat/data/presence_api.dart';
import 'package:reacti_app/features/chat/presentation/widget/peer_presence.dart';
import 'dart:async';
import 'dart:convert';

import 'package:reacti_app/constants/text_font_style.dart';
import 'package:reacti_app/features/chat/data/chat_realtime_service.dart';
import 'package:reacti_app/features/chat/data/inbox_seen_api.dart';
import 'package:reacti_app/features/chat/presentation/widget/sender_message_widget.dart';
import 'package:reacti_app/theme/app_theme.dart';
import 'package:reacti_app/helpers/all_routes.dart';
import 'package:reacti_app/helpers/feedback_service.dart';
import 'package:reacti_app/helpers/notification_route.dart';
import 'package:reacti_app/helpers/notification_services.dart';
import 'package:reacti_app/helpers/loading_helper.dart';
import 'package:reacti_app/helpers/media_prefetch.dart';
import 'package:reacti_app/helpers/navigation_service.dart';
import 'package:reacti_app/helpers/toast.dart';
import 'package:reacti_app/networks/api_access.dart';
import 'package:reacti_app/common_widget/inbox_custom_network_image.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../analytics/media_seal_analytics.dart';
import '../../../analytics/message_delivery_analytics.dart';
import '../../../constants/app_constants.dart';
import '../../../common_widget/confirm_dialog.dart';
import '../../../common_widget/load_error_retry.dart';
import '../../../helpers/di.dart';
import '../../../helpers/video_controller_cache.dart';
import '../../../networks/auth_token_store.dart';
import '../logic/edit_window.dart';
import '../logic/message_reconciler.dart';
import '../logic/video_send_compressor.dart';
import '../model/inbox_response.dart';
import '../../profile/presentation/friend_profile_screen.dart';
import 'forward_picker_screen.dart';
import 'media_picker_mixin.dart';
import 'media_seal.dart';
import 'watch_together_screen.dart';
import 'widget/chat_app_bar_title.dart';
import 'widget/chat_bubble_layout.dart';
import 'widget/day_pill.dart';
import 'widget/message_thread_skeleton.dart';
import 'widget/chat_reply_banner.dart';
import 'widget/delete_choice_sheet.dart';
import 'widget/inbox_blocked_notice.dart';
import 'widget/message_action_menu.dart';
import 'widget/message_details_sheet.dart';
import 'widget/message_edit_bar.dart';
import 'widget/one_time_notice.dart';
import 'widget/receiver_message_widget.dart';
import 'widget/scroll_to_bottom_button.dart';
import 'widget/sealed_status_tracker.dart';
import 'widget/send_message_widget.dart';
import 'widget/unblock_button.dart';
import 'package:reacti_app/features/tour/first_run_tour.dart';

/// Full-screen one-to-one conversation view.
///
/// Shows the message thread for a single peer, the composer
/// ([SendMessageWidget]) and block/report controls. Subscribes to the
/// room's Pusher channel so incoming messages append in realtime, reconciles
/// optimistic local messages with their server-confirmed counterparts, and
/// supports swipe-to-reply, reply jumps and message deletion. Opened by
/// [ChatScreen] for non-group conversations.
class InboxScreen extends StatefulWidget {
  /// Identifier of the peer user this conversation is with.
  final int id;

  /// Identifier of the chat room, used to subscribe to the realtime channel.
  final int roomId;

  /// Display name of the peer, shown in the app bar.
  final String name;

  /// Avatar image URL of the peer.
  final String image;

  /// How many messages were unread when opened, for the "N unread
  /// messages" line (from the chats list; 0 shows none).
  final int unreadOnOpen;

  /// The message a tapped notification points at; the chat scrolls to it.
  final int? openAtMessageId;

  /// Creates the one-to-one inbox screen.
  const InboxScreen({
    super.key,
    required this.id,
    required this.roomId,
    required this.name,
    required this.image,
    this.unreadOnOpen = 0,
    this.openAtMessageId,
  });

  /// Creates the mutable state managing the thread and realtime connection.
  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

/// State for [InboxScreen]; owns the message list, the Pusher connection,
/// media selection and the reply/highlight state.
class _InboxScreenState extends State<InboxScreen>
    with MediaPickerMixin<InboxScreen> {
  /// Controller backing the composer's text field.
  final _messageController = TextEditingController();

  /// The friend's online / last seen / typing line under their name.
  final _peer = PeerPresence();

  /// Tells the friend we are typing, at most every few seconds.
  late final _typingSignal = TypingSignal(
    () => PresenceApi.typing(userId: widget.id),
  );

  /// Forwards composer edits to [_typingSignal].
  void _onComposerChanged() => _typingSignal.changed(_messageController.text);

  /// Scroll controller for the (reversed) message list.
  final _scrollController = ScrollController();

  /// Owns the Pusher realtime connection for this screen.
  ///
  /// Built via [chatRealtimeServiceFactory] so tests can inject a fake; in
  /// production the factory returns a real [ChatRealtimeService].
  final ChatRealtimeService _realtime = chatRealtimeServiceFactory();

  /// The current user's access token, used to authorize the private channel.
  late final String userToken;

  /// Local, mutable copy of the conversation messages, newest-first.
  List<Chat> cList = [];

  /// Whether the local user keeps read receipts on (default on). Read from
  /// GetStorage so "seen" rendering can be gated synchronously; reciprocal —
  /// when off, we don't render the peer's seen state.
  bool get _readReceiptsEnabled {
    final v = appData.read(kKeyReadReceipts);
    return v is bool ? v : true;
  }

  // MediaPickerMixin hooks: 1:1 sends target the peer id and aren't a group.
  @override
  int get mediaConversationId => widget.id;

  @override
  bool get isGroupConversation => false;

  @override
  int insertOptimisticMedia(XFile file, String mediaType, String caption) {
    final tempId = nextOptimisticId();
    final localMessage = Chat(
      id: tempId,
      senderId: appData.read(kKeyUserId),
      receiverId: widget.id,
      text: caption,
      file: file.path,
      localPath: file.path,
      mediaType: mediaType,
      // The batch send clears the switch only after these are inserted.
      oneTime: oneTimeArmed.value,
      isLocal: true,
      humanizeDate: "Just now",
      sender: Receiver(id: appData.read(kKeyUserId), firstName: "Me"),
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
      _markSendFailed(tempId);
    }
  }

  /// Marks the optimistic message [tempId] as not sent, and re-syncs.
  ///
  /// The bubble stays, with "Not sent. Tap to retry." under it. It used to be
  /// removed, and the typed text or picked photo was already cleared, so
  /// nothing was left to try again.
  ///
  /// The re-sync is for the send that reports failure although the backend
  /// saved the message (it saves the row before its best-effort broadcast and
  /// push, and can still return an error afterwards): [mergeInboxThread] then
  /// drops the failed bubble in favour of the saved copy, so the message
  /// neither vanishes nor gets sent twice.
  void _markSendFailed(int tempId) {
    setState(() {
      final i = cList.indexWhere((c) => c.id == tempId);
      if (i != -1) {
        cList[i] = cList[i].copyWith(sendFailed: true)..uploadProgress = null;
      }
    });
    // The bubble changes on its own, which a screen reader does not notice:
    // say it, on both platforms (a live region only reaches Android).
    SemanticsService.sendAnnouncement(
      View.of(context),
      'Message not sent',
      Directionality.of(context),
    );
    getInboxMessageRx.getInboxMessage(id: widget.id);
  }

  /// What a send of the optimistic message [tempId] led to: on [success] the
  /// bubble becomes the saved message, otherwise it is marked not sent.
  void _onSendFinished(int tempId, bool success) {
    if (!success) return _markSendFailed(tempId);
    setState(() {
      final index = cList.indexWhere((chat) => chat.id == tempId);
      if (index != -1) {
        // Read in the same microtask the send completed in, so a later
        // send cannot have overwritten it yet.
        cList[index] = confirmSentChat(
          cList[index],
          serverId: sendMessageRx.lastCreatedId,
          nowUtc: DateTime.now().toUtc(),
        );
      }
    });
  }

  /// Sends the not-sent message [failed] again, in the same bubble.
  ///
  /// Normal messages only (text, photo, video). A reaction never comes this
  /// way: its upload has its own retry queue.
  Future<void> _retrySend(Chat failed) async {
    final tempId = failed.id!;
    setState(() {
      final i = cList.indexWhere((c) => c.id == tempId);
      if (i != -1) cList[i] = cList[i].copyWith(sendFailed: false);
    });
    final path = failed.localPath;
    final file = await prepareMediaForSend(
      path == null ? null : XFile(path),
      failed.mediaType ?? 'text',
    );
    final success = await sendMessageRx.sendMessage(
      id: widget.id,
      message: failed.text ?? '',
      file: file,
      type: 'normal',
      replyToId: failed.replyTo?.id,
      oneTime: failed.oneTime == true,
    );
    if (!mounted) return;
    _onSendFinished(tempId, success);
    if (success) getAllChatRx.getAllChat();
  }

  /// The line under a message that was not sent; a tap sends it again.
  Widget _buildNotSent(Chat failed) {
    final red = context.reacti.error;
    return InkWell(
      key: Key('not-sent-${failed.id}'),
      onTap: () => _retrySend(failed),
      child: Padding(
        padding: EdgeInsets.only(right: 12.w, bottom: 8.h, top: 2.h),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          spacing: 4.w,
          children: [
            Icon(Icons.error_outline_rounded, size: 14.sp, color: red),
            Text(
              'Not sent. Tap to retry.',
              style: TextStyle(fontSize: 12.sp, color: red),
            ),
          ],
        ),
      ),
    );
  }

  /// Drops the messages with these [ids] from the thread (nulls are ignored).
  ///
  /// Used when messages stop existing for both people: a one-time exchange
  /// was erased, or the peer deleted a message for everyone.
  void _removeMessages(Set<Object?> ids) {
    _removedIds.addAll(ids.whereType<int>());
    if (!mounted) return;
    setState(() => cList.removeWhere((c) => ids.contains(c.id)));
  }

  /// Marks our own one-time message [id] as screenshotted by the peer, so its
  /// tile says so (the live `OneTimeScreenshotEvent`).
  void _markScreenshotTaken(Object? id) =>
      _patchMessage(id, (c) => c.copyWith(oneTimeScreenshot: true));

  /// Turns one-time media [id] into its trace: the exchange was erased (the
  /// live `MessageDeletedEvent` with `one_time_erased`, or the sender
  /// finished watching the reaction here).
  void _markErased(Object? id) {
    if (id is int) _erasedIds.add(id);
    _patchMessage(id, (c) => c.copyWith(oneTimeErased: true));
  }

  /// Replaces message [id] in the thread with [change] applied to it.
  void _patchMessage(Object? id, Chat Function(Chat) change) {
    final i = cList.indexWhere((c) => c.id == id);
    if (i == -1 || !mounted) return;
    setState(() => cList[i] = change(cList[i]));
  }

  /// Ids marked erased by [_markErased] while this chat has been open; like
  /// [_removedIds], a late conversation response must not undo them.
  final Set<int> _erasedIds = {};

  /// Ids removed by [_removeMessages] while this chat has been open.
  ///
  /// A conversation response that was fetched just before a removal can land
  /// just after it, and would put the erased bubbles back (the device lab hit
  /// exactly this). Every response is filtered against this set.
  final Set<int> _removedIds = {};

  /// The tile text for the user's own one-time message, or null when [data]
  /// is an ordinary message.
  ///
  /// The sender never sees a one-timer again, so their bubble is a tile:
  /// what was sent, then "Opened" once the peer has opened it, or "Screenshot
  /// attempt" if the peer's iPhone tried to take one (it comes out blank). Their own one-time reaction
  /// (recorded while watching the peer's one-timer) is a tile too.
  String? _ownOneTimeLabel(Chat data) {
    if (data.oneTime != true) return null;
    if (data.oneTimeErased == true) {
      return oneTimeTrace(data.mediaType, opened: data.isSeen);
    }
    if (data.oneTimeScreenshot == true) return 'Screenshot attempt';
    if (data.messageType == 'reaction') return 'One-time reaction';
    return data.isSeen ? 'Opened' : oneTimeLabel(data.mediaType);
  }

  /// Where our own sent [data] media stands for the peer (see
  /// [SealedStatusTracker]), or null when it gets no tracker: text,
  /// reactions, and media still uploading.
  ///
  /// "Opened" is the message's viewed flag, which the live read event keeps
  /// current, shown only while our read receipts are on (they are
  /// reciprocal). "Reaction back" is a reaction in the thread replying to it.
  SealStep? _sealStepOf(Chat data) {
    if ((data.file ?? '').isEmpty ||
        data.messageType == 'reaction' ||
        data.isLocal == true) {
      return null;
    }
    return sealStepFor(
      opened: data.isSeen && _readReceiptsEnabled,
      reacted: cList.any(
        (m) => m.messageType == 'reaction' && m.replyTo?.id == data.id,
      ),
    );
  }

  /// Updates our own sent messages when the peer's read event arrives.
  ///
  /// Room-level part (always): mark our sent messages "read" so text shows the
  /// double-check. Per-message part: green ONLY the reaction the peer actually
  /// viewed ([viewedMessageId]) — a room-level read must NOT blanket-green every
  /// reaction (that caused reactions to turn green just from opening the chat).
  /// Never touches received messages or the mark-viewed/reaction-capture path.
  void _handleMessagesSeen(int? viewedMessageId) {
    final myId = appData.read(kKeyUserId);
    var changed = false;
    for (final m in cList) {
      if (m.senderId != myId) continue;
      if (m.status != 'read') {
        m.status = 'read';
        changed = true;
      }
      if (viewedMessageId != null && m.id == viewedMessageId && !m.isSeen) {
        m.isViewed = true;
        changed = true;
      }
    }
    if (changed && mounted) setState(() {});
  }

  /// Moves our own sent messages to "delivered" when the friend's phone has
  /// them. Never moves a read message back.
  void _handleMessagesDelivered() {
    final myId = appData.read(kKeyUserId);
    var changed = false;
    for (final m in cList) {
      if (m.senderId == myId && m.status == 'sent') {
        m.status = 'delivered';
        changed = true;
      }
    }
    if (changed && mounted) setState(() {});
  }

  /// The last server response already folded into [cList]. Tracked so we
  /// re-sync only when a genuinely new response arrives (not on every
  /// rebuild), letting a re-entered screen adopt the fresh fetch instead of
  /// the stale value the shared stream replays first.
  InboxResponse? _lastAppliedResponse;

  /// Cursor lazy-load: how many messages a page holds (newest page on open,
  /// then older pages as the user scrolls up).
  static const int _pageSize = 20;

  /// id of the oldest message currently loaded — the cursor for the next older
  /// page. Null until the first page lands.
  int? _oldestLoadedId;

  /// Whether older messages remain (from the server's `has_more`). Stops the
  /// scroll-to-load once the start of the thread is reached.
  bool _hasMoreOlder = true;

  /// Guards against firing more than one older-page fetch at a time.
  bool _loadingOlder = false;

  /// Whether the scroll-to-bottom button should be shown.
  bool _showScrollToBottom = false;

  /// Per-message [GlobalKey]s used to scroll a message into view on a reply
  /// jump.
  final Map<int, GlobalKey> _messageKeys = {};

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

  /// The message currently being edited, or null when not in edit mode.
  /// While set, the composer is replaced by the [MessageEditBar].
  Chat? _editingMessage;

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

  /// Reads the auth token, opens the Pusher connection, loads the
  /// conversation and attaches the scroll listener.
  ///
  /// The composer listens to its own text field, so typing does not rebuild
  /// this screen.
  @override
  void initState() {
    super.initState();
    setOpenChat('single:${widget.roomId}');

    userToken = AuthTokenStore.instance.token ?? '';
    connect();
    _peer.watch(widget.id);
    _messageController.addListener(_onComposerChanged);

    // What the chat list counts as unread, or the message a notification
    // points at, is newer than the remembered page: the unread line and the
    // jump are placed once, on the first page shown, so show the skeleton.
    if (widget.unreadOnOpen > 0 || widget.openAtMessageId != null) {
      getInboxMessageRx.forget(widget.id);
    }
    _remembered = getInboxMessageRx.open(widget.id);
    // Cursor lazy-load: fetch only the newest page on open; older pages load as
    // the user scrolls up (see _loadOlder). Falls back to the full thread on an
    // older backend that ignores `limit`.
    getInboxMessageRx.getInboxMessage(id: widget.id, limit: _pageSize);

    _scrollController.addListener(_scrollListener);
  }

  /// The page shown from memory while the fresh one loads, if any.
  InboxResponse? _remembered;

  /// The list a new server answer is merged into.
  ///
  /// While the screen still shows the remembered page, that page is only a
  /// stand-in: whatever the server no longer has of it (an erased one-time
  /// exchange, a deleted message) must go, even the newest message, which
  /// [mergeInboxThread] would otherwise keep as "arrived during the fetch".
  List<Chat> _withoutRemembered() {
    final remembered = _remembered;
    if (remembered == null || !identical(_lastAppliedResponse, remembered)) {
      return cList;
    }
    final ids = {for (final c in remembered.data?.chat ?? const <Chat>[]) c.id};
    return [
      for (final c in cList)
        if (!ids.contains(c.id)) c,
    ];
  }

  /// Scrolls to [InboxScreen.openAtMessageId] once, after the first load.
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
    final saved = await saveEmoji(type: 'single', messageId: id, emoji: emoji);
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
    final mine = m.sender?.id == appData.read(kKeyUserId);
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
        fromOthers: (c) => c.sender?.id != appData.read(kKeyUserId),
        idOf: (c) => c.id,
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

    final response = await getInboxMessageRx.fetchOlder(
      id: widget.id,
      before: cursor,
      limit: _pageSize,
    );

    if (!mounted) {
      return;
    }
    setState(() {
      _loadingOlder = false;
      final older = response?.data?.chat;
      if (older == null || older.isEmpty) {
        _hasMoreOlder = response?.data?.pagination?.hasMore ?? false;
        return;
      }
      // Older page is newest-first; append at the end (older) and dedup.
      cList = appendOlderInboxThread(cList, List<Chat>.from(older));
      _oldestLoadedId = cList.isNotEmpty ? cList.last.id : cursor;
      _hasMoreOlder = response?.data?.pagination?.hasMore ?? false;
    });

    // A small page may not fill the screen (nothing scrollable, so the
    // scroll-to-load trigger can't fire); keep pulling until the viewport fills.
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

  /// Detaches listeners, cancels the Pusher subscriptions, disconnects the
  /// client and clears the cached message list.
  @override
  void dispose() {
    if (openChatKey == 'single:${widget.roomId}') setOpenChat(null);
    _scrollController.removeListener(_scrollListener);
    _scrollController.dispose();
    _messageController.removeListener(_onComposerChanged);
    _messageController.dispose();
    _peer.dispose();
    _realtime.dispose();
    cList.clear();
    // Renew what is remembered of this chat, so the next open shows it as it
    // was left (the messages sent meanwhile included), not as first loaded.
    unawaited(
      getInboxMessageRx.getInboxMessage(id: widget.id, limit: _pageSize),
    );
    // VideoControllerCache.clear(); // Keep cache alive for performance
    super.dispose();
  }

  /// Opens the Pusher websocket connection and subscribes to this room's
  /// private channel.
  ///
  /// Each `MessageSendEvent` is decoded into a [Chat]; if it matches an
  /// outstanding optimistic local message that entry is reconciled in place
  /// (keeping its local file as a placeholder), otherwise the message is
  /// inserted at the head of the list.
  void connect() async {
    _realtime.connect(
      authToken: userToken,
      subscriptions: [
        ChatChannelSubscription(
          channelName: "private-chat-room.${widget.roomId}",
          eventName: 'App\\Events\\MessageSendEvent',
        ),
        ChatChannelSubscription(
          channelName: "private-chat-room.${widget.roomId}",
          eventName: 'MessageReadEvent',
        ),
        // The friend's phone received our messages: two grey ticks.
        ChatChannelSubscription(
          channelName: "private-chat-room.${widget.roomId}",
          eventName: 'MessageDeliveredEvent',
        ),
        // A message was removed for both people: a one-time exchange was
        // erased, or the peer chose "delete for everyone".
        ChatChannelSubscription(
          channelName: "private-chat-room.${widget.roomId}",
          eventName: 'MessageDeletedEvent',
        ),
        // Someone put or took off an emoji on a message here.
        ChatChannelSubscription(
          channelName: "private-chat-room.${widget.roomId}",
          eventName: 'MessageEmojiEvent',
        ),
        // The peer's iPhone took a screenshot of our one-time message.
        ChatChannelSubscription(
          channelName: "private-chat-room.${widget.roomId}",
          eventName: 'OneTimeScreenshotEvent',
        ),
        // "typing…": sent to our own channel, from anyone; filtered below.
        ChatChannelSubscription(
          channelName: "private-chat-receiver.${appData.read(kKeyUserId)}",
          eventName: 'TypingEvent',
        ),
      ],
      onEvent: (event) {
        // Read receipts: the peer opened the conversation or viewed media.
        // Its payload is {roomId, userId} with no 'chat' object, so handle it
        // before the MessageSendEvent parse below.
        if (event.name.contains('MessageRead')) {
          final data = json.decode(event.data);
          final viewedId = data['messageId'] ?? data['message_id'];
          _handleMessagesSeen(viewedId is int ? viewedId : null);
          return;
        }
        if (event.name.contains('MessageDelivered')) {
          _handleMessagesDelivered();
          return;
        }
        if (event.name.contains('MessageEmoji')) {
          final e = json.decode(event.data);
          if (true && e['messageId'] is int) {
            _putEmojis(e['messageId'] as int, parseEmojis(e['emojis']));
          }
          return;
        }
        if (event.name.contains('MessageDeleted')) {
          final deleted = json.decode(event.data);
          if (deleted['deleteType'] == 'one_time_erased') {
            _markErased(deleted['chatId']);
          } else {
            _removeMessages({deleted['chatId']});
          }
          return;
        }
        if (event.name.contains('OneTimeScreenshot')) {
          _markScreenshotTaken(json.decode(event.data)['chatId']);
          return;
        }
        if (event.name.contains('Typing')) {
          final t = json.decode(event.data);
          if (t['groupId'] == null && t['senderId'] == widget.id) {
            _peer.typing();
          }
          return;
        }
        final messageData = json.decode(event.data);

        // Parse via the shared helper so the 1:1 and group realtime parses
        // can't silently drift — notably `message_type`, which gates the
        // media sender's on-play reaction "watched" signal.
        final newMessage = parseRealtimeInboxChat(messageData);

        // Observability: a realtime message landed for this recipient. Joined
        // with the server's message_persisted, this surfaces persisted-but-not-
        // delivered drops. Fire-and-forget — never blocks the merge below.
        trackMessageReceived(
          scope: 'private',
          messageType: messageTypeFromRealtime(
            rawType: messageData['chat']['message_type'],
            file: messageData['chat']['file'],
          ),
        );

        // A one-timer's broadcast carries no link (it reaches every phone in
        // the room, older apps too, which get a line asking to update): fetch
        // this phone's own view instead. Loading the chat also marks it read.
        if (newMessage.oneTime == true) {
          getInboxMessageRx.getInboxMessage(id: widget.id, limit: _pageSize);
          return;
        }

        // Prefetch the media now (Pusher receipt) so tapping the blurred
        // placeholder later opens it from cache. Fire-and-forget.
        MediaPrefetch.onMessageReceived(
          file: messageData['chat']['file'],
          mediaType: messageData['chat']['media_type'],
        );

        setState(() {
          // Merge the incoming server message into the local list, reconciling
          // any outstanding optimistic entry. See `reconcileInboxMessage`.
          cList = reconcileInboxMessage(cList, newMessage);
        });

        // Live read receipt: we're sitting in the chat, so the peer's message
        // is read the moment it lands — mark it seen so their text double-check
        // upgrades live (not only when we re-open the chat). Fire-and-forget;
        // only for the peer's messages, never our own echoes.
        final myId = appData.read(kKeyUserId);
        if (newMessage.senderId != null && newMessage.senderId != myId) {
          _peer.messageArrived();
          InboxSeenApi.instance.markSeen(widget.id);
          // Subtle tick for a genuinely-new inbound message (not our own echo).
          FeedbackService.messageReceived();
        }
      },
    );
  }

  /// Builds the conversation screen: an app bar with the peer and
  /// block/report menu, a stream-driven message list, the reply banner, the
  /// composer or block widgets, and a scroll-to-bottom button.
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        // Tap the name or photo to see their profile, as WhatsApp opens the
        // contact info; the photo is enlarged from there.
        title: GestureDetector(
          key: const Key('inbox-title-open-profile'),
          behavior: HitTestBehavior.opaque,
          onTap:
              () => FriendProfileScreen.open(
                context,
                userId: widget.id,
                name: widget.name,
                avatar: widget.image,
                fromChat: true,
              ),
          child: ListenableBuilder(
            listenable: _peer,
            builder:
                (context, _) => ChatAppBarTitle(
                  name: widget.name,
                  imageUrl: widget.image,
                  subtitle: _peer.line(
                    clock: (time) => clockTime(context, time),
                  ),
                ),
          ),
        ),
        centerTitle: true,
        actions: [
          // Shown once this chat's own page says it is not blocked. It used
          // to read the block state cached from whichever load came last,
          // which was this chat's only while the list loaded a chat before
          // opening it.
          StreamBuilder(
            stream: getInboxMessageRx.getInboxStream,
            builder: (context, asyncSnapshot) {
              final InboxResponse? response = asyncSnapshot.data;
              return response?.data?.isBlocked == false
                  ? BlockAndReportWidget(widget: widget)
                  : const SizedBox.shrink();
            },
          ),
        ],
      ),
      body: StreamBuilder(
        stream: getInboxMessageRx.getInboxStream,
        builder: (context, asyncSnapshot) {
          final InboxResponse? loaded = asyncSnapshot.data;
          if (asyncSnapshot.connectionState == ConnectionState.waiting ||
              (loaded?.data == null && !asyncSnapshot.hasError)) {
            // Nothing remembered of this chat yet (see ThreadMemory.open).
            return const MessageThreadSkeleton();
          } else if (asyncSnapshot.hasData) {
            InboxResponse response = asyncSnapshot.data;
            // Re-sync from each NEW server response (not just the first). On
            // re-entry the shared stream replays the stale previous response
            // before the fresh fetch lands; folding in every new response —
            // keeping in-flight optimistic entries — means the screen ends on
            // the fresh thread instead of locking onto stale data. A plain
            // rebuild (same response object) is skipped so realtime/optimistic
            // entries added via setState aren't clobbered.
            if (!identical(response, _lastAppliedResponse) &&
                response.data?.chat != null) {
              final wasEmpty = cList.isEmpty;
              final current = _withoutRemembered();
              _lastAppliedResponse = response;
              _markUnreadStartOnce = true;
              _maybeOpenAtMessage();
              // Cursor mode returns messages newest-first; full-thread mode (and
              // ancient backends) return oldest-first and must be reversed.
              // has_more is sent in BOTH modes, so detect cursor by the absence
              // of the full-thread `per_page` key — see isCursorInboxResponse.
              final isCursor = isCursorInboxResponse(response.data!.pagination);
              final ordered =
                  isCursor
                      ? List<Chat>.from(response.data!.chat!)
                      : List<Chat>.from(response.data!.chat!.reversed);
              cList = [
                for (final c in mergeInboxThread(current, ordered))
                  if (!_removedIds.contains(c.id))
                    _erasedIds.contains(c.id)
                        ? c.copyWith(oneTimeErased: true)
                        : c,
              ];
              _oldestLoadedId = cList.isNotEmpty ? cList.last.id : null;
              _hasMoreOlder = response.data!.pagination?.hasMore ?? false;
              // A small first page may not fill the screen — top up so
              // scroll-to-load still works.
              _maybeFillViewport();
              if (wasEmpty) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  _precacheMedia();
                });
              }
            }
            return InkWell(
              focusColor: Colors.transparent,
              highlightColor: Colors.transparent,
              splashColor: Colors.transparent,
              hoverColor: Colors.transparent,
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
                        physics: const BouncingScrollPhysics(),
                        // One extra trailing slot (top of the reversed list) for
                        // the "loading older messages" spinner.
                        itemCount: cList.length + (_loadingOlder ? 1 : 0),
                        itemBuilder:
                            (context, index) => _withUnreadLine(
                              index,
                              Builder(
                                builder: (context) {
                                  if (index >= cList.length) {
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
                                  final data = cList[index];
                                  final isMine =
                                      data.sender?.id ==
                                      appData.read(kKeyUserId);
                                  if (!isMine) {
                                    // Seal-integrity signal for received media (1:1);
                                    // deduped by message id inside the tracker.
                                    trackMediaReceivedSealState(
                                      messageId: data.id,
                                      mediaType: data.mediaType,
                                      messageType: data.messageType,
                                      sealed: isMediaSealed(data.isBlurred),
                                      scope: 'private',
                                      file: data.file,
                                    );
                                  }
                                  // The message after this one sits one slot further
                                  // down the reversed list; a run from one person on
                                  // one day is drawn close together.
                                  final newer =
                                      index > 0 ? cList[index - 1] : null;
                                  final closeToNext = closesRun(
                                    senderId: data.sender?.id,
                                    sentAt: data.sentAtUtc,
                                    newerSenderId: newer?.sender?.id,
                                    newerSentAt: newer?.sentAtUtc,
                                  );
                                  final Widget bubble =
                                      isMine
                                          ? SenderMessageWidget(
                                            key: _messageKeys.putIfAbsent(
                                              data.id ?? 0,
                                              () => GlobalKey(),
                                            ),
                                            isBlur: data.isBlurred,
                                            message: data.text ?? "",
                                            time: clockTime(
                                              context,
                                              data.sentAtUtc,
                                              fallback:
                                                  "${data.humanizeDate ?? ""}",
                                            ),
                                            file: data.file ?? "",
                                            mediaType: data.mediaType ?? "",
                                            // Without this the bubble can't tell a reaction
                                            // from plain media, so 1:1 reactions rendered as
                                            // media (no "Reaction" label, no watched dot).
                                            messageType: data.messageType,
                                            watchTogether:
                                                WatchTogetherPair.forReaction(
                                                  original: data.replyTo,
                                                  messageType: data.messageType,
                                                  reactionFile: data.file,
                                                  reactionId: data.id,
                                                  mediaOffsetMs:
                                                      data.mediaOffsetMs,
                                                  oneTime: data.oneTime == true,
                                                  isLocal: data.isLocal == true,
                                                  mine: true,
                                                ),
                                            isBlocked: response.data?.isBlocked,
                                            messageId: data.id!,
                                            receiverId: widget.id,
                                            isLocal: data.isLocal == true,
                                            sendFailed: data.sendFailed == true,
                                            localPath: data.localPath,
                                            uploadProgress: data.uploadProgress,
                                            isHighlighted:
                                                _highlightedMessageId ==
                                                data.id,
                                            // Text "seen" is the peer's read status; a
                                            // reaction's "watched" is its is_viewed flag.
                                            // (Media shows no tick.)
                                            isSeen:
                                                data.messageType == 'reaction'
                                                    ? data.isSeen
                                                    : data.status == 'read',
                                            isDelivered:
                                                data.status == 'delivered',
                                            readReceiptsEnabled:
                                                _readReceiptsEnabled,
                                            isEdited: data.isEdited == true,
                                            isForwarded:
                                                data.isForwarded == true,
                                            closeToNext: closeToNext,
                                            oneTimeLabel: _ownOneTimeLabel(
                                              data,
                                            ),
                                            sealStep: _sealStepOf(data),
                                            onLongPress: (position) {
                                              _showMessageMenu(
                                                context,
                                                position,
                                                data,
                                                index,
                                                isMine: true,
                                              );
                                            },
                                            onReply:
                                                () => _replyToMessage(data),
                                            replyTo: data.replyTo,
                                            onTapReply: _jumpToMessage,
                                          )
                                          : ReceiverMessageWidget(
                                            key: _messageKeys.putIfAbsent(
                                              data.id ?? 0,
                                              () => GlobalKey(),
                                            ),
                                            message: data.text ?? "",
                                            // The sender is the friend on a received bubble;
                                            // receiver is the current user (the owner bug).
                                            avatar: data.sender?.avatar ?? "",
                                            firstName: data.sender?.firstName,
                                            lastName: data.sender?.lastName,
                                            time: clockTime(
                                              context,
                                              data.sentAtUtc,
                                              fallback:
                                                  "${data.humanizeDate ?? ""}",
                                            ),
                                            file: data.file,
                                            fileType: data.mediaType,
                                            // Needed so a received reaction is recognised as
                                            // one — it gates marking the reaction "watched"
                                            // (which greens the sender's dot).
                                            messageType: data.messageType,
                                            watchTogether:
                                                WatchTogetherPair.forReaction(
                                                  original: data.replyTo,
                                                  messageType: data.messageType,
                                                  reactionFile: data.file,
                                                  reactionId: data.id,
                                                  mediaOffsetMs:
                                                      data.mediaOffsetMs,
                                                  oneTime: data.oneTime == true,
                                                  isLocal: data.isLocal == true,
                                                  mine: false,
                                                  sealed: isMediaSealed(
                                                    data.isBlurred,
                                                  ),
                                                  reactorName:
                                                      data.sender?.firstName,
                                                ),
                                            // Seal media for the receiver, tolerating both the
                                            // REST bool and realtime int forms of is_blurred.
                                            isBlurred: isMediaSealed(
                                              data.isBlurred,
                                            ),
                                            // Opening films the viewer and sends it to
                                            // the sender: never to an ex-friend or
                                            // across a block (the server refuses too).
                                            canOpenSealed:
                                                response.data?.canSend != false,
                                            isHighlighted:
                                                _highlightedMessageId ==
                                                data.id,
                                            messageId: data.id,
                                            userId: widget.id,
                                            // No optimistic insert here: in 1:1 the reactor is
                                            // on the room channel, so the realtime echo gets
                                            // reconciled in and stripped the reaction styling
                                            // (it rendered as plain media until a re-enter).
                                            // Instead, refetch on success so the correct
                                            // server copy (with its "Reaction" header + dot)
                                            // shows automatically. mergeInboxThread dedupes by
                                            // id, so the echo + refetch never double it.
                                            onReactionSuccess: (
                                              tempId,
                                              success,
                                              serverId,
                                            ) {
                                              if (success) {
                                                // Adopt the real server id into the
                                                // optimistic reaction immediately so the
                                                // live "watched" event (which carries the
                                                // real id) can match it — otherwise a fast
                                                // media-sender watch races the re-fetch
                                                // below and the dot only greens on a later
                                                // watch.
                                                if (serverId != null) {
                                                  final index = cList
                                                      .indexWhere(
                                                        (item) =>
                                                            item.id == tempId,
                                                      );
                                                  if (index != -1) {
                                                    setState(() {
                                                      cList[index] =
                                                          cList[index].copyWith(
                                                            id: serverId,
                                                            isLocal: false,
                                                          );
                                                    });
                                                  }
                                                }
                                                getInboxMessageRx
                                                    .getInboxMessage(
                                                      id: widget.id,
                                                    );
                                              }
                                            },
                                            onUnblur: () {
                                              setState(() {
                                                final messageIndex = cList
                                                    .indexWhere(
                                                      (item) =>
                                                          item.id == data.id,
                                                    );
                                                if (messageIndex != -1) {
                                                  cList[messageIndex]
                                                      .isBlurred = 0;
                                                }
                                              });
                                            },
                                            onReply:
                                                () => _replyToMessage(data),
                                            isEdited: data.isEdited == true,
                                            isForwarded:
                                                data.isForwarded == true,
                                            closeToNext: closeToNext,
                                            oneTime: data.oneTime == true,
                                            oneTimeErased:
                                                data.oneTimeErased == true,
                                            // Watched to the end: drop the reaction and
                                            // leave the trace of the media it answered,
                                            // without waiting for the server's signal.
                                            onOneTimeFinished: () {
                                              _removeMessages({data.id});
                                              _markErased(data.replyTo?.id);
                                            },
                                            onLongPress: (position) {
                                              _showMessageMenu(
                                                context,
                                                position,
                                                data,
                                                index,
                                                isMine: false,
                                              );
                                            },
                                            replyTo: data.replyTo,
                                            onTapReply: _jumpToMessage,
                                          );
                                  // A pill names each new day; the message before
                                  // this one sits one slot further up the reversed
                                  // list.
                                  return withDayPill(
                                    data.sendFailed == true
                                        ? Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            bubble,
                                            _buildNotSent(data),
                                          ],
                                        )
                                        : bubble,
                                    current: data.sentAtUtc,
                                    older:
                                        index + 1 < cList.length
                                            ? cList[index + 1].sentAtUtc
                                            : null,
                                    under: _unreadLine(data.id),
                                  );
                                },
                              ),
                            ),
                      ),
                    ),
                    if (response.data?.canSend == true &&
                        (_replyMessage != null || _replyImage != null))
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
                    if (response.data?.canSend == true &&
                        _editingMessage != null)
                      MessageEditBar(
                        initialText: _editingMessage!.text ?? "",
                        onCancel: _cancelEditing,
                        onSubmit: _submitEdit,
                      ),
                    if (response.data?.canSend == true &&
                        _editingMessage == null)
                      SendMessageWidget(
                        messageController: _messageController,
                        id: widget.id,
                        // Only the 1:1 composer carries the coach mark, and
                        // only one thread ever does — claiming by chat id keeps
                        // two stacked composers off the shared static
                        // GlobalKey, and keeps the answer steady once the tip
                        // has written its flag. Reading the flag directly used
                        // to unmount the mark mid-tip, since a thread rebuilds
                        // on every arriving message.
                        showAttachTourMark: FirstRunTour.claimMark(
                          kKeyTourAttachSeen,
                          widget.id,
                        ),
                        file: selectedImage.value,
                        image: selectedImage,
                        mediaType: selectedMediaType,
                        replyToId: _replyToId,
                        oneTime: oneTimeChoice,
                        onProgress: (tempId, progress) {
                          setState(() {
                            final index = cList.indexWhere(
                              (chat) => chat.id == tempId,
                            );
                            if (index != -1) {
                              cList[index].uploadProgress = progress;
                            }
                          });
                        },
                        onSend: (text, file, mediaType, tempId) {
                          final localMessage = Chat(
                            id: tempId,
                            senderId: appData.read(kKeyUserId),
                            receiverId: widget.id,
                            text: text,
                            file: file?.path,
                            localPath: file?.path,
                            mediaType: mediaType,
                            oneTime: file != null && oneTimeArmed.value,
                            isLocal: true,
                            humanizeDate: "Just now",
                            sender: Receiver(
                              id: appData.read(kKeyUserId),
                              firstName: "Me",
                            ),
                            replyTo: _replyToData,
                          );
                          setState(() {
                            cList.insert(0, localMessage);
                            _replyMessage = null;
                            _replyImage = null;
                            _replyMediaType = null;
                            _replyToId = null;
                            _replyToData = null;
                          });
                        },
                        onSuccess: _onSendFinished,
                        type: 'image',
                        onTapMedia: () {
                          showMediaPicker(context);
                        },
                        onTapCamera: () => openCamera(context),
                        isGroup: false,
                        // image: ValueNotifier<List<AssetEntity>>([]),
                      ),

                    if (response.data?.isBlocked == true &&
                        response.data?.blockByMe == true)
                      UnblockButton(onTap: _unblockUser),
                    if (response.data?.isBlocked == true &&
                        response.data?.blockByMe != true)
                      const InboxBlockedNotice(),
                    if (response.data?.isBlocked == false &&
                        response.data?.canMessage == false)
                      const InboxBlockedNotice(
                        message:
                            "You are no longer friends, so you can't send messages here.",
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
              onRetry: () => getInboxMessageRx.getInboxMessage(id: widget.id),
            );
          } else {
            return const SizedBox.shrink();
          }
        },
      ),
      floatingActionButton:
          _showScrollToBottom
              ? ScrollToBottomButton(onPressed: _scrollToBottom)
              : null,
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
    );
  }

  /// Unblocks the peer and, on success, surfaces a toast and reloads the
  /// conversation. Backs the [UnblockButton] shown when the current user
  /// has blocked the peer.
  void _unblockUser() {
    blockUserRx.blockUser(id: widget.id).waitingForSuccess().then((success) {
      if (success) {
        ToastUtil.showSuccessMessage('${widget.name} is unblocked');
        getInboxMessageRx.getInboxMessage(id: widget.id);
      }
    });
  }

  /// Warms the media caches for the ten most recent messages — images via
  /// [precacheImage] and videos via [VideoControllerCache.precacheVideos] —
  /// so they render instantly when scrolled into view.
  void _precacheMedia() {
    if (cList.isEmpty) return;

    // Pre-cache the latest 10 messages
    final latestMessages = cList.take(10).toList();

    List<String> videoUrls = [];
    for (var chat in latestMessages) {
      // One-time media is never cached ahead of being opened.
      if (chat.oneTime == true) continue;
      if (chat.file != null && chat.file!.isNotEmpty) {
        if (chat.mediaType == 'video') {
          videoUrls.add(chat.file!);
        } else if (chat.mediaType == 'image') {
          // The entry the bubble draws from, so it appears with no fade.
          precacheImage(
            InboxCustomNetworkImage.providerOf(context, chat.file!),
            context,
          );
        }
      }
    }

    if (videoUrls.isNotEmpty) {
      VideoControllerCache.precacheVideos(videoUrls);
    }
  }

  /// Opens the WhatsApp-style action menu for [data] at the press [position].
  ///
  /// The offered actions depend on ownership and kind: reply and details are
  /// always available; text messages can be copied; the user's own messages
  /// can be deleted. Forward and edit arrive in later phases.
  void _showMessageMenu(
    BuildContext context,
    Offset position,
    Chat data,
    int index, {
    required bool isMine,
  }) {
    final hasText = (data.text ?? "").trim().isNotEmpty;
    // A one-timer can be neither quoted nor forwarded: both would show or
    // copy its media a second time. The server refuses the forward as well.
    final isOneTime = data.oneTime == true;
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
        onTap: () => _deleteMessageDialog(context, data, index, isMine: isMine),
      ),
    ];
    // WhatsApp's emoji row; never on one-time media (nothing of it stays).
    final canEmoji =
        !isOneTime &&
        data.id != null &&
        _lastAppliedResponse?.data?.canMessage != false;
    showMessageActionMenu(
      context,
      tapPosition: position,
      actions: actions,
      onEmoji: canEmoji ? (e) => _setEmoji(data.id!, e) : null,
      myEmoji: _myEmojiOn(data.emojis),
    );
  }

  /// Opens the recipient picker to forward [data] to other conversations.
  void _forwardMessage(Chat data) {
    if (data.id == null) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder:
            (_) => ForwardPickerScreen(
              sourceMessageId: data.id!,
              sourceType: 'single',
            ),
      ),
    );
  }

  /// Stages a reply to [data] in the composer. Shared by swipe-to-reply and
  /// the action menu so both routes build the quoted preview identically.
  void _replyToMessage(Chat data) {
    // No quoting a one-timer: the quote would show its media a second time.
    if (data.oneTime == true) return;
    _setReplyMessage(
      data.text ?? "",
      imageUrl: data.file,
      mediaType: data.mediaType,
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
  void _copyMessage(Chat data) {
    Clipboard.setData(ClipboardData(text: data.text ?? ""));
    ToastUtil.showSuccessMessage("Copied");
  }

  /// Enters edit mode for [data], replacing the composer with the edit bar.
  /// Any in-progress reply is cleared so the two modes never overlap.
  void _startEditing(Chat data) {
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

  /// Persists the edited [text] for [_editingMessage] via the edit API and,
  /// on success, updates the local message (text + "edited" flag) and leaves
  /// edit mode. On failure the edit bar stays open (the Rx toasts the reason,
  /// e.g. the message is past its 10-minute edit window).
  void _submitEdit(String text) {
    final data = _editingMessage;
    if (data?.id == null) return;

    editMessageRx.editMessage(messageId: data!.id!, text: text).then((success) {
      if (!success || !mounted) return;
      setState(() {
        final index = cList.indexWhere((chat) => chat.id == data.id);
        if (index != -1) {
          cList[index] = cList[index].copyWith(text: text, isEdited: true);
        }
        _editingMessage = null;
      });
    });
  }

  /// Shows the message-info sheet: the send time, plus a delivery-status label
  /// for the user's own messages (received messages have no outgoing status).
  void _showMessageDetails(Chat data, {required bool isMine}) {
    showModalBottomSheet(
      context: context,
      builder:
          (_) => MessageDetailsSheet(
            sentAt: (data.humanizeDate ?? "").toString(),
            statusLabel: isMine ? _statusLabel(data) : null,
            // Exact seen time for own messages, once the recipient has read it.
            seenAt: isMine ? _formatSeenTime(data.readAt) : null,
          ),
    );
  }

  /// Formats an ISO-8601 timestamp to a short local "Mon d, HH:mm" string, or
  /// null when absent/unparseable (so the "Seen" row is hidden).
  String? _formatSeenTime(String? iso) {
    if (iso == null) return null;
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return null;
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    String two(int n) => n.toString().padLeft(2, '0');
    return "${months[dt.month - 1]} ${dt.day}, ${two(dt.hour)}:${two(dt.minute)}";
  }

  /// Maps a message's delivery state to a human label for the details sheet.
  /// A reaction's "seen" is its watched flag; other messages use [Chat.status].
  String _statusLabel(Chat data) {
    if (data.messageType == 'reaction') {
      return data.isSeen ? "Seen" : "Sent";
    }
    switch (data.status) {
      case 'read':
        return "Seen";
      case 'delivered':
        return "Delivered";
      default:
        return "Sent";
    }
  }

  /// Shows the delete-choice sheet for [data]: "Delete for me" always, and
  /// "Delete for everyone" only for the user's own message ([isMine]). For-me
  /// hides it locally (and server-side, synced); for-everyone removes it and
  /// reloads the conversation.
  Future<dynamic> _deleteMessageDialog(
    BuildContext context,
    Chat data,
    int index, {
    required bool isMine,
  }) {
    if (data.id == null) return Future.value();
    return showModalBottomSheet(
      context: context,
      builder:
          (_) => DeleteChoiceSheet(
            onDeleteForMe: () {
              Navigator.pop(context);
              deleteForMeRx.deleteForMe(messageId: data.id!).then((success) {
                if (success && mounted) {
                  setState(() => cList.removeWhere((c) => c.id == data.id));
                }
              });
            },
            onDeleteForEveryone:
                isMine
                    ? () {
                      Navigator.pop(context);
                      deleteMessageRx
                          .deleteMessage(messageId: data.id!)
                          .waitingForSuccess()
                          .then((success) {
                            cList.removeWhere((c) => c.id == data.id);
                            getInboxMessageRx.getInboxMessage(id: widget.id);
                          });
                    }
                    : null,
          ),
    );
  }
}

/// App-bar overflow menu for an [InboxScreen] offering "Block" and "Report"
/// actions against the conversation peer.
class BlockAndReportWidget extends StatelessWidget {
  /// Creates the block/report menu for the given [widget] inbox screen.
  const BlockAndReportWidget({super.key, required this.widget});

  /// The inbox screen this menu acts upon, providing the peer id and name.
  final InboxScreen widget;

  /// Builds the popup menu; selecting "block" blocks the peer and reloads the
  /// conversation, while "report" navigates to the report-user route.
  @override
  Widget build(BuildContext context) {
    return PopupMenuButton(
      icon: Icon(Icons.more_vert, color: context.reacti.iconPrimary),
      padding: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16.r)),
      onSelected: (value) async {
        if (value == 'block') {
          // Blocking cuts the other person off at once, so it asks first.
          final confirmed = await confirmAction(
            context,
            title: 'Block ${widget.name}?',
            message:
                "They won't be able to message you. You can unblock them "
                'from this chat.',
            confirmLabel: 'Block',
            destructive: true,
          );
          if (!confirmed) return;
          final success =
              await blockUserRx.blockUser(id: widget.id).waitingForSuccess();
          if (success) {
            ToastUtil.showSuccessMessage('${widget.name} is blocked');
            getInboxMessageRx.getInboxMessage(id: widget.id);
          }
        } else {
          NavigationService.navigateToWithArgs(Routes.reportUserRoute, {
            'id': widget.id,
            'name': widget.name,
          });
        }
      },
      itemBuilder: (context) {
        return [
          PopupMenuItem(
            value: 'block',
            child: Row(
              children: [
                // const Icon(Icons.delete_outline),
                // UIHelper.horizontalSpace(16.w),
                Text(
                  'Block',
                  style: TextFontStyle.headline12w400CFFFFFFPoppins.copyWith(
                    color: context.reacti.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          PopupMenuItem(
            value: 'report',
            child: Row(
              children: [
                // const Icon(Icons.delete_outline),
                // UIHelper.horizontalSpace(16.w),
                Text(
                  'Report',
                  style: TextFontStyle.headline12w400CFFFFFFPoppins.copyWith(
                    color: context.reacti.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ];
      },
    );
  }
}

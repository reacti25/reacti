// The bug Achia hit on staging 1261 (2026-12-23): a photo just sent from the
// picker could not be forwarded ("Message not found or you cannot forward
// it"). Its bubble kept the phone's temporary id until the chat was reopened,
// so the server was asked for a message that never existed. #547 fixed this
// for messages sent from the composer; photos picked from the gallery or taken
// with the camera go through `sendMediaBatch`, which was missed.
//
// Pumps the whole chat screen (1:1, then group), sends two photos through the
// call the picker makes, and forwards each from its long-press menu. The
// forward screen must be given the id the server assigned to that photo.
// Everything external is faked.

import 'dart:convert';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/features/chat/data/chat_realtime_service.dart';
import 'package:reacti_app/features/chat/data/rx_get_all_chat/rx.dart';
import 'package:reacti_app/features/chat/data/rx_get_group_inbox/rx.dart';
import 'package:reacti_app/features/chat/data/rx_get_inbox_message/rx.dart';
import 'package:reacti_app/features/chat/data/rx_send_group_message/rx.dart';
import 'package:reacti_app/features/chat/data/rx_send_message/rx.dart';
import 'package:reacti_app/features/chat/model/chat_list_response.dart'
    as chat_list;
import 'package:reacti_app/features/chat/model/group_inbox_response.dart'
    as group;
import 'package:reacti_app/features/chat/model/inbox_response.dart';
import 'package:reacti_app/features/chat/presentation/forward_picker_screen.dart';
import 'package:reacti_app/features/chat/presentation/group_inbox_screen.dart';
import 'package:reacti_app/features/chat/presentation/inbox_screen.dart';
import 'package:reacti_app/features/chat/presentation/media_picker_mixin.dart';
import 'package:reacti_app/features/chat/presentation/widget/sender_message_widget.dart';
import 'package:reacti_app/helpers/di.dart';
import 'package:reacti_app/helpers/feedback_service.dart';
import 'package:reacti_app/helpers/navigation_service.dart';
import 'package:reacti_app/networks/api_access.dart' as api_access;
import 'package:rxdart/subjects.dart';

import '../../../support/fake_chat_realtime_service.dart';
import '../../../support/test_storage.dart';

const int _roomId = 99;

/// The id the server gives the first photo; each later one gets the next.
const int _firstServerId = 501;

/// A 1x1 transparent PNG, so the bubbles have a real picture to load.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA'
  '60e6kgAAAABJRU5ErkJggg==',
);

/// A 1:1 loader whose thread is empty.
class _EmptyInboxRx extends GetInboxMessageRx {
  _EmptyInboxRx()
    : super(
        empty: InboxResponse(),
        dataFetcher: BehaviorSubject<InboxResponse>(),
      );

  @override
  Future<bool> getInboxMessage({
    required int id,
    int? before,
    int? limit,
  }) async {
    isBlocked = false;
    roomId = _roomId;
    handleSuccessWithReturn(
      InboxResponse(success: true, data: Data(isBlocked: false, chat: [])),
    );
    return true;
  }
}

/// A group loader whose thread is empty.
class _EmptyGroupRx extends GetGroupInboxRx {
  _EmptyGroupRx()
    : super(
        empty: group.GroupInboxResponse(),
        dataFetcher: BehaviorSubject<group.GroupInboxResponse>(),
      );

  @override
  Future<bool> getGroupInboxMessage({
    required int id,
    int? before,
    int? limit,
  }) async {
    handleSuccessWithReturn(
      group.GroupInboxResponse(
        success: true,
        data: group.Data(
          pagination: group.Pagination(hasMore: false),
          messages: [],
        ),
      ),
    );
    return true;
  }
}

/// A 1:1 send the server accepts, numbering the messages from [_firstServerId].
class _SavingSendRx extends SendMessageRx {
  _SavingSendRx() : super(empty: {}, dataFetcher: BehaviorSubject<Map>());

  /// Whether the send goes through.
  bool succeeds = true;

  @override
  Future<bool> sendMessage({
    required int id,
    String? message,
    String? type,
    XFile? file,
    ProgressCallback? onSendProgress,
    int? replyToId,
    bool oneTime = false,
    int? mediaOffsetMs,
  }) async {
    if (!succeeds) return false;
    lastCreatedId = (lastCreatedId ?? _firstServerId - 1) + 1;
    return true;
  }
}

/// Group counterpart of [_SavingSendRx].
class _SavingGroupSendRx extends SendGroupMessageRx {
  _SavingGroupSendRx() : super(empty: {}, dataFetcher: BehaviorSubject<Map>());

  @override
  Future<bool> sendMessage({
    required int id,
    String? message,
    String? type,
    XFile? file,
    ProgressCallback? onSendProgress,
    int? replyToId,
    bool oneTime = false,
    int? mediaOffsetMs,
  }) async {
    lastCreatedId = (lastCreatedId ?? _firstServerId - 1) + 1;
    return true;
  }
}

/// A chat list refresh that does nothing (the forward screen asks for one).
class _NoChatListRx extends GetAllChatRx {
  _NoChatListRx()
    : super(
        empty: chat_list.ChatListResponse(),
        dataFetcher: BehaviorSubject<chat_list.ChatListResponse>(),
      );

  @override
  Future<bool> getAllChat() async => true;
}

void main() {
  late GetInboxMessageRx originalInbox;
  late GetGroupInboxRx originalGroupInbox;
  late SendMessageRx originalSend;
  late SendGroupMessageRx originalGroupSend;
  late GetAllChatRx originalChatList;
  late ChatRealtimeService Function() originalFactory;
  late Directory photos;

  setUp(() async {
    await initTestGetStorage();
    initTestSecureStorage();
    await appData.write(kKeyUserId, 1);
    await appData.write(kKeyTourAttachSeen, true);
    FeedbackService.debugPlaySounds = false;
    FeedbackService.setEnabled(false);

    originalInbox = api_access.getInboxMessageRx;
    originalGroupInbox = api_access.getGroupInboxRx;
    originalSend = api_access.sendMessageRx;
    originalGroupSend = api_access.sendGroupMessageRx;
    originalChatList = api_access.getAllChatRx;
    originalFactory = chatRealtimeServiceFactory;
    api_access.getInboxMessageRx = _EmptyInboxRx();
    api_access.getGroupInboxRx = _EmptyGroupRx();
    api_access.sendMessageRx = _SavingSendRx();
    api_access.sendGroupMessageRx = _SavingGroupSendRx();
    api_access.getAllChatRx = _NoChatListRx();
    chatRealtimeServiceFactory = () => FakeChatRealtimeService();

    photos = Directory.systemTemp.createTempSync('sent_photo_forward');
  });

  tearDown(() {
    api_access.getInboxMessageRx = originalInbox;
    api_access.getGroupInboxRx = originalGroupInbox;
    api_access.sendMessageRx = originalSend;
    api_access.sendGroupMessageRx = originalGroupSend;
    api_access.getAllChatRx = originalChatList;
    chatRealtimeServiceFactory = originalFactory;
    FeedbackService.debugPlaySounds = true;
    FeedbackService.setEnabled(true);
    photos.deleteSync(recursive: true);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Opens [chat] and sends two photos as the picker does. Returns them.
  Future<List<ReviewMediaItem>> sendTwoPhotos(
    WidgetTester tester,
    Widget chat,
  ) async {
    // A phone-shaped screen, so the whole long-press menu fits.
    tester.view.physicalSize = const Size(1125, 2436);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(375, 812),
        minTextAdapt: true,
        builder:
            (context, _) => MaterialApp(
              navigatorKey: NavigationService.navigatorKey,
              home: chat,
            ),
      ),
    );
    await settle(tester);

    final items = [
      for (var i = 0; i < 2; i++)
        ReviewMediaItem(
          XFile(
            (File('${photos.path}/pic_$i.png')..writeAsBytesSync(_png)).path,
          ),
          'image',
        ),
    ];
    final screen = tester.state(find.byWidget(chat)) as MediaPickerMixin;
    await tester.runAsync(() => screen.sendMediaBatch(items, ''));
    await settle(tester);
    return items;
  }

  /// Opens the long-press menu of the bubble showing [item].
  Future<void> openMenu(WidgetTester tester, ReviewMediaItem item) async {
    tester
        .widgetList<SenderMessageWidget>(find.byType(SenderMessageWidget))
        .singleWhere((bubble) => bubble.file == item.file.path)
        .onLongPress(const Offset(300, 300));
    await settle(tester);
  }

  /// Sends two photos in [chat], then forwards each and returns the message
  /// ids the forward screen was opened with, in send order.
  Future<List<int>> forwardedIds(WidgetTester tester, Widget chat) async {
    final ids = <int>[];
    for (final item in await sendTwoPhotos(tester, chat)) {
      await openMenu(tester, item);
      await tester.tap(find.text('Forward'));
      await settle(tester);
      ids.add(
        tester
            .widget<ForwardPickerScreen>(find.byType(ForwardPickerScreen))
            .sourceMessageId,
      );
      NavigationService.navigatorKey.currentState!.pop();
      await settle(tester);
    }
    return ids;
  }

  testWidgets('a photo just sent in a 1:1 chat is forwarded by its real id', (
    tester,
  ) async {
    final ids = await forwardedIds(
      tester,
      const InboxScreen(id: 42, roomId: _roomId, name: 'Alice', image: ''),
    );

    expect(ids, [_firstServerId, _firstServerId + 1]);
  });

  testWidgets('a photo just sent in a group is forwarded by its real id', (
    tester,
  ) async {
    final ids = await forwardedIds(
      tester,
      const GroupInboxScreen(roomId: _roomId, name: 'Squad', groupImage: ''),
    );

    expect(ids, [_firstServerId, _firstServerId + 1]);
  });

  testWidgets('a photo that was not sent is not offered for forwarding', (
    tester,
  ) async {
    (api_access.sendMessageRx as _SavingSendRx).succeeds = false;
    final items = await sendTwoPhotos(
      tester,
      const InboxScreen(id: 42, roomId: _roomId, name: 'Alice', image: ''),
    );

    await openMenu(tester, items.first);

    expect(find.text('Delete'), findsOneWidget);
    expect(find.text('Forward'), findsNothing);
  });
}

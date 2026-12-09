// A group that was already seen opens onto its remembered messages, with no
// loading skeleton, while the fresh page loads behind it (ThreadMemory).
// Group counterpart of inbox_screen_remembered_test.dart: the real
// GetGroupInboxRx over a fake api, realtime and storage faked.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/features/chat/data/chat_realtime_service.dart';
import 'package:reacti_app/features/chat/data/rx_get_group_inbox/api.dart';
import 'package:reacti_app/features/chat/data/rx_get_group_inbox/rx.dart';
import 'package:reacti_app/features/chat/model/group_inbox_response.dart';
import 'package:reacti_app/features/chat/presentation/group_inbox_screen.dart';
import 'package:reacti_app/features/chat/presentation/widget/message_thread_skeleton.dart';
import 'package:reacti_app/helpers/di.dart';
import 'package:reacti_app/helpers/navigation_service.dart';
import 'package:reacti_app/networks/api_access.dart' as api_access;
import 'package:rxdart/subjects.dart';

import '../../../support/fake_chat_realtime_service.dart';
import '../../../support/test_storage.dart';

const int _me = 1;
const int _alice = 42;
const int _group = 7;

/// The server's side of the group: answers with [texts] (newest first), and
/// holds an answer back while [hold] is set, until it is completed.
class _FakeApi implements GetGroupInboxApi {
  List<String> texts = [];
  Completer<void>? hold;

  @override
  Future<GroupInboxResponse> getGroupInboxMessage({
    required int id,
    int? before,
    int? limit,
  }) async {
    final page = GroupInboxResponse(
      success: true,
      data: Data(
        isAdmin: false,
        pagination: Pagination(hasMore: false),
        messages: [
          for (final (i, text) in texts.indexed)
            Message(
              id: 100 + texts.length - i,
              groupId: _group,
              senderId: _alice,
              text: text,
              createdAt: 'now',
              sender: Sender(id: _alice, firstName: 'Alice'),
            ),
        ],
      ),
    );
    await hold?.future;
    return page;
  }
}

Widget _chat() => ScreenUtilInit(
  designSize: const Size(375, 812),
  minTextAdapt: true,
  builder:
      (context, _) => MaterialApp(
        navigatorKey: NavigationService.navigatorKey,
        home: GroupInboxScreen(
          key: UniqueKey(),
          roomId: _group,
          name: 'Squad',
          groupImage: '',
        ),
      ),
);

void main() {
  late GetGroupInboxRx original;
  late ChatRealtimeService Function() originalFactory;
  late _FakeApi api;

  setUp(() async {
    await initTestGetStorage();
    initTestSecureStorage();
    await appData.write(kKeyUserId, _me);

    original = api_access.getGroupInboxRx;
    originalFactory = chatRealtimeServiceFactory;
    api = _FakeApi();
    api_access.getGroupInboxRx = GetGroupInboxRx(
      api: api,
      empty: GroupInboxResponse(),
      dataFetcher: BehaviorSubject<GroupInboxResponse>(),
    );
    chatRealtimeServiceFactory = () => FakeChatRealtimeService();
  });

  tearDown(() {
    api_access.getGroupInboxRx = original;
    chatRealtimeServiceFactory = originalFactory;
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('a group seen before opens onto its messages at once; the fresh '
      'page then takes over, and what the server erased since is gone', (
    tester,
  ) async {
    // First visit: the skeleton, then the messages. Leaving renews the memory.
    api.texts = ['erased since', 'hello'];
    api.hold = Completer<void>();
    await tester.pumpWidget(_chat());
    await tester.pump();
    expect(find.byType(MessageThreadSkeleton), findsOneWidget);
    api.hold!.complete();
    api.hold = null;
    await settle(tester);
    expect(find.text('hello'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await settle(tester);

    // Second visit, with the server's answer still on the way.
    api.texts = ['new one', 'hello'];
    api.hold = Completer<void>();
    await tester.pumpWidget(_chat());
    await tester.pump();
    await tester.pump();
    expect(find.byType(MessageThreadSkeleton), findsNothing);
    expect(find.text('hello'), findsOneWidget);
    expect(find.text('erased since'), findsOneWidget);

    api.hold!.complete();
    await settle(tester);
    expect(find.text('new one'), findsOneWidget);
    expect(find.text('hello'), findsOneWidget);
    expect(find.text('erased since'), findsNothing);
  });
}

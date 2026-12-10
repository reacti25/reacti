// A chat that was already seen opens onto its remembered messages, with no
// loading skeleton, while the fresh page loads behind it (ThreadMemory).
//
// The real GetInboxMessageRx runs here over a fake api, so the memory, the
// screen and the merge of the fresh page are exercised together. Realtime and
// storage are faked; nothing touches the network.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/features/chat/data/chat_realtime_service.dart';
import 'package:reacti_app/features/chat/data/rx_get_inbox_message/api.dart';
import 'package:reacti_app/features/chat/data/rx_get_inbox_message/rx.dart';
import 'package:reacti_app/features/chat/model/inbox_response.dart';
import 'package:reacti_app/features/chat/presentation/inbox_screen.dart';
import 'package:reacti_app/features/chat/presentation/widget/message_thread_skeleton.dart';
import 'package:reacti_app/helpers/di.dart';
import 'package:reacti_app/helpers/navigation_service.dart';
import 'package:reacti_app/networks/api_access.dart' as api_access;
import 'package:rxdart/subjects.dart';

import '../../../support/fake_chat_realtime_service.dart';
import '../../../support/test_storage.dart';

const int _me = 1;
const int _alice = 42;

/// The server's side of the chat with Alice: answers with [texts] (newest
/// first, as the cursor page is), and holds an answer back while [hold] is
/// set, until it is completed.
class _FakeApi implements GetInboxMessageApi {
  List<String> texts = [];
  Completer<void>? hold;

  @override
  Future<InboxResponse> getInboxMessage({
    required int id,
    int? before,
    int? limit,
  }) async {
    final page = InboxResponse(
      success: true,
      data: Data(
        isBlocked: false,
        chat: [
          for (final (i, text) in texts.indexed)
            Chat(
              id: 100 + texts.length - i,
              senderId: _alice,
              receiverId: _me,
              text: text,
              mediaType: 'text',
              humanizeDate: 'now',
              sender: Receiver(id: _alice, firstName: 'Alice'),
              receiver: Receiver(id: _me, firstName: 'Me'),
            ),
        ],
      ),
    );
    await hold?.future;
    return page;
  }
}

Widget _chat({int unread = 0}) => ScreenUtilInit(
  designSize: const Size(375, 812),
  minTextAdapt: true,
  builder:
      (context, _) => MaterialApp(
        navigatorKey: NavigationService.navigatorKey,
        home: InboxScreen(
          key: UniqueKey(),
          id: _alice,
          roomId: 99,
          name: 'Alice',
          image: '',
          unreadOnOpen: unread,
        ),
      ),
);

void main() {
  late GetInboxMessageRx original;
  late ChatRealtimeService Function() originalFactory;
  late _FakeApi api;

  setUp(() async {
    await initTestGetStorage();
    initTestSecureStorage();
    await appData.write(kKeyUserId, _me);
    await appData.write(kKeyTourAttachSeen, true);

    original = api_access.getInboxMessageRx;
    originalFactory = chatRealtimeServiceFactory;
    api = _FakeApi();
    api_access.getInboxMessageRx = GetInboxMessageRx(
      api: api,
      empty: InboxResponse(),
      dataFetcher: BehaviorSubject<InboxResponse>(),
    );
    chatRealtimeServiceFactory = () => FakeChatRealtimeService();
  });

  tearDown(() {
    api_access.getInboxMessageRx = original;
    chatRealtimeServiceFactory = originalFactory;
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// Opens the chat, lets it load, and leaves it (which renews the memory).
  Future<void> visitOnce(WidgetTester tester) async {
    await tester.pumpWidget(_chat());
    await settle(tester);
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  }

  testWidgets('a chat opened for the first time shows the skeleton until its '
      'messages arrive', (tester) async {
    api.texts = ['hello'];
    api.hold = Completer<void>();
    await tester.pumpWidget(_chat());
    await tester.pump();
    expect(find.byType(MessageThreadSkeleton), findsOneWidget);

    // The menu waits too: until the chat is loaded nobody knows whether it
    // is blocked.
    expect(find.byIcon(Icons.more_vert), findsNothing);

    api.hold!.complete();
    await settle(tester);
    expect(find.byType(MessageThreadSkeleton), findsNothing);
    expect(find.text('hello'), findsOneWidget);
    // Found by the lab: the menu used to depend on the chat having been
    // loaded before the screen was opened, and never appeared.
    expect(find.byIcon(Icons.more_vert), findsOneWidget);
  });

  testWidgets('a chat seen before opens onto its messages at once, and the '
      'fresh page then takes over', (tester) async {
    api.texts = ['hello'];
    await visitOnce(tester);

    // The server has a new message; its answer is still on the way.
    api.texts = ['how are you?', 'hello'];
    api.hold = Completer<void>();
    await tester.pumpWidget(_chat());
    await tester.pump();
    await tester.pump();
    expect(find.byType(MessageThreadSkeleton), findsNothing);
    expect(find.text('hello'), findsOneWidget);
    expect(find.text('how are you?'), findsNothing);

    api.hold!.complete();
    await settle(tester);
    expect(find.text('hello'), findsOneWidget);
    expect(find.text('how are you?'), findsOneWidget);
  });

  // The merge keeps a message newer than the fetched page ("it arrived
  // during the fetch"). A remembered newest message the server has erased
  // since (a one-time exchange) must not ride on that rule.
  testWidgets('a remembered message the server no longer has is gone once '
      'the fresh page arrives, even the newest one', (tester) async {
    api.texts = ['erased since', 'hello'];
    await visitOnce(tester);

    api.texts = ['hello'];
    api.hold = Completer<void>();
    await tester.pumpWidget(_chat());
    await tester.pump();
    await tester.pump();
    expect(find.text('erased since'), findsOneWidget);

    api.hold!.complete();
    await settle(tester);
    expect(find.text('erased since'), findsNothing);
    expect(find.text('hello'), findsOneWidget);
  });

  // The unread line is placed once, on the first page shown: a remembered
  // page does not hold the unread messages, so it is not used.
  testWidgets('a chat with unread messages waits for the fresh page', (
    tester,
  ) async {
    api.texts = ['hello'];
    await visitOnce(tester);

    api.texts = ['new one', 'hello'];
    api.hold = Completer<void>();
    await tester.pumpWidget(_chat(unread: 1));
    await tester.pump();
    await tester.pump();
    expect(find.byType(MessageThreadSkeleton), findsOneWidget);
    expect(find.text('hello'), findsNothing);

    api.hold!.complete();
    await settle(tester);
    expect(find.text('new one'), findsOneWidget);
    expect(find.text('1 unread message'), findsOneWidget);
  });
}

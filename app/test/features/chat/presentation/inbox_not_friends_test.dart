// A chat with someone who is no longer a friend is read only: the server
// refuses sends (Reacti is friends-only), so the composer is replaced by a
// line saying why.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/features/chat/data/chat_realtime_service.dart';
import 'package:reacti_app/features/chat/data/rx_get_inbox_message/rx.dart';
import 'package:reacti_app/features/chat/model/inbox_response.dart';
import 'package:reacti_app/features/chat/presentation/inbox_screen.dart';
import 'package:reacti_app/features/chat/presentation/widget/send_message_widget.dart';
import 'package:reacti_app/helpers/di.dart';
import 'package:reacti_app/helpers/navigation_service.dart';
import 'package:reacti_app/networks/api_access.dart' as api_access;
import 'package:rxdart/subjects.dart';

import '../../../support/fake_chat_realtime_service.dart';
import '../../../support/test_storage.dart';

/// Loads an empty, unblocked conversation with the given [canMessage].
class _InboxRx extends GetInboxMessageRx {
  _InboxRx(this.canMessage)
    : super(
        empty: InboxResponse(),
        dataFetcher: BehaviorSubject<InboxResponse>(),
      );

  final bool? canMessage;

  @override
  Future<bool> getInboxMessage({
    required int id,
    int? before,
    int? limit,
  }) async {
    isBlocked = false;
    handleSuccessWithReturn(
      InboxResponse(
        success: true,
        data: Data(isBlocked: false, canMessage: canMessage, chat: []),
      ),
    );
    return true;
  }
}

void main() {
  late GetInboxMessageRx originalGetInbox;
  late ChatRealtimeService Function() originalFactory;

  setUp(() async {
    await initTestGetStorage();
    initTestSecureStorage();
    await appData.write(kKeyUserId, 1);
    await appData.write(kKeyTourAttachSeen, true);
    await appData.write(kKeyTourOneTimeSeen, true);
    originalGetInbox = api_access.getInboxMessageRx;
    originalFactory = chatRealtimeServiceFactory;
    chatRealtimeServiceFactory = () => FakeChatRealtimeService();
  });

  tearDown(() {
    api_access.getInboxMessageRx = originalGetInbox;
    chatRealtimeServiceFactory = originalFactory;
  });

  Future<void> open(WidgetTester tester, bool? canMessage) async {
    api_access.getInboxMessageRx = _InboxRx(canMessage);
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(375, 812),
        minTextAdapt: true,
        builder:
            (context, _) => MaterialApp(
              navigatorKey: NavigationService.navigatorKey,
              home: const InboxScreen(
                id: 42,
                roomId: 99,
                name: 'Alice',
                image: '',
              ),
            ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('no longer friends: no composer, and a line saying why', (
    tester,
  ) async {
    await open(tester, false);

    expect(find.byType(SendMessageWidget), findsNothing);
    expect(
      find.text("You are no longer friends, so you can't send messages here."),
      findsOneWidget,
    );
  });

  testWidgets('friends: the composer is there', (tester) async {
    await open(tester, true);

    expect(find.byType(SendMessageWidget), findsOneWidget);
  });

  testWidgets('an older server that does not say: the composer stays', (
    tester,
  ) async {
    await open(tester, null);

    expect(find.byType(SendMessageWidget), findsOneWidget);
  });
}

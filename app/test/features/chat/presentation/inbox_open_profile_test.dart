// In a 1:1 chat, tapping the name or photo in the header opens the friend's
// profile, the way WhatsApp opens the contact info.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/features/chat/data/chat_realtime_service.dart';
import 'package:reacti_app/features/chat/data/rx_get_inbox_message/rx.dart';
import 'package:reacti_app/features/chat/model/inbox_response.dart';
import 'package:reacti_app/features/chat/presentation/inbox_screen.dart';
import 'package:reacti_app/features/profile/presentation/friend_profile_screen.dart';
import 'package:reacti_app/helpers/di.dart';
import 'package:reacti_app/helpers/navigation_service.dart';
import 'package:reacti_app/networks/api_access.dart' as api_access;
import 'package:rxdart/subjects.dart';

import '../../../support/fake_chat_realtime_service.dart';
import '../../../support/fake_public_profile_service.dart';
import '../../../support/test_storage.dart';

/// Loads an empty, unblocked conversation.
class _EmptyGetInboxMessageRx extends GetInboxMessageRx {
  _EmptyGetInboxMessageRx()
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
    handleSuccessWithReturn(
      InboxResponse(success: true, data: Data(isBlocked: false, chat: [])),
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
    // Tips already seen: the attach tip's overlay would eat the tap.
    await appData.write(kKeyTourAttachSeen, true);
    await appData.write(kKeyTourOneTimeSeen, true);
    originalGetInbox = api_access.getInboxMessageRx;
    originalFactory = chatRealtimeServiceFactory;
    api_access.getInboxMessageRx = _EmptyGetInboxMessageRx();
    chatRealtimeServiceFactory = () => FakeChatRealtimeService();
  });

  tearDown(() {
    api_access.getInboxMessageRx = originalGetInbox;
    chatRealtimeServiceFactory = originalFactory;
  });

  Future<void> drain(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('tapping the chat name opens that friend\'s profile', (
    tester,
  ) async {
    final profiles = FakePublicProfileService.install();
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
    await drain(tester);

    await tester.tap(find.byKey(const Key('inbox-title-open-profile')));
    await drain(tester);

    expect(find.byType(FriendProfileScreen), findsOneWidget);
    expect(profiles.asked, [42], reason: 'the friend\'s user id');
  });
}

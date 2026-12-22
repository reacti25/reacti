// Tests for saveAndRegisterFcmToken — the FCM token-refresh handler.
//
// FCM rotates tokens; without re-registering the rotated token the backend
// keeps pushing to a dead token and notifications silently stop until the next
// login. These pin: the token is always cached locally, and it is re-registered
// with the backend ONLY when there is a session to register it against (logged
// in + a stored device id), never while logged out.

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/analytics/analytics_service.dart';
import 'package:reacti_app/analytics/events.dart';
import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/features/profile/data/rx_add_token/rx.dart';
import 'package:reacti_app/helpers/di.dart';
import 'package:reacti_app/helpers/notification_route.dart';
import 'package:reacti_app/helpers/notification_services.dart';
import 'package:reacti_app/networks/api_access.dart' as api_access;
import 'package:rxdart/subjects.dart';

import '../support/fake_analytics_service.dart';
import '../support/test_storage.dart';

/// Records each backend re-registration so the test can assert whether — and
/// with what args — a rotated token was posted.
class _FakeAddTokenRx extends AddTokenRx {
  _FakeAddTokenRx() : super(empty: {}, dataFetcher: BehaviorSubject<Map>());

  final calls = <({String deviceId, String token})>[];

  @override
  Future<bool> addToken({
    required String deviceId,
    required String token,
  }) async {
    calls.add((deviceId: deviceId, token: token));
    return true;
  }
}

void main() {
  late _FakeAddTokenRx fake;
  late AddTokenRx original;

  setUp(() async {
    await initTestGetStorage();
    await appData.erase();
    original = api_access.addTokenRx;
    fake = _FakeAddTokenRx();
    api_access.addTokenRx = fake;
  });

  tearDown(() => api_access.addTokenRx = original);

  test('caches the token locally regardless of session', () async {
    await saveAndRegisterFcmToken('new-token');

    expect(appData.read(kKeyFCMToken), 'new-token');
  });

  test(
    're-registers with the backend when logged in with a device id',
    () async {
      await appData.write(kKeyDeviceID, 'device-1');
      await appData.write(kKeyIsLoggedIn, true);

      await saveAndRegisterFcmToken('rotated-token');

      expect(fake.calls, hasLength(1));
      expect(fake.calls.single.deviceId, 'device-1');
      expect(fake.calls.single.token, 'rotated-token');
    },
  );

  test('does not hit the backend when logged out', () async {
    await appData.write(kKeyDeviceID, 'device-1');
    await appData.write(kKeyIsLoggedIn, false);

    await saveAndRegisterFcmToken('rotated-token');

    expect(fake.calls, isEmpty);
    expect(appData.read(kKeyFCMToken), 'rotated-token'); // still cached
  });

  test('does not hit the backend when there is no device id', () async {
    await appData.write(kKeyIsLoggedIn, true);

    await saveAndRegisterFcmToken('rotated-token');

    expect(fake.calls, isEmpty);
  });

  group('the chat on screen', () {
    tearDown(() => openChatKey = null);

    test('a push for the open chat draws no banner, others still do', () {
      openChatKey = 'single:7';
      expect(isForOpenChat({'type': 'chat_1to1', 'roomId': '7'}), isTrue);
      expect(isForOpenChat({'type': 'chat_1to1', 'roomId': '8'}), isFalse);
      expect(isForOpenChat({'type': 'chat_group', 'roomId': '7'}), isFalse);
      expect(isForOpenChat({'type': 'friend_request'}), isFalse);
    });

    test('with no chat open every push draws its banner', () {
      expect(isForOpenChat({'type': 'chat_1to1', 'roomId': '7'}), isFalse);
    });

    test(
      'on iPhone, opening and leaving a chat tells the native side',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        const channel = MethodChannel('reacti/notifications');
        final calls = <MethodCall>[];
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return null;
        });
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        addTearDown(() {
          debugDefaultTargetPlatformOverride = null;
          messenger.setMockMethodCallHandler(channel, null);
        });

        await setOpenChat('group:5');
        expect(openChatKey, 'group:5');
        await setOpenChat(null);
        expect(openChatKey, isNull);

        expect(calls.map((c) => [c.method, c.arguments]), [
          ['openChat', 'group:5'],
          ['openChat', null],
        ]);
      },
    );

    test('a failing tray never stops a chat from opening', () async {
      // No plugin behind the channel in a test: the clear throws, is caught.
      await setOpenChat('single:7');
      expect(openChatKey, 'single:7');
    });
  });

  group('each push kind has its own Android channel', () {
    test('a listed kind uses its own channel', () {
      for (final kind in kAndroidKindChannels.keys) {
        expect(androidChannelOf({'kind': kind}), kind);
      }
    });

    test('an unknown or missing kind uses the fallback', () {
      expect(androidChannelOf({'kind': 'new_kind'}), kAndroidPushChannelId);
      expect(androidChannelOf({}), kAndroidPushChannelId);
    });
  });

  group('a tapped push is counted', () {
    late FakeAnalyticsService analytics;

    setUp(() {
      analytics = FakeAnalyticsService();
      if (locator.isRegistered<AnalyticsService>()) {
        locator.unregister<AnalyticsService>();
      }
      locator.registerSingleton<AnalyticsService>(analytics);
    });

    tearDown(() => locator.unregister<AnalyticsService>());

    test('with the kind the server sent', () {
      trackPushOpened({'type': 'chat_1to1', 'kind': 'reactions'});
      expect(
        analytics.propsOf(Events.pushOpened)![Props.pushKind],
        'reactions',
      );
    });

    test('as unknown from a server that sends no kind', () {
      trackPushOpened({'type': 'chat_1to1'});
      expect(analytics.propsOf(Events.pushOpened)![Props.pushKind], 'unknown');
    });
  });
}

// Tests for trading a Google or Apple proof for a Reacti session
// (social_login.dart, start_session.dart).

import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/analytics/analytics_service.dart';
import 'package:reacti_app/analytics/events.dart';
import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/features/auth/data/social_login.dart';
import 'package:reacti_app/features/auth/data/social_proof.dart';
import 'package:reacti_app/helpers/di.dart';
import 'package:reacti_app/networks/auth_token_store.dart';
import 'package:reacti_app/networks/dio/dio.dart';

import '../../../support/fake_analytics_service.dart';
import '../../../support/test_storage.dart';

/// Answers every request with [status] and [body], or no connection when
/// [offline], and keeps the last request.
class _FakeServer implements HttpClientAdapter {
  _FakeServer(this.body, {this.status = 200, this.offline = false});

  final Object? body;
  final int status;
  final bool offline;

  /// The last request the app made.
  RequestOptions? request;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    request = options;
    if (offline) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'offline',
      );
    }
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// The server's envelope around [data].
Map<String, dynamic> _ok(Map<String, dynamic> data) => {
  'success': true,
  'message': 'ok',
  'code': 200,
  'data': data,
};

/// The data of a logged-in answer.
Map<String, dynamic> _session() => {
  'id': 7,
  'first_name': 'Maya',
  'token': 'session-token',
  'signup_required': false,
};

/// A proof as Apple gives it the first time.
const _apple = SocialProof(
  provider: SocialProvider.apple,
  idToken: 'apple-token',
  authorizationCode: 'apple-code',
  firstName: 'Maya',
  lastName: 'Levi',
);

/// A proof as Google gives it.
const _google = SocialProof(
  provider: SocialProvider.google,
  idToken: 'google-token',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeAnalyticsService analytics;

  setUp(() async {
    await initTestGetStorage();
    initTestSecureStorage();
    await appData.erase();
    analytics = FakeAnalyticsService();
    if (locator.isRegistered<AnalyticsService>()) {
      locator.unregister<AnalyticsService>();
    }
    locator.registerSingleton<AnalyticsService>(analytics);
  });
  tearDown(() => locator.unregister<AnalyticsService>());

  /// Puts [server] behind the app's HTTP client.
  _FakeServer use(_FakeServer server) {
    DioSingleton.instance.dio = Dio(BaseOptions(baseUrl: 'https://test/api'))
      ..httpClientAdapter = server;
    return server;
  }

  test('a known account is logged in', () async {
    final server = use(_FakeServer(_ok(_session())));

    final result = await socialLogin(_google);

    expect(result, isA<SocialSignedIn>());
    expect(server.request?.path, '/social-login');
    // Nothing optional is sent when it is not known.
    expect(server.request?.data, {
      'provider': 'google',
      'id_token': 'google-token',
    });
    expect(AuthTokenStore.instance.token, 'session-token');
    expect(appData.read(kKeyIsLoggedIn), isTrue);
    expect(appData.read(kKeyUserId), 7);
    // The report is sent beside the login, so give it a moment.
    await pumpEventQueue();
    expect(
      analytics.propsOf(Events.loginResult),
      allOf(
        containsPair(Props.result, 'success'),
        containsPair(Props.method, 'google'),
      ),
    );
    expect(analytics.countOf(Events.signupCompleted), 0);
  });

  test("Apple's one-time code goes along", () async {
    final server = use(_FakeServer(_ok(_session())));

    await socialLogin(_apple);

    expect(
      server.request?.data,
      containsPair('authorization_code', 'apple-code'),
    );
  });

  test("Apple's name goes along, for the @name the server suggests", () async {
    final server = use(_FakeServer(_ok({'signup_required': true})));

    await socialLogin(_apple);

    expect(
      server.request?.data,
      allOf(
        containsPair('first_name', 'Maya'),
        containsPair('last_name', 'Levi'),
      ),
    );
  });

  test('a one-letter name from Apple is left out', () async {
    final server = use(_FakeServer(_ok({'signup_required': true})));

    await socialLogin(
      const SocialProof(
        provider: SocialProvider.apple,
        idToken: 'apple-token',
        firstName: 'M',
        lastName: 'L',
      ),
    );

    expect(server.request?.data, {
      'provider': 'apple',
      'id_token': 'apple-token',
    });
  });

  test('a new person is asked for the rest, and is not logged in', () async {
    use(
      _FakeServer(
        _ok({
          'signup_required': true,
          'first_name': 'Dana',
          'last_name': 'Cohen',
          'username': '@dana_cohen',
        }),
      ),
    );

    final result = await socialLogin(_google);

    expect(
      result,
      isA<SocialNeedsDetails>()
          .having((r) => r.firstName, 'firstName', 'Dana')
          .having((r) => r.lastName, 'lastName', 'Cohen')
          // The @ is the field's own prefix, so it is taken off here.
          .having((r) => r.username, 'username', 'dana_cohen'),
    );
    expect(AuthTokenStore.instance.token, isNot('session-token'));
    expect(appData.read(kKeyIsLoggedIn), isNot(true));
    await pumpEventQueue();
    expect(analytics.countOf(Events.registerStarted), 1);
  });

  test("the phone's own name fills in when the server has none", () async {
    use(_FakeServer(_ok({'signup_required': true})));

    final result = await socialLogin(_apple);

    expect(
      result,
      isA<SocialNeedsDetails>()
          .having((r) => r.firstName, 'firstName', 'Maya')
          .having((r) => r.lastName, 'lastName', 'Levi')
          .having((r) => r.username, 'username', isNull),
    );
  });

  test('the details open a new account', () async {
    final server = use(_FakeServer(_ok(_session())));

    final result = await socialLogin(
      _google,
      details: const SocialDetails(
        firstName: 'Maya',
        username: 'maya',
        dateOfBirth: '2000-01-31',
      ),
    );

    expect(result, isA<SocialSignedIn>());
    expect(server.request?.data, {
      'provider': 'google',
      'id_token': 'google-token',
      'first_name': 'Maya',
      'username': 'maya',
      'date_of_birth': '2000-01-31',
    });
    await pumpEventQueue();
    expect(
      analytics.propsOf(Events.signupCompleted),
      containsPair(Props.method, 'google'),
    );
    expect(analytics.countOf(Events.loginResult), 0);
  });

  test("a refusal shows the server's own words", () async {
    use(
      _FakeServer({
        'success': false,
        'message': 'Please log in with your password.',
        'code': 409,
      }, status: 409),
    );

    final result = await socialLogin(_google);

    expect(
      result,
      isA<SocialLoginFailed>().having(
        (r) => r.message,
        'message',
        'Please log in with your password.',
      ),
    );
    expect(AuthTokenStore.instance.token, isNot('session-token'));
    await pumpEventQueue();
    expect(analytics.propsOf(Events.loginResult)?[Props.result], 'failure');
  });

  test('a refused sign-up is not counted as a failed login', () async {
    use(_FakeServer({'success': false, 'message': 'No.'}, status: 429));

    await socialLogin(
      _google,
      details: const SocialDetails(
        firstName: 'Maya',
        username: 'maya',
        dateOfBirth: '2000-01-31',
      ),
    );
    await pumpEventQueue();

    expect(analytics.countOf(Events.loginResult), 0);
  });

  test('no connection says so', () async {
    use(_FakeServer(null, offline: true));

    final result = await socialLogin(_google);

    expect(
      result,
      isA<SocialLoginFailed>().having(
        (r) => r.message,
        'message',
        contains('Check your connection'),
      ),
    );
  });

  test('an answer without a token or a question is a failure', () async {
    use(_FakeServer(_ok({'id': 7})));

    final result = await socialLogin(_google);

    expect(
      result,
      isA<SocialLoginFailed>().having(
        (r) => r.message,
        'message',
        'Something went wrong. Please try again.',
      ),
    );
    expect(appData.read(kKeyIsLoggedIn), isNot(true));
  });
}

// Unit tests for InviteService (Feature 5): its pure helpers, and the invite
// lookup that tells "no such invite" apart from "no answer".

import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/analytics/analytics_service.dart';
import 'package:reacti_app/analytics/events.dart';
import 'package:reacti_app/features/invite/data/invite_service.dart';
import 'package:reacti_app/helpers/di.dart';
import 'package:reacti_app/networks/dio/dio.dart';

import '../../support/fake_analytics_service.dart';

/// A server that answers each request with the next scripted step and counts
/// the requests. A step is an HTTP status with its JSON body, or null for a
/// request that never gets through.
class _FakeServer implements HttpClientAdapter {
  _FakeServer(this.steps);

  final List<(int, Object?)?> steps;

  /// How many requests arrived.
  int requests = 0;

  /// The last request, to check what was asked.
  RequestOptions? request;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    request = options;
    final step = steps[requests++];
    if (step == null) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'offline',
      );
    }
    return ResponseBody.fromString(
      jsonEncode(step.$2),
      step.$1,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// The server's answer for a known invite.
const (int, Object?) _found = (
  200,
  {
    'success': true,
    'data': {'id': 7, 'first_name': 'Dana', 'last_name': 'Levi'},
  },
);

/// The server's answer for an invite that does not exist.
const (int, Object?) _notFound = (
  404,
  {'success': false, 'message': 'Invite not found', 'data': null},
);

void main() {
  final service = InviteService()..lookupRetryDelay = Duration.zero;

  group('resolveInviter', () {
    late FakeAnalyticsService analytics;

    setUp(() {
      analytics = FakeAnalyticsService();
      if (locator.isRegistered<AnalyticsService>()) {
        locator.unregister<AnalyticsService>();
      }
      locator.registerSingleton<AnalyticsService>(analytics);
    });
    tearDown(() => locator.unregister<AnalyticsService>());

    /// Puts a server with these [steps] behind the app's HTTP client.
    _FakeServer serve(List<(int, Object?)?> steps) {
      final server = _FakeServer(steps);
      DioSingleton.instance.dio = Dio(BaseOptions(baseUrl: 'https://test/api'))
        ..httpClientAdapter = server;
      return server;
    }

    test('a known code gives the inviter', () async {
      final server = serve([_found]);

      final lookup = await service.resolveInviter('abc123');

      expect(lookup, isA<InviteFound>());
      expect((lookup as InviteFound).inviter.displayName, 'Dana Levi');
      expect(server.request?.path, '/invites/abc123');
      expect(server.requests, 1);
    });

    test('a 404 is "not found": no second try, nothing reported', () async {
      final server = serve([_notFound]);

      final lookup = await service.resolveInviter('abc123');

      expect(lookup, isA<InviteNotFound>());
      expect(server.requests, 1);
      expect(analytics.countOf(Events.inviteLookupFailed), 0);
    });

    test('a request that fails once is tried again and succeeds', () async {
      final server = serve([null, _found]);

      final lookup = await service.resolveInviter('abc123');

      expect(lookup, isA<InviteFound>());
      expect(server.requests, 2);
      expect(analytics.countOf(Events.inviteLookupFailed), 0);
    });

    test(
      'two failures give "failed" and one report, without the code',
      () async {
        final server = serve([null, null]);

        final lookup = await service.resolveInviter('abc123');

        expect(lookup, isA<InviteLookupFailed>());
        expect(server.requests, 2);
        expect(analytics.countOf(Events.inviteLookupFailed), 1);
        final props = analytics.propsOf(Events.inviteLookupFailed)!;
        expect(props, containsPair(Props.reason, 'connectionError'));
        expect(props.containsKey(Props.httpStatus), isFalse);
        expect(props.values.join(' '), isNot(contains('abc123')));
      },
    );

    test('a server error is "failed", reported with its status', () async {
      serve([
        (503, {'message': 'down'}),
        (503, {'message': 'down'}),
      ]);

      final lookup = await service.resolveInviter('abc123');

      expect(lookup, isA<InviteLookupFailed>());
      expect(
        analytics.propsOf(Events.inviteLookupFailed),
        allOf(
          containsPair(Props.reason, 'badResponse'),
          containsPair(Props.httpStatus, 503),
        ),
      );
    });

    test(
      'an answer that cannot be read is "failed", not "not found"',
      () async {
        serve([
          (200, {'data': 'not an inviter'}),
          (
            200,
            {
              'data': {'id': 'seven'},
            },
          ),
        ]);

        final lookup = await service.resolveInviter('abc123');

        expect(lookup, isA<InviteLookupFailed>());
        expect(
          analytics.propsOf(Events.inviteLookupFailed),
          containsPair(Props.reason, 'badBody'),
        );
      },
    );
  });

  group('linkFor', () {
    test(
      'builds an /i/{code} link on the API host (not the dead reacti.app)',
      () {
        final link = service.linkFor('abc123');
        expect(link, endsWith('/i/abc123'));
        expect(link, isNot(contains('reacti.app')));
        expect(link, isNot(contains('/api')));
      },
    );
  });

  group('codeFromInput', () {
    test('extracts the code from a full share link', () {
      expect(service.codeFromInput('https://reacti.app/i/abc123'), 'abc123');
    });

    test('extracts from a bare host link', () {
      expect(service.codeFromInput('reacti.app/i/xyz789'), 'xyz789');
    });

    test('accepts a bare code', () {
      expect(service.codeFromInput('deadbeef01'), 'deadbeef01');
    });

    test('trims surrounding whitespace', () {
      expect(service.codeFromInput('  code42  '), 'code42');
    });

    test('returns null for empty or junk input', () {
      expect(service.codeFromInput(''), isNull);
      expect(service.codeFromInput('   '), isNull);
      expect(service.codeFromInput('not a code!'), isNull);
    });
  });
}

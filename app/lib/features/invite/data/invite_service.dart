import 'package:dio/dio.dart';

import '../../../analytics/analytics_buckets.dart';
import '../../../analytics/analytics_locator.dart';
import '../../../analytics/events.dart';
import '../../../networks/dio/dio.dart';
import '../../../networks/endpoints.dart';
import '../model/inviter.dart';

/// What looking up an invite code came to.
///
/// Three answers, because "the server says no such invite" and "we never got
/// an answer" are different things to tell a person: the first is final, the
/// second is worth another try.
sealed class InviteLookup {
  const InviteLookup();
}

/// The code belongs to [inviter].
final class InviteFound extends InviteLookup {
  /// Creates the found answer for [inviter].
  const InviteFound(this.inviter);

  /// Who sent the invite.
  final Inviter inviter;
}

/// The server answered that no such invite exists (HTTP 404).
final class InviteNotFound extends InviteLookup {
  /// Creates the not-found answer.
  const InviteNotFound();
}

/// No usable answer came back (no connection, a timeout, another status, a
/// body that could not be read). Says nothing about whether the code is valid.
final class InviteLookupFailed extends InviteLookup {
  /// Creates the failed answer caused by [error].
  const InviteLookupFailed(this.error);

  /// What went wrong, kept only to name its kind in the failure report.
  final Object error;
}

/// Client seam for personal invites (Feature 5).
///
/// Kept provider-agnostic — callers only ever deal in the opaque code and the
/// `reacti.app/i/{code}` link — so a paid deferred-deep-link provider (Branch /
/// Adjust / …) can be added later as configuration, not surgery (DECISION D4).
///
/// The mutable [instance] is the seam tests swap with a fake.
class InviteService {
  /// The shared instance (swappable in tests).
  static InviteService instance = InviteService();

  /// The shareable link for [code], on the same host as the API (so a staging
  /// build links to staging.reacti.io and prod to reacti.io) — never the dead
  /// reacti.app. The backend serves a landing page at `/i/{code}`.
  String linkFor(String code) => '$siteRoot/i/$code';

  /// The website this build talks to: the API address without its `/api` end.
  /// Also the link to share when a personal invite link is not there yet, so
  /// a staging build never hands out the live site.
  String get siteRoot => url.replaceFirst(RegExp(r'/api/?$'), '');

  /// How long a failed lookup waits before its one retry. A field so tests
  /// can set it to zero.
  Duration lookupRetryDelay = const Duration(milliseconds: 600);

  /// Mint (or fetch) the caller's reusable invite code; null on failure.
  Future<String?> mintCode() async {
    try {
      final res = await postHttp(EndPoints.mintInvite());
      if (res.statusCode == 200) {
        return (res.data['data']?['code']) as String?;
      }
    } catch (_) {
      // Swallow — the caller shows a soft failure, never blocks the user.
    }
    return null;
  }

  /// Resolve [code] to the inviter's public profile.
  ///
  /// A failed lookup is tried once more after [lookupRetryDelay]: the first
  /// request sent at the moment a link brings the app back to the front can
  /// fail on the phone without ever reaching the server. Only a failure that
  /// survives the retry is reported, so one hiccup stays quiet.
  Future<InviteLookup> resolveInviter(String code) async {
    final first = await _lookUpOnce(code);
    if (first is! InviteLookupFailed) return first;

    await Future<void>.delayed(lookupRetryDelay);
    final second = await _lookUpOnce(code);
    if (second is InviteLookupFailed) _reportLookupFailure(second.error);
    return second;
  }

  /// One request for [code], sorted into the three answers.
  Future<InviteLookup> _lookUpOnce(String code) async {
    try {
      final res = await getHttp(EndPoints.resolveInvite(code));
      final body = res.data;
      final data = body is Map ? body['data'] : null;
      if (res.statusCode != 200 || data is! Map) {
        throw const FormatException('Unexpected invite lookup answer');
      }
      return InviteFound(Inviter.fromJson(Map<String, dynamic>.from(data)));
    } catch (error) {
      // Catches everything on purpose, a TypeError from a body of the wrong
      // shape included: whatever broke, the honest answer is "failed". Only a
      // 404 from the server means the invite is not there.
      if (error is DioException && error.response?.statusCode == 404) {
        return const InviteNotFound();
      }
      return InviteLookupFailed(error);
    }
  }

  /// Reports a lookup that failed twice, so the cause can be found later.
  ///
  /// Names the kind of [error] only: never the invite code, the address or
  /// any part of an answer.
  void _reportLookupFailure(Object error) {
    final dioError = error is DioException ? error : null;
    analytics.track(Events.inviteLookupFailed, {
      Props.reason: dioError?.type.name ?? 'badBody',
      Props.errorType: errorTypeFromError(error),
      Props.httpStatus: dioError?.response?.statusCode,
    });
  }

  /// Connect (befriend the inviter) via [code]; returns the inviter id or null.
  Future<int?> connect(String code) async {
    try {
      final res = await postHttp(EndPoints.connectInvite(code));
      if (res.statusCode == 200) {
        return (res.data['data']?['inviter_id']) as int?;
      }
    } catch (_) {}
    return null;
  }

  /// Extracts an invite code from pasted [input]: a `reacti.app/i/{code}` link
  /// (or any URL containing `/i/{code}`) or a bare alphanumeric code. Null when
  /// nothing usable is found.
  String? codeFromInput(String input) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;

    final inLink = RegExp(r'/i/([A-Za-z0-9]+)').firstMatch(trimmed);
    if (inLink != null) return inLink.group(1);

    if (RegExp(r'^[A-Za-z0-9]+$').hasMatch(trimmed)) return trimmed;
    return null;
  }
}

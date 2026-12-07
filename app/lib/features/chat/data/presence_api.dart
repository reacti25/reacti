import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../networks/auth_token_store.dart';
import '../../../networks/dio/dio.dart';
import '../../../networks/endpoints.dart';

/// What the caller may see of a friend: online now, or when last seen
/// (null when hidden or unknown).
typedef Presence = ({bool online, DateTime? lastSeenAt});

/// "online", "last seen" and "typing…" calls. All fire-and-forget: none of
/// them may ever disturb a chat, so every failure is swallowed.
class PresenceApi {
  PresenceApi._();

  /// Says this app is open ([online]) or has been left.
  static Future<void> report(bool online) =>
      _quiet(() => postHttp(EndPoints.presence(), {'online': online}));

  /// What the caller may see of friend [userId], or null on failure.
  static Future<Presence?> of(int userId) async {
    try {
      final data = (await getHttp(EndPoints.presenceOf(userId))).data['data'];
      final seen = data['last_seen_at'];
      return (
        online: data['online'] == true,
        lastSeenAt: seen is String ? DateTime.tryParse(seen)?.toLocal() : null,
      );
    } catch (_) {
      return null;
    }
  }

  /// Tells friend [userId], or every member of [groupId], that we are typing.
  static Future<void> typing({int? userId, int? groupId}) => _quiet(
    () => postHttp(
      groupId != null
          ? EndPoints.groupTyping(groupId)
          : EndPoints.chatTyping(userId!),
    ),
  );

  /// Saves the privacy choices: [lastSeen] is `friends` or `nobody`,
  /// [online] is `friends` or `same`. Returns whether it saved.
  static Future<bool> savePrivacy(String lastSeen, String online) async {
    try {
      final res = await putHttp(EndPoints.presencePrivacy(), {
        'last_seen': lastSeen,
        'online': online,
      });
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  static Future<void> _quiet(Future<Object?> Function() call) async {
    try {
      await call();
    } catch (_) {}
  }
}

/// Reports online when the app opens and every minute while it stays open,
/// and offline when it goes to the background, as WhatsApp's "online".
/// Only while signed in. Only `paused` counts as leaving (as the app lock),
/// so a system sheet or the camera does not flicker "online" off.
class PresenceReporter with WidgetsBindingObserver {
  Timer? _beat;

  /// Starts reporting for the life of the app.
  static PresenceReporter start() {
    final reporter = PresenceReporter();
    WidgetsBinding.instance.addObserver(reporter);
    reporter._online();
    return reporter;
  }

  void _online() {
    _beat?.cancel();
    _send(true);
    _beat = Timer.periodic(const Duration(seconds: 60), (_) => _send(true));
  }

  void _send(bool online) {
    if ((AuthTokenStore.instance.token ?? '').isEmpty) return;
    PresenceApi.report(online);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _beat?.cancel();
      _beat = null;
      _send(false);
    } else if (state == AppLifecycleState.resumed && _beat == null) {
      _online();
    }
  }
}

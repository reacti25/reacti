import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/presence_api.dart';

/// How long one "typing" signal shows; the sender repeats it every
/// [kTypingResend] while still typing.
const kTypingShowFor = Duration(seconds: 5);

/// How often a typing sender repeats the signal.
const kTypingResend = Duration(seconds: 3);

/// The line under a chat's title, as WhatsApp words it: "typing…" (or
/// "Dana is typing…" in a group), "online", "last seen today at 14:02",
/// "last seen yesterday at 09:15", "last seen 3/12/2026 at 20:41", or null
/// when there is nothing to show. [now] is injectable for tests.
///
/// [clock] writes the time of day; a screen passes the phone's own style
/// ([clockTime], "9:15 PM" or "21:15") so the line matches the times on
/// the bubbles. Without it the time is written as "21:15".
String? presenceLine({
  String? typingName,
  bool typing = false,
  bool online = false,
  DateTime? lastSeenAt,
  DateTime? now,
  String Function(DateTime time)? clock,
}) {
  if (typing) {
    return (typingName ?? '').isEmpty ? 'typing…' : '$typingName is typing…';
  }
  if (online) return 'online';
  if (lastSeenAt == null) return null;
  final today = now ?? DateTime.now();
  final day = DateTime(lastSeenAt.year, lastSeenAt.month, lastSeenAt.day);
  final daysAgo =
      DateTime(today.year, today.month, today.day).difference(day).inDays;
  final time =
      clock?.call(lastSeenAt) ??
      '${lastSeenAt.hour.toString().padLeft(2, '0')}:'
          '${lastSeenAt.minute.toString().padLeft(2, '0')}';
  if (daysAgo <= 0) return 'last seen today at $time';
  if (daysAgo == 1) return 'last seen yesterday at $time';
  return 'last seen ${lastSeenAt.day}/${lastSeenAt.month}/${lastSeenAt.year} '
      'at $time';
}

/// The live line under an open chat's title: a friend's online / last seen
/// (asked every 30s), or who is typing. Screens feed it the realtime events
/// they already receive.
class PeerPresence extends ChangeNotifier {
  /// [fetch] is injectable for tests; defaults to [PresenceApi.of].
  PeerPresence({Future<Presence?> Function(int userId)? fetch})
    : _fetch = fetch ?? PresenceApi.of;

  final Future<Presence?> Function(int userId) _fetch;
  Presence? _presence;
  String? _typingName;
  bool _typing = false;
  Timer? _poll;
  Timer? _typingOff;

  /// The line to show, or null; [clock] writes its time of day (see
  /// [presenceLine]).
  String? line({String Function(DateTime time)? clock}) => presenceLine(
    typing: _typing,
    typingName: _typingName,
    online: _presence?.online ?? false,
    lastSeenAt: _presence?.lastSeenAt,
    clock: clock,
  );

  /// Starts asking for friend [userId]'s online / last seen, now and every
  /// 30 seconds while the chat is open.
  void watch(int userId) {
    Future<void> ask() async {
      final p = await _fetch(userId);
      if (p == null || _disposed) return;
      _presence = p;
      notifyListeners();
    }

    ask();
    _poll = Timer.periodic(const Duration(seconds: 30), (_) => ask());
  }

  /// Someone ([name] in a group, null in a 1:1 chat) is typing.
  void typing([String? name]) {
    _typing = true;
    _typingName = name;
    _seenNow();
    _typingOff?.cancel();
    _typingOff = Timer(kTypingShowFor, () {
      _typing = false;
      if (!_disposed) notifyListeners();
    });
    notifyListeners();
  }

  /// A message from them arrived: they stopped typing and are online.
  void messageArrived() {
    _typingOff?.cancel();
    _typing = false;
    _seenNow();
    notifyListeners();
  }

  /// Anyone typing or sending is in the app right now. Only flips a 1:1
  /// friend we already know the presence of, so a hidden "online" stays
  /// hidden.
  void _seenNow() {
    final p = _presence;
    if (p != null && (p.online || p.lastSeenAt != null)) {
      _presence = (online: true, lastSeenAt: p.lastSeenAt);
    }
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _poll?.cancel();
    _typingOff?.cancel();
    super.dispose();
  }
}

/// Sends "typing" at most once every [kTypingResend] while the composer
/// text keeps changing, as WhatsApp does.
class TypingSignal {
  /// [send] posts the signal; [clock] is injectable for tests.
  TypingSignal(this.send, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  /// Posts one "typing" signal.
  final void Function() send;
  final DateTime Function() _clock;
  DateTime? _last;

  /// Call on every composer change; [text] empty means nothing to signal.
  void changed(String text) {
    if (text.trim().isEmpty) return;
    final now = _clock();
    if (_last != null && now.difference(_last!) < kTypingResend) return;
    _last = now;
    send();
  }
}

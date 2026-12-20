// "online", "last seen" and "typing…", worded and timed as in WhatsApp.

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/presentation/widget/peer_presence.dart';

void main() {
  group('presenceLine', () {
    final now = DateTime(2026, 12, 7, 18, 30);

    test('typing wins, then online', () {
      expect(presenceLine(typing: true, online: true), 'typing…');
      expect(presenceLine(typing: true, typingName: 'Dana'), 'Dana is typing…');
      expect(presenceLine(typing: true, typingName: ''), 'typing…');
      expect(presenceLine(online: true), 'online');
    });

    test('last seen today, yesterday, or on a date', () {
      String? at(DateTime t) => presenceLine(lastSeenAt: t, now: now);
      expect(at(DateTime(2026, 12, 7, 9, 5)), 'last seen today at 09:05');
      expect(at(DateTime(2026, 12, 6, 23, 59)), 'last seen yesterday at 23:59');
      expect(at(DateTime(2026, 12, 3, 20, 41)), 'last seen 3/12/2026 at 20:41');
    });

    test('a screen can write the time in the phone\'s own clock style', () {
      final line = presenceLine(
        lastSeenAt: DateTime(2026, 12, 7, 22, 4),
        now: now,
        clock: (_) => '10:04 PM',
      );

      expect(line, 'last seen today at 10:04 PM');
    });

    test('hidden or unknown shows nothing', () {
      expect(presenceLine(), isNull);
    });
  });

  group('PeerPresence', () {
    test('asks now and every 30s, and stops when closed', () {
      fakeAsync((async) {
        var asks = 0;
        final peer = PeerPresence(
          fetch: (_) async {
            asks++;
            return (online: true, lastSeenAt: null);
          },
        );
        peer.watch(5);
        async.flushMicrotasks();
        expect(peer.line(), 'online');
        async.elapse(const Duration(seconds: 61));
        expect(asks, 3);
        peer.dispose();
        async.elapse(const Duration(seconds: 60));
        expect(asks, 3);
      });
    });

    test('typing shows for a few seconds, then online; a message ends it', () {
      fakeAsync((async) {
        final peer = PeerPresence(
          fetch:
              (_) async => (
                online: false,
                lastSeenAt: DateTime(2026, 12, 7, 9),
              ),
        );
        peer.watch(5);
        async.flushMicrotasks();

        expect(peer.line(), startsWith('last seen'));
        peer.typing();
        expect(peer.line(), 'typing…');
        // Someone typing is in the app: online once the signal fades.
        async.elapse(kTypingShowFor);
        expect(peer.line(), 'online');

        peer.typing();
        peer.messageArrived();
        expect(peer.line(), 'online');
        peer.dispose();
      });
    });

    test('a friend who hides everything never turns "online" from typing', () {
      fakeAsync((async) {
        final peer = PeerPresence(
          fetch: (_) async => (online: false, lastSeenAt: null),
        );
        peer.watch(5);
        async.flushMicrotasks();
        peer.messageArrived();
        expect(peer.line(), isNull);
        peer.dispose();
      });
    });
  });

  group('TypingSignal', () {
    test('sends at most once every few seconds, never for empty text', () {
      var now = DateTime(2026, 12, 7, 12);
      var sent = 0;
      final signal = TypingSignal(() => sent++, clock: () => now);

      signal.changed('   ');
      expect(sent, 0);
      signal.changed('h');
      signal.changed('hi');
      expect(sent, 1);
      now = now.add(kTypingResend);
      signal.changed('hi t');
      expect(sent, 2);
    });
  });
}

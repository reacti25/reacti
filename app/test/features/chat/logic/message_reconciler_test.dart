// Unit tests for the pure realtime message-reconciliation logic.
//
// `message_reconciler.dart` extracts the optimistic-message matching that
// previously lived inline inside the `onEvent` handlers of `InboxScreen`
// and `GroupInboxScreen`. These tests pin the behaviour so the refactor is
// provably behaviour-preserving: an incoming realtime message either
// replaces a matching optimistic local entry in place or is prepended.

import 'package:reacti_app/features/chat/logic/message_reconciler.dart';
import 'package:reacti_app/features/chat/model/inbox_response.dart';
import 'package:reacti_app/features/chat/model/group_inbox_response.dart' as gm;
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('confirmSentChat', () {
    final now = DateTime.utc(2026, 10, 30, 12);
    final local = Chat(id: 1700000000001, text: 'hi', isLocal: true);

    test('takes the server id and a send time, and stops being local', () {
      final sent = confirmSentChat(local, serverId: 42, nowUtc: now);
      expect(sent.id, 42);
      expect(sent.sentAtUtc, now);
      expect(sent.isLocal, isFalse);
      expect(sent.text, 'hi');
    });

    test('keeps the temp id when the reply carried no id', () {
      expect(confirmSentChat(local, serverId: null, nowUtc: now).id, local.id);
    });

    test('keeps a send time it already had', () {
      final earlier = DateTime.utc(2026, 10, 30, 11);
      final dated = local.copyWith(sentAtUtc: earlier);
      expect(
        confirmSentChat(dated, serverId: 42, nowUtc: now).sentAtUtc,
        earlier,
      );
    });
  });

  group('confirmSentMessage (group)', () {
    final now = DateTime.utc(2026, 11, 12, 12);
    final local = gm.Message(id: 1700000000001, text: 'hi', isLocal: true);

    test('takes the server id and a send time, and stops being local', () {
      final sent = confirmSentMessage(local, serverId: 42, nowUtc: now);
      expect(sent.id, 42);
      expect(sent.sentAtUtc, now);
      expect(sent.isLocal, isFalse);
      expect(sent.text, 'hi');
    });

    test('keeps the temp id when the reply carried no id', () {
      expect(
        confirmSentMessage(local, serverId: null, nowUtc: now).id,
        local.id,
      );
    });

    test('keeps a send time it already had', () {
      final earlier = DateTime.utc(2026, 11, 12, 11);
      final dated = local.copyWith(sentAtUtc: earlier);
      expect(
        confirmSentMessage(dated, serverId: 42, nowUtc: now).sentAtUtc,
        earlier,
      );
    });

    test('a late echo of the same message replaces it, not doubles it', () {
      final sent = confirmSentMessage(local, serverId: 42, nowUtc: now);
      final echo = gm.Message(id: 42, text: 'hi', sentAtUtc: now);
      expect(reconcileGroupMessage([sent], echo), hasLength(1));
    });
  });

  group('nextOptimisticId', () {
    test('ids made in the same microsecond are still all different', () {
      // A photo batch makes its bubbles in one tight loop; a fast phone runs
      // two rounds of it inside one microsecond (staging 1211).
      final frozen = DateTime.now().add(const Duration(days: 1));
      final ids = [for (var i = 0; i < 30; i++) nextOptimisticId(now: frozen)];

      expect(ids.toSet(), hasLength(30));
      expect(ids, [...ids]..sort(), reason: 'later bubbles get later ids');
    });

    test('an id reads as a temporary one, never as a server id', () {
      final pending = Chat(id: nextOptimisticId());
      // Kept by a re-sync only because it counts as not yet confirmed.
      expect(mergeInboxThread([pending], [Chat(id: 7)]), contains(pending));
    });
  });

  group('a gallery batch of 3 photos, caption on the last', () {
    // Newest first, as the screens hold them; temp ids above 1e12.
    List<Chat> pending() => [
      for (final n in [3, 2, 1])
        Chat(
          id: 1700000000000000 + n,
          senderId: 7,
          mediaType: 'image',
          text: n == 3 ? 'trip' : '',
          localPath: '/tmp/p$n.jpg',
          isLocal: true,
        ),
    ];
    Chat echo(int n) => Chat(
      id: 100 + n,
      senderId: 7,
      mediaType: 'image',
      text: n == 3 ? 'trip' : null,
    );

    test('each echo lands on its own photo, in order', () {
      var list = pending();
      for (final n in [1, 2, 3]) {
        list = reconcileInboxMessage(list, echo(n));
      }
      expect(list.map((c) => c.id), [103, 102, 101]);
      expect(list.map((c) => c.localPath), [
        '/tmp/p3.jpg',
        '/tmp/p2.jpg',
        '/tmp/p1.jpg',
      ]);
    });

    test('an echo that arrives twice does not take another photo', () {
      var list = reconcileInboxMessage(pending(), echo(1));
      list = reconcileInboxMessage(list, echo(1));
      expect(list.length, 3);
      expect(list.where((c) => c.id == 101).length, 1);
    });

    test('the group screen matches the same way', () {
      var list = [
        for (final c in pending())
          gm.Message(
            id: c.id,
            senderId: 7,
            mediaType: 'image',
            text: c.text,
            localPath: c.localPath,
            isLocal: true,
          ),
      ];
      for (final n in [1, 2, 3, 1]) {
        final e = echo(n);
        list = reconcileGroupMessage(
          list,
          gm.Message(id: e.id, senderId: 7, mediaType: 'image', text: e.text),
        );
      }
      expect(list.map((m) => m.id), [103, 102, 101]);
      expect(list.first.localPath, '/tmp/p3.jpg');
    });
  });

  group('reconcileInboxMessage', () {
    test(
      'matching optimistic text entry is replaced in place, length unchanged',
      () {
        // An optimistic local text message awaiting server confirmation.
        final optimistic = Chat(
          id: 1700000000001,
          senderId: 7,
          text: 'hello there',
          isLocal: true,
          localPath: '/tmp/local.txt',
        );
        // The confirmed server message for that same send.
        final incoming = Chat(
          id: 42,
          senderId: 7,
          text: 'hello there',
          mediaType: null,
        );

        final result = reconcileInboxMessage([optimistic], incoming);

        // The entry is reconciled in place — no growth, no insert.
        expect(result.length, 1);
        expect(result[0].id, 42);
        expect(result[0].isLocal, false);
        // The local file is preserved as a placeholder.
        expect(result[0].localPath, '/tmp/local.txt');
      },
    );

    test('no optimistic match inserts the incoming message at index 0', () {
      // A normal already-confirmed message, not optimistic.
      final existing = Chat(id: 10, senderId: 7, text: 'old message');
      final incoming = Chat(id: 99, senderId: 7, text: 'brand new');

      final result = reconcileInboxMessage([existing], incoming);

      // Length grows by one and the new message lands at the head.
      expect(result.length, 2);
      expect(result[0].id, 99);
      expect(result[1].id, 10);
    });

    test(
      'confirmed entry with identical content is not matched — inserted instead',
      () {
        // Same sender and text, but a normal id and isLocal:false: this is
        // an already-confirmed message and must NOT be treated optimistic.
        final confirmed = Chat(
          id: 55,
          senderId: 7,
          text: 'duplicate text',
          isLocal: false,
        );
        final incoming = Chat(id: 56, senderId: 7, text: 'duplicate text');

        final result = reconcileInboxMessage([confirmed], incoming);

        // Not merged — both messages remain, incoming at the head.
        expect(result.length, 2);
        expect(result[0].id, 56);
        expect(result[1].id, 55);
        expect(result[1].isLocal, false);
      },
    );

    test(
      'temporary id above 1e12 is treated as optimistic without isLocal',
      () {
        // isLocal defaults to false, but the temp id alone marks it optimistic.
        final tempIdEntry = Chat(
          id: 1700000000002,
          senderId: 7,
          text: 'sent fast',
          localPath: '/tmp/fast.txt',
        );
        final incoming = Chat(id: 70, senderId: 7, text: 'sent fast');

        final result = reconcileInboxMessage([tempIdEntry], incoming);

        expect(result.length, 1);
        expect(result[0].id, 70);
        expect(result[0].localPath, '/tmp/fast.txt');
      },
    );

    test('media message matches another media message of same type', () {
      final optimistic = Chat(
        id: 1700000000003,
        senderId: 7,
        mediaType: 'image',
        isLocal: true,
        localPath: '/tmp/photo.jpg',
      );
      final incoming = Chat(id: 80, senderId: 7, mediaType: 'image');

      final result = reconcileInboxMessage([optimistic], incoming);

      expect(result.length, 1);
      expect(result[0].id, 80);
      expect(result[0].mediaType, 'image');
      expect(result[0].localPath, '/tmp/photo.jpg');
    });

    test('sender-id mismatch prevents a match', () {
      final optimistic = Chat(
        id: 1700000000004,
        senderId: 7,
        text: 'hi',
        isLocal: true,
      );
      // Same text, different sender — must not merge.
      final incoming = Chat(id: 90, senderId: 8, text: 'hi');

      final result = reconcileInboxMessage([optimistic], incoming);

      expect(result.length, 2);
      expect(result[0].id, 90);
    });

    test('media-type mismatch prevents a match', () {
      final optimistic = Chat(
        id: 1700000000005,
        senderId: 7,
        mediaType: 'image',
        isLocal: true,
      );
      // Same sender, but the server message is a video — no match.
      final incoming = Chat(id: 91, senderId: 7, mediaType: 'video');

      final result = reconcileInboxMessage([optimistic], incoming);

      expect(result.length, 2);
      expect(result[0].id, 91);
    });

    test(
      'text-vs-text exact trimmed comparison must differ to skip a match',
      () {
        final optimistic = Chat(
          id: 1700000000006,
          senderId: 7,
          text: 'one',
          isLocal: true,
        );
        // Different text content — no match despite both being text messages.
        final incoming = Chat(id: 92, senderId: 7, text: 'two');

        final result = reconcileInboxMessage([optimistic], incoming);

        expect(result.length, 2);
        expect(result[0].id, 92);
      },
    );

    test('replyTo falls back to the optimistic entry when server omits it', () {
      // The optimistic entry carried a reply; the server event does not.
      final optimistic = Chat(
        id: 1700000000007,
        senderId: 7,
        text: 'reply body',
        isLocal: true,
        replyTo: ReplyTo(id: 5, text: 'quoted'),
      );
      final incoming = Chat(id: 93, senderId: 7, text: 'reply body');

      final result = reconcileInboxMessage([optimistic], incoming);

      expect(result.length, 1);
      // The kept reply is the fallback from the optimistic entry.
      expect(result[0].replyTo, isNotNull);
      expect(result[0].replyTo!.id, 5);
    });

    test('input list is not mutated', () {
      final optimistic = Chat(
        id: 1700000000008,
        senderId: 7,
        text: 'x',
        isLocal: true,
      );
      final input = [optimistic];
      final incoming = Chat(id: 94, senderId: 7, text: 'x');

      reconcileInboxMessage(input, incoming);

      // The caller's list is untouched — still the original optimistic entry.
      expect(input.length, 1);
      expect(input[0].id, 1700000000008);
    });
  });

  group('reconcileGroupMessage', () {
    test(
      'matching optimistic text entry is replaced in place, length unchanged',
      () {
        final optimistic = gm.Message(
          id: 1700000000001,
          senderId: 3,
          text: 'group hello',
          isLocal: true,
          localPath: '/tmp/gm.txt',
        );
        final incoming = gm.Message(id: 21, senderId: 3, text: 'group hello');

        final result = reconcileGroupMessage([optimistic], incoming);

        expect(result.length, 1);
        expect(result[0].id, 21);
        expect(result[0].isLocal, false);
        expect(result[0].localPath, '/tmp/gm.txt');
      },
    );

    test('no optimistic match inserts the incoming message at index 0', () {
      final existing = gm.Message(id: 11, senderId: 3, text: 'old');
      final incoming = gm.Message(id: 88, senderId: 3, text: 'new');

      final result = reconcileGroupMessage([existing], incoming);

      expect(result.length, 2);
      expect(result[0].id, 88);
      expect(result[1].id, 11);
    });

    test(
      'echo of an id already adopted from the send response refreshes in place',
      () {
        // Group reaction: the screen adopts the real id from the send response
        // and re-syncs the thread; the send echo then arrives carrying the
        // same id. It must not become a second copy of the reaction.
        final adopted = gm.Message(
          id: 99,
          senderId: 3,
          mediaType: 'video',
          messageType: 'reaction',
          localPath: '/tmp/reaction.mp4',
        );
        final older = gm.Message(id: 11, senderId: 3, text: 'old');
        final echo = gm.Message(
          id: 99,
          senderId: 3,
          file: 'https://example.invalid/reaction.mp4',
          mediaType: 'video',
          messageType: 'reaction',
        );

        final result = reconcileGroupMessage([adopted, older], echo);

        expect(result.length, 2);
        expect(result[0].id, 99);
        expect(result[0].file, 'https://example.invalid/reaction.mp4');
        expect(result[0].localPath, '/tmp/reaction.mp4');
        expect(result[1].id, 11);
      },
    );

    test(
      'confirmed entry with identical content is not matched — inserted instead',
      () {
        final confirmed = gm.Message(
          id: 60,
          senderId: 3,
          text: 'same content',
          isLocal: false,
        );
        final incoming = gm.Message(id: 61, senderId: 3, text: 'same content');

        final result = reconcileGroupMessage([confirmed], incoming);

        expect(result.length, 2);
        expect(result[0].id, 61);
        expect(result[1].id, 60);
      },
    );

    test(
      'temporary id above 1e12 is treated as optimistic without isLocal',
      () {
        final tempIdEntry = gm.Message(
          id: 1700000000002,
          senderId: 3,
          text: 'fast group send',
          localPath: '/tmp/gfast.txt',
        );
        final incoming = gm.Message(
          id: 71,
          senderId: 3,
          text: 'fast group send',
        );

        final result = reconcileGroupMessage([tempIdEntry], incoming);

        expect(result.length, 1);
        expect(result[0].id, 71);
        expect(result[0].localPath, '/tmp/gfast.txt');
      },
    );

    test('media message matches another media message of same type', () {
      final optimistic = gm.Message(
        id: 1700000000003,
        senderId: 3,
        mediaType: 'video',
        isLocal: true,
        localPath: '/tmp/clip.mp4',
      );
      final incoming = gm.Message(id: 81, senderId: 3, mediaType: 'video');

      final result = reconcileGroupMessage([optimistic], incoming);

      expect(result.length, 1);
      expect(result[0].id, 81);
      expect(result[0].localPath, '/tmp/clip.mp4');
    });

    test('sender-id mismatch prevents a match', () {
      final optimistic = gm.Message(
        id: 1700000000004,
        senderId: 3,
        text: 'hey',
        isLocal: true,
      );
      final incoming = gm.Message(id: 95, senderId: 4, text: 'hey');

      final result = reconcileGroupMessage([optimistic], incoming);

      expect(result.length, 2);
      expect(result[0].id, 95);
    });

    test('media-type mismatch prevents a match', () {
      final optimistic = gm.Message(
        id: 1700000000005,
        senderId: 3,
        mediaType: 'image',
        isLocal: true,
      );
      final incoming = gm.Message(id: 96, senderId: 3, mediaType: 'video');

      final result = reconcileGroupMessage([optimistic], incoming);

      expect(result.length, 2);
      expect(result[0].id, 96);
    });

    test(
      'text-vs-text exact trimmed comparison must differ to skip a match',
      () {
        final optimistic = gm.Message(
          id: 1700000000006,
          senderId: 3,
          text: 'alpha',
          isLocal: true,
        );
        final incoming = gm.Message(id: 97, senderId: 3, text: 'beta');

        final result = reconcileGroupMessage([optimistic], incoming);

        expect(result.length, 2);
        expect(result[0].id, 97);
      },
    );

    test('input list is not mutated', () {
      final optimistic = gm.Message(
        id: 1700000000007,
        senderId: 3,
        text: 'y',
        isLocal: true,
      );
      final input = [optimistic];
      final incoming = gm.Message(id: 98, senderId: 3, text: 'y');

      reconcileGroupMessage(input, incoming);

      expect(input.length, 1);
      expect(input[0].id, 1700000000007);
    });
  });

  // A send can report failure for a message the server saved. The "Not
  // sent" bubble must give way to the saved copy, or a retry sends it twice.
  group('mergeInboxThread and a message marked not sent', () {
    Chat failed() => Chat(
      id: 1765000000000,
      senderId: 1,
      text: 'hello',
      mediaType: 'text',
      isLocal: true,
      sendFailed: true,
    );
    Chat mine(int id, String text) =>
        Chat(id: id, senderId: 1, text: text, mediaType: 'text');

    test('it stays when the server has no copy of it', () {
      final result = mergeInboxThread(
        [failed(), mine(7, 'hello')],
        [mine(7, 'hello')],
      );
      expect(result.map((c) => c.id), [1765000000000, 7]);
    });

    test('it gives way to the copy the server saved after all', () {
      final result = mergeInboxThread(
        [failed(), mine(7, 'earlier')],
        [mine(8, 'hello'), mine(7, 'earlier')],
      );
      expect(result.map((c) => c.id), [8, 7]);
    });

    test('a message still on its way is never dropped for a look-alike', () {
      final sending = failed().copyWith(sendFailed: false);
      final result = mergeInboxThread(
        [sending, mine(7, 'earlier')],
        [mine(8, 'hello'), mine(7, 'earlier')],
      );
      expect(result.map((c) => c.id), [1765000000000, 8, 7]);
    });
  });

  group('mergeInboxThread (re-entry / reload)', () {
    test('adopts the fresh server list even after a stale one was shown', () {
      // The bug: screen first shows a stale fetch (missing the just-sent
      // message), then the fresh fetch arrives. The merge must end on the
      // fresh list so the message is no longer hidden.
      final stale = [Chat(id: 10, senderId: 7, text: 'old')];
      final fresh = [
        Chat(id: 11, senderId: 7, text: 'my new message'),
        Chat(id: 10, senderId: 7, text: 'old'),
      ];

      final result = mergeInboxThread(stale, fresh);

      expect(result.map((c) => c.id), [11, 10]);
    });

    test(
      'keeps an in-flight optimistic entry the server does not have yet',
      () {
        final optimistic = Chat(
          id: 1700000000001,
          senderId: 7,
          text: 'uploading',
          isLocal: true,
        );
        final server = [Chat(id: 10, senderId: 7, text: 'old')];

        final result = mergeInboxThread([optimistic, ...server], server);

        // Optimistic stays at the head; server message follows; no loss.
        expect(result.length, 2);
        expect(result[0].id, 1700000000001);
        expect(result[1].id, 10);
      },
    );

    test('does not duplicate a confirmed message present on both sides', () {
      final current = [Chat(id: 11, senderId: 7, text: 'x')];
      final server = [Chat(id: 11, senderId: 7, text: 'x')];

      final result = mergeInboxThread(current, server);

      expect(result.length, 1);
      expect(result[0].id, 11);
    });
  });

  group('mergeInboxThread keeps live messages newer than the fetch', () {
    // A live message (id 12) arrived while a fetch was in flight; the fetch's
    // snapshot (newest 11) predates it and must not erase it.
    test('keeps a live message newer than the snapshot', () {
      final current = [
        Chat(id: 12, senderId: 9, text: 'live'),
        Chat(id: 11, senderId: 7, text: 'x'),
      ];
      final snapshot = [Chat(id: 11, senderId: 7, text: 'x')];

      expect(mergeInboxThread(current, snapshot).map((c) => c.id), [12, 11]);
    });

    test('still drops an older message the server no longer has', () {
      final current = [
        Chat(id: 11, senderId: 7, text: 'x'),
        Chat(id: 10, senderId: 7, text: 'deleted'),
      ];
      final snapshot = [Chat(id: 11, senderId: 7, text: 'x')];

      expect(mergeInboxThread(current, snapshot).map((c) => c.id), [11]);
    });
  });

  group('mergeGroupThread keeps live messages newer than the fetch', () {
    test('keeps a live message newer than the snapshot', () {
      final current = [
        gm.Message(id: 12, senderId: 9, text: 'live'),
        gm.Message(id: 11, senderId: 7, text: 'x'),
      ];
      final snapshot = [gm.Message(id: 11, senderId: 7, text: 'x')];

      expect(mergeGroupThread(current, snapshot).map((m) => m.id), [12, 11]);
    });

    test('still drops an older message the server no longer has', () {
      final current = [
        gm.Message(id: 11, senderId: 7, text: 'x'),
        gm.Message(id: 10, senderId: 7, text: 'deleted'),
      ];
      final snapshot = [gm.Message(id: 11, senderId: 7, text: 'x')];

      expect(mergeGroupThread(current, snapshot).map((m) => m.id), [11]);
    });

    test('drops a newer one-timer the server left out: it is gone for '
        'this member (watched or erased)', () {
      final current = [
        gm.Message(id: 13, senderId: 9, isOneTime: true),
        gm.Message(id: 12, senderId: 9, text: 'live'),
      ];
      final snapshot = [gm.Message(id: 11, senderId: 9, text: 'fetched')];

      expect(mergeGroupThread(current, snapshot).map((m) => m.id), [12, 11]);
    });
  });

  group('mergeGroupThread (re-entry / reload)', () {
    test('adopts the fresh server list even after a stale one was shown', () {
      final stale = [gm.Message(id: 10, senderId: 7, text: 'old')];
      final fresh = [
        gm.Message(id: 11, senderId: 7, text: 'my new message'),
        gm.Message(id: 10, senderId: 7, text: 'old'),
      ];

      final result = mergeGroupThread(stale, fresh);

      expect(result.map((m) => m.id), [11, 10]);
    });

    test(
      'keeps an in-flight optimistic entry the server does not have yet',
      () {
        final optimistic = gm.Message(
          id: 1700000000001,
          senderId: 7,
          text: 'uploading',
          isLocal: true,
        );
        final server = [gm.Message(id: 10, senderId: 7, text: 'old')];

        final result = mergeGroupThread([optimistic, ...server], server);

        expect(result.length, 2);
        expect(result[0].id, 1700000000001);
        expect(result[1].id, 10);
      },
    );
  });

  group('appendOlderGroupThread (scroll-to-load-older)', () {
    test('appends the older page after the current newest-first list', () {
      final current = [
        gm.Message(id: 30, senderId: 7, text: 'newest'),
        gm.Message(id: 29, senderId: 7, text: 'next'),
      ];
      final older = [
        gm.Message(id: 28, senderId: 7, text: 'older a'),
        gm.Message(id: 27, senderId: 7, text: 'older b'),
      ];

      final result = appendOlderGroupThread(current, older);

      expect(result.map((m) => m.id), [30, 29, 28, 27]);
    });

    test(
      'drops messages already present (overlapping page, no duplicates)',
      () {
        final current = [
          gm.Message(id: 30, senderId: 7, text: 'newest'),
          gm.Message(id: 29, senderId: 7, text: 'next'),
        ];
        // Page overlaps id 29 and adds 28.
        final older = [
          gm.Message(id: 29, senderId: 7, text: 'next'),
          gm.Message(id: 28, senderId: 7, text: 'older'),
        ];

        final result = appendOlderGroupThread(current, older);

        expect(result.map((m) => m.id), [30, 29, 28]);
      },
    );

    test('an empty older page leaves the list unchanged', () {
      final current = [gm.Message(id: 30, senderId: 7, text: 'only')];

      final result = appendOlderGroupThread(current, []);

      expect(result.map((m) => m.id), [30]);
    });
  });

  group('isCursorGroupResponse (ordering discriminator)', () {
    test(
      'cursor response (has_more, no per_page) is cursor → not reversed',
      () {
        // Cursor mode pagination: has_more present, full-thread keys absent.
        final pg = gm.Pagination(hasMore: true);
        expect(isCursorGroupResponse(pg), isTrue);
      },
    );

    test('full-thread response (has_more=false + per_page) is NOT cursor', () {
      // Regression: full mode sends has_more=false AND per_page. It must be
      // treated as full-thread (reversed), else a just-sent message renders off
      // the top of the reversed list and appears to vanish until re-entry.
      final pg = gm.Pagination(hasMore: false, perPage: 100000, total: 12);
      expect(isCursorGroupResponse(pg), isFalse);
    });

    test('ancient response with no pagination is NOT cursor', () {
      expect(isCursorGroupResponse(null), isFalse);
    });
  });

  group('appendOlderInboxThread (1:1 scroll-to-load-older)', () {
    test('appends the older page after the current newest-first list', () {
      final current = [
        Chat(id: 30, senderId: 7, text: 'newest'),
        Chat(id: 29, senderId: 7, text: 'next'),
      ];
      final older = [
        Chat(id: 28, senderId: 7, text: 'older a'),
        Chat(id: 27, senderId: 7, text: 'older b'),
      ];

      final result = appendOlderInboxThread(current, older);

      expect(result.map((c) => c.id), [30, 29, 28, 27]);
    });

    test('drops messages already present (overlapping page, no dupes)', () {
      final current = [
        Chat(id: 30, senderId: 7, text: 'newest'),
        Chat(id: 29, senderId: 7, text: 'next'),
      ];
      final older = [
        Chat(id: 29, senderId: 7, text: 'next'),
        Chat(id: 28, senderId: 7, text: 'older'),
      ];

      final result = appendOlderInboxThread(current, older);

      expect(result.map((c) => c.id), [30, 29, 28]);
    });

    test('an empty older page leaves the list unchanged', () {
      final current = [Chat(id: 30, senderId: 7, text: 'only')];

      expect(appendOlderInboxThread(current, []).map((c) => c.id), [30]);
    });
  });

  group('isCursorInboxResponse (1:1 ordering discriminator)', () {
    test(
      'cursor response (has_more, no per_page) is cursor → not reversed',
      () {
        expect(isCursorInboxResponse(Pagination(hasMore: true)), isTrue);
      },
    );

    test('full-thread response (has_more=false + per_page) is NOT cursor', () {
      final pg = Pagination(hasMore: false, perPage: 100000, total: 12);
      expect(isCursorInboxResponse(pg), isFalse);
    });

    test('ancient response with no pagination is NOT cursor', () {
      expect(isCursorInboxResponse(null), isFalse);
    });
  });

  group('parseRealtimeInboxChat', () {
    Map reactionEcho() => {
      'chat': {
        'id': 555,
        'sender_id': 7,
        'receiver_id': 9,
        'text': '',
        'file': 'https://example.invalid/reaction.mp4',
        'humanize_date': 'now',
        'is_blurred': 0,
        'media_type': 'video',
        'message_type': 'reaction',
        'sender': {
          'id': 7,
          'first_name': 'Bob',
          'last_name': 'B',
          'avatar': null,
        },
        'receiver': {
          'id': 9,
          'first_name': 'Alice',
          'last_name': 'A',
          'avatar': null,
        },
        'reply_to': null,
      },
    };

    test(
      'carries message_type so a received reaction is recognised as one — '
      'this gates the media sender on-play markWatched (the grey→green dot)',
      () {
        final chat = parseRealtimeInboxChat(reactionEcho());

        // The regression guard: without message_type the media sender never
        // marks the reaction watched, so the author dot never greens live.
        expect(chat.messageType, 'reaction');
        expect(chat.id, 555);
        expect(chat.senderId, 7);
        expect(chat.mediaType, 'video');
      },
    );

    test(
      'carries is_one_time, so a live one-time message is treated as one '
      '(dropping it here is what broke the first attempt at this feature)',
      () {
        final live = reactionEcho();
        (live['chat'] as Map)['is_one_time'] = true;

        expect(parseRealtimeInboxChat(live).oneTime, isTrue);
        expect(parseRealtimeInboxChat(reactionEcho()).oneTime, isFalse);
      },
    );

    test('coerces is_blurred (int/bool) to 1/0', () {
      final blurred = reactionEcho();
      (blurred['chat'] as Map)['is_blurred'] = true;
      expect(parseRealtimeInboxChat(blurred).isBlurred, 1);

      final unblurred = reactionEcho();
      (unblurred['chat'] as Map)['is_blurred'] = 0;
      expect(parseRealtimeInboxChat(unblurred).isBlurred, 0);
    });

    test('parses a nested reply_to when present', () {
      final withReply = reactionEcho();
      (withReply['chat'] as Map)['reply_to'] = {
        'id': 100,
        'sender_id': 9,
        'text': 'original',
        'file': 'https://example.invalid/photo.jpg',
        'media_type': 'image',
        'is_blurred': 1,
        'sender': null,
      };

      final chat = parseRealtimeInboxChat(withReply);

      expect(chat.replyTo, isNotNull);
      expect(chat.replyTo!.id, 100);
      expect(chat.replyTo!.mediaType, 'image');
    });
  });
}

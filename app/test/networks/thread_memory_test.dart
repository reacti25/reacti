// Tests for ThreadMemory, through GetInboxMessageRx (the group source mixes
// in the same code): a chat that was already seen opens onto its remembered
// page, and an answer for another chat never reaches the chat on screen.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/data/rx_get_inbox_message/api.dart';
import 'package:reacti_app/features/chat/data/rx_get_inbox_message/rx.dart';
import 'package:reacti_app/features/chat/model/inbox_response.dart';
import 'package:rxdart/subjects.dart';

/// Answers each chat with a page holding one message whose id is the chat's
/// id times ten plus the number of loads so far, so every page is told apart.
/// A load of the chat in [hold] waits for [release].
class _FakeApi implements GetInboxMessageApi {
  int loads = 0;
  int? hold;
  final Completer<void> release = Completer<void>();

  @override
  Future<InboxResponse> getInboxMessage({
    required int id,
    int? before,
    int? limit,
  }) async {
    final page = InboxResponse(data: Data(chat: [Chat(id: id * 10 + loads++)]));
    if (id == hold) await release.future;
    return page;
  }
}

void main() {
  late _FakeApi api;
  late GetInboxMessageRx rx;
  final empty = InboxResponse();

  /// The id of the one message in the page now on the stream (null: empty).
  int? onStream() => rx.dataFetcher.value.data?.chat?.single.id;

  setUp(() {
    api = _FakeApi();
    rx = GetInboxMessageRx(
      api: api,
      empty: empty,
      dataFetcher: BehaviorSubject<InboxResponse>(),
    );
  });

  test('a chat never seen opens onto the empty value (the skeleton)', () {
    expect(rx.open(7), isNull);
    expect(rx.dataFetcher.value, same(empty));
  });

  test('a chat seen before opens onto its remembered page', () async {
    rx.open(7);
    await rx.getInboxMessage(id: 7, limit: 20);
    rx.open(8);
    expect(onStream(), isNull, reason: 'chat 8 was never loaded');

    expect(rx.open(7)?.data?.chat?.single.id, 70);
    expect(onStream(), 70);
  });

  test('an answer for the chat just left is remembered, not shown in the '
      'chat now on screen', () async {
    api.hold = 7;
    rx.open(7);
    final slow = rx.getInboxMessage(id: 7, limit: 20);
    rx.open(8);
    await rx.getInboxMessage(id: 8, limit: 20);
    expect(onStream(), 81);

    api.release.complete();
    await slow;
    expect(onStream(), 81, reason: "chat 7's late answer stays off the stream");
    expect(rx.open(7)?.data?.chat?.single.id, 70);
  });

  test('a load before any screen is open still reaches the stream', () async {
    // Friends, search and the profile load a chat first and open it after.
    await rx.getInboxMessage(id: 7);
    expect(onStream(), 70);
  });

  test('an older page (before:) is not what gets remembered', () async {
    rx.open(7);
    await rx.getInboxMessage(id: 7, limit: 20);
    await rx.getInboxMessage(id: 7, before: 5, limit: 20);
    expect(rx.open(7)?.data?.chat?.single.id, 70);
  });

  test('forget drops one chat, forgetAll drops them all', () async {
    rx.open(7);
    await rx.getInboxMessage(id: 7, limit: 20);
    rx.open(8);
    await rx.getInboxMessage(id: 8, limit: 20);

    rx.forget(7);
    expect(rx.open(7), isNull);
    expect(rx.open(8), isNotNull);

    rx.forgetAll();
    expect(rx.open(8), isNull);
  });
}

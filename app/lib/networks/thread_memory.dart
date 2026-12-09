import 'rx_base.dart';

/// Remembers the last loaded page of each chat thread, so a chat that was
/// already seen opens onto its messages instead of a loading skeleton.
///
/// The 1:1 and the group thread each share one stream between all their
/// chats. This also keeps that stream to the chat on screen: an answer for
/// another chat (a slow one from the chat just left) is remembered but never
/// shown in the wrong chat.
///
/// Memory only: it is gone when the app closes, and [forgetAll] empties it
/// when the session ends.
// ponytail: unbounded map of small pages; cap it if a session ever opens
// thousands of chats.
mixin ThreadMemory<T> on RxResponseInt<T> {
  final Map<int, T> _pages = {};
  int? _onScreen;

  /// Makes thread [id] the one on screen and shows what is remembered of it,
  /// or [empty] (which the screen draws as its skeleton) when nothing is.
  /// Returns the remembered page it showed, if any.
  T? open(int id) {
    _onScreen = id;
    final page = _pages[id];
    dataFetcher.sink.add(page ?? empty);
    return page;
  }

  /// Whether an answer for thread [id] belongs on the stream. True until the
  /// first [open], for the callers that load a thread before its screen.
  bool isOnScreen(int id) => _onScreen == null || _onScreen == id;

  /// Keeps [page] as the newest page of thread [id].
  void remember(int id, T page) => _pages[id] = page;

  /// Drops what is remembered of thread [id]: the caller knows it is stale.
  void forget(int id) => _pages.remove(id);

  /// Drops every remembered page; the next person to sign in sees none.
  void forgetAll() {
    _pages.clear();
    _onScreen = null;
  }
}

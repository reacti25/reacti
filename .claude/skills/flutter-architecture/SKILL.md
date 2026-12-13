---
name: flutter-architecture
description: Where new Flutter code goes in Reacti (app/lib) and how to move old code toward it safely. Target for new code: API class plus repository returning typed results, a per-conversation controller with no BuildContext (like PeerPresence), one app-wide realtime connection that resyncs on reconnect, client message ids, no new global rx singletons. Load when adding a feature, data source, screen state, realtime handling or model in app/lib, when refactoring inbox_screen.dart or group_inbox_screen.dart, or when asked about state management.
---

# Flutter architecture for Reacti

Load `clean-code-standards` first (§3 small functions, §5 OOP only where it earns
its keep) and read `docs/conventions.md` (App section). This skill says where code
goes; it does not change those rules.

## Where the app is today (verify before you rely on it)

* **Data:** one `api.dart` + `rx.dart` pair per endpoint under
  `lib/features/<f>/data/rx_<name>/`. The `XApi` class is a singleton that calls Dio
  (`lib/networks/dio/dio.dart`) and returns decoded JSON or throws `Failure`. The `XRx`
  class (`RxResponseInt`, `lib/networks/rx_base.dart`) pushes the result onto a
  `BehaviorSubject`. All `XRx` instances are top-level mutable globals in
  `lib/networks/api_access.dart`.
* **State:** mostly `setState` inside large `StatefulWidget`s.
  `inbox_screen.dart` and `group_inbox_screen.dart` are about 1,700 to 1,800 lines each
  and own message lists, realtime handling and reconciliation.
* **Pure logic** already lives in `lib/features/<f>/logic/` with unit tests
  (`message_reconciler.dart`, `chat_list_logic.dart`, `pair_timeline.dart`).
* **Realtime:** `ChatRealtimeService` (`lib/features/chat/data/chat_realtime_service.dart`)
  is created once per screen through `chatRealtimeServiceFactory`; each screen opens
  its own Pusher connection.
* **Other mechanisms:** `get_it` (`locator`, `lib/helpers/di.dart`), `provider` for
  `AuthProvider` and `ThemeController`, `GetMaterialApp` for navigation and snackbars.
* **Optimistic messages** are matched by `isLocal == true` or a temporary id above
  `1000000000000` (see `message_reconciler.dart`).
* `docs/code-quality-backlog.md` §7 lists the overlap as HIGH, and
  `docs/enhancement-plan.md` EP8 is the consolidation item.

## Decision gate first

`docs/conventions.md` puts new state-management packages and new `provider`
registrations out of scope until EP8, and the standards say not to introduce a
second pattern without asking. So:

* The direction below uses **only Dart and the Flutter SDK** (`ChangeNotifier`,
  `ValueNotifier`, `Stream`, sealed classes). No Bloc, Riverpod, freezed, equatable,
  mocktail or other new package.
* Using it for a new feature, or moving an existing feature onto it, is a structural
  choice: get Achia's yes in plain words as part of a plan (for example: "New chat
  code will keep its data in a small helper object instead of inside the screen.
  Nothing changes for users. OK?"). Small, self-contained new classes that follow the
  `PeerPresence` precedent below need no separate ask.
* Multi-step migrations live on their own branch until all of it works (rules 4
  and 5); ask before the first merge into develop.

## Target direction for new code

Dependencies point one way: **widget, then controller or logic, then repository,
then API and networks.** Widgets never call Dio; repositories never import widgets;
controllers never take a `BuildContext`.

### 1. API class plus repository that returns a typed result

Keep the HTTP call in an API class (`data/`). Add a repository (`data/`) that turns
JSON into typed models (`model/`, using their `fromJson`) and returns a typed outcome
instead of pushing onto a global subject. Inject collaborators through the
constructor so tests pass a fake that `implements` the API class.

```dart
/// The result of a call that can fail in a way the UI must show.
sealed class Outcome<T> {
  const Outcome();
}

/// The call succeeded with [value].
final class Ok<T> extends Outcome<T> {
  const Ok(this.value);
  final T value;
}

/// The call failed; [message] is safe to show the user.
final class Err<T> extends Outcome<T> {
  const Err(this.message, {this.unauthorized = false});
  final String message;
  final bool unauthorized;
}

// The caller must handle both cases; the analyzer flags a missing one.
final text = switch (await repo.loadThread(chatId)) {
  Ok(:final value) => '${value.length} messages',
  Err(:final message) => message,
};
```

There is no such type in the app yet: add one shared definition the first time it is
needed (ponytail: not before), document it, and test it.

### 2. Per-conversation controller, no BuildContext

State for one open chat (messages, sending, typing, presence) belongs in a plain
class the screen creates in `initState` and disposes in `dispose`. The screen listens
(`ListenableBuilder`, `ValueListenableBuilder`) and renders; navigation, dialogs and
snackbars stay in the widget, triggered by what the controller exposes.

The precedent already in the app is `PeerPresence`
(`lib/features/chat/presentation/widget/peer_presence.dart`): a `ChangeNotifier` with
an injectable `fetch` function, no `BuildContext`, unit-testable without pumping a
widget. Pure decisions stay as top-level functions in `logic/` that the controller
calls (as `presenceLine` and `message_reconciler.dart` do). New controllers go in
`lib/features/<f>/logic/`, next to the logic they use.

### 3. One app-wide realtime connection, with resync

Target: one Pusher connection for the logged-in session; conversations subscribe and
unsubscribe their channels on it. Events sent while the socket was down are lost, so
on every reconnect the service asks each open conversation to **resync** (fetch
messages newer than the last one it holds) before applying new events. Keep a test
seam like `chatRealtimeServiceFactory` and a fake like
`test/support/fake_chat_realtime_service.dart`. Moving from per-screen to app-wide is
a migration step of its own (see below), not a side effect of a feature.

### 4. Client message ids

Target: the app generates an id per outgoing message (UUID-style, from
`Random.secure()`), sends it with the message, and the server echoes it in the
response and the broadcast, so reconciliation is an exact match and a retried send
cannot create a duplicate. This needs the backend to accept and echo the field, which
it does not do today. It is an API change, so:

* backend first, with the field optional and old apps unaffected, plus a Contract
  test (`backend/tests/Contract/`);
* then the app; the old temp-id matching stays until no supported app relies on it;
* release order is app first, then server (standards, Part 2).

### 5. No new global rx singletons

Do not add new entries to `lib/networks/api_access.dart` or new top-level mutable
instances. Inject through constructors. If a global test seam is truly needed, follow
the documented shape of the existing ones (a doc comment saying tests must restore it).

### 6. Typed models and JSON

* Parse with nullable types and explicit casts; a missing field is normal for realtime
  payloads and old servers.
* Dart 3 patterns validate and destructure in one step:
  `if (json case {'id': int id, 'message_type': String type}) { ... }`.
  A map pattern requires the key to be present: a nullable type does not match an
  absent key, so read optional keys with `json['key'] as String?`.
* Malformed data from the server should fail loudly in debug and be reported, not be
  silently dropped by an `if-case` filter.
* Prefer `switch` expressions over `if/else` chains on message types, and sealed
  classes where every case must be handled.

## Migrating old code without breaking the patent flow

The north star (silent front-camera reaction when a sealed message is opened) runs
through `receiver_message_widget.dart` (`_buildBlurPlaceholder`, `recordVideoSilently`),
`api_access.viewInboxImageRx` / `viewGroupFileRx` (mark-viewed), and
`api_access.sendMessageRx` / `sendGroupMessageRx` (reaction upload).

1. **Characterise first.** Before moving anything, the current behaviour must be
   pinned by tests: `test/features/chat/widget/patent_flow_interactive_test.dart`,
   `test/features/chat/presentation/inbox_screen_patent_flow_test.dart`,
   `group_inbox_screen_patent_flow_test.dart`, and `integration_test/patent_loop_test.dart`.
   Add tests for whatever else you are about to move.
2. **One seam at a time.** Move one responsibility (say, reconciliation, or presence)
   per PR. The old global keeps working until it has no readers; then delete it.
3. **If the patent harness swaps a global you are replacing**, update the harness in
   the same PR to swap the new seam, and keep the same three assertions: mark-viewed
   with the message id, then one recording, then one upload with `type: 'reaction'`
   and `replyToId` equal to the original message id.
4. **Behaviour stays identical.** Refactors change no user-visible behaviour; if a
   risky switch is unavoidable, a remote kill switch via `FeatureFlags`
   (`lib/helpers/feature_flags.dart`, off by default) is the precedent (`native_http`).
5. **Prove it:** lab green on the branch, then Achia's yes to merge, then a staging
   build she confirms, because any change on this path warrants an on-device check.

## Where things go (fits `docs/conventions.md`)

| Thing | Folder |
|---|---|
| HTTP call for one endpoint group | `lib/features/<f>/data/` |
| Repository (JSON to typed models, typed outcomes) | `lib/features/<f>/data/` |
| Typed response and domain models | `lib/features/<f>/model/` |
| Pure decisions and per-conversation controllers | `lib/features/<f>/logic/` |
| Screens and their sub-widgets | `lib/features/<f>/presentation/` and `.../widget/` |
| Cross-feature helpers (call status, secure screen) | `lib/helpers/` |
| Dio, endpoints, token store | `lib/networks/` |

Every new class gets tests (see `flutter-testing`) and the doc comments the standards
require.

Source: Adapted from flutter/agent-plugins skills/flutter-apply-architecture-best-practices, skills/dart-use-pattern-matching @ ff6d472 (BSD-3-Clause), and VeryGoodOpenSource/vgv-ai-flutter-plugin plugin/skills/layered-architecture @ bebd978 (MIT); changes: tailored to Reacti.

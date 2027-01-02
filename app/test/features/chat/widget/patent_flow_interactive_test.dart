// Locks the *interactive* trigger of the patent flow on the client.
//
// What the existing receiver_message_widget_test.dart covers: visual
// states (blur placeholder, reaction bubble, blur-sync). What this
// file adds: the actual call sequence fired when the user taps the
// blur placeholder.
//
// Sequence we expect, in order:
//
//   1. viewInboxImageRx.viewInboxImage(id: messageId) is called
//      → server flips is_viewed=true / is_blurred=false
//   2. reactionRecorder.record() is called
//      → silent 4-second front-camera clip
//   3. sendMessageRx.sendMessage(id: senderId, file: clip,
//        type: "reaction", replyToId: messageId) is called
//      → reaction message uploaded, chains back to the original
//
// If a future refactor of the widget breaks any link in that chain
// (forgets to call mark-viewed, skips the recording, forgets to set
// type:"reaction" or replyToId, etc.) this test goes red.
//
// We swap three globals with fakes:
//
//   - viewInboxImageRx  → captures the message id passed in
//   - sendMessageRx     → captures every argument so we can pin them
//   - reactionRecorder  → returns a canned XFile without touching
//                          the real camera platform channel
//
// The MaterialApp uses NavigationService.navigatorKey so the loading
// dialog opened by .waitingForSuccess() has a context to attach to.

import 'dart:io';

import 'package:reacti_app/common_widget/inbox_custom_network_image.dart';
import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/features/chat/data/pending_reactions.dart';
import 'package:reacti_app/features/chat/data/reaction_recorder/recorder.dart';
import 'package:reacti_app/features/chat/data/rx_send_message/rx.dart';
import 'package:reacti_app/features/chat/data/rx_view_inbox_image/rx.dart';
import 'package:reacti_app/features/chat/presentation/widget/receiver_message_widget.dart';
import 'package:reacti_app/features/tour/first_run_tour.dart';
import 'package:reacti_app/helpers/call_status.dart';
import 'package:reacti_app/helpers/di.dart';
import 'package:reacti_app/helpers/navigation_service.dart';
import 'package:reacti_app/helpers/video_controller_cache.dart';
import 'package:reacti_app/networks/api_access.dart' as api_access;
import 'package:camera/camera.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:rxdart/subjects.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import '../../../support/fake_video_player_platform.dart';
import '../../../support/test_storage.dart';

/// Fake viewInboxImageRx — captures the id and returns success
/// immediately. No HTTP, no real ViewInboxImageApi.
class _FakeViewInboxImageRx extends ViewInboxImageRx {
  _FakeViewInboxImageRx()
    : super(empty: {}, dataFetcher: BehaviorSubject<Map>());

  int callCount = 0;
  int? lastId;

  /// Shared call log, so a test can check mark-viewed ran before recording.
  List<String>? log;

  @override
  Future<bool> viewInboxImage({required int id}) async {
    callCount++;
    lastId = id;
    log?.add('mark-viewed');
    return true;
  }
}

/// Fake sendMessageRx — captures every argument the widget passes.
/// The patent-flow assertion is that `type` is "reaction" and
/// `replyToId` is the original message id.
class _FakeSendMessageRx extends SendMessageRx {
  _FakeSendMessageRx() : super(empty: {}, dataFetcher: BehaviorSubject<Map>());

  int callCount = 0;
  int? lastId;
  XFile? lastFile;
  String? lastType;
  int? lastReplyToId;
  int? lastMediaOffsetMs;

  /// What the send reports; false acts out an upload cut off on the way.
  bool succeeds = true;

  @override
  Future<bool> sendMessage({
    required int id,
    String? message,
    String? type,
    XFile? file,
    ProgressCallback? onSendProgress,
    int? replyToId,
    bool oneTime = false,
    int? mediaOffsetMs,
  }) async {
    callCount++;
    lastId = id;
    lastFile = file;
    lastType = type;
    lastReplyToId = replyToId;
    lastMediaOffsetMs = mediaOffsetMs;
    return succeeds;
  }
}

/// Fake recorder — returns a canned XFile without touching the
/// `camera` plugin's platform channels. The `duration` arg is
/// ignored so the test doesn't wait the real 4 seconds.
class _FakeReactionRecorder extends ReactionRecorder {
  int callCount = 0;

  /// Where the canned clip is; a test that resends it points this at a real
  /// file.
  String path = 'fake/reaction.mp4';

  /// Shared call log, so a test can check recording ran after mark-viewed.
  List<String>? log;

  /// How long the camera "took" to start; null acts out a recorder that
  /// cannot tell, as before the offset was measured.
  Duration? startDelay;

  @override
  Future<XFile?> record({
    Duration minDuration = const Duration(seconds: 4),
    Duration maxDuration = const Duration(seconds: 4),
    Future<void>? stopEarly,
  }) async {
    callCount++;
    log?.add('record');
    lastStartDelay = startDelay;
    return XFile(path);
  }
}

/// Wraps [child] in a [ScreenUtilInit] + [MaterialApp] tree.
///
/// The [MaterialApp] is given [NavigationService.navigatorKey] on purpose:
/// `.waitingForSuccess()` opens a loading dialog that resolves its context
/// from that key, so it must be wired or the tap chain throws.
Widget _wrap(Widget child) {
  return ScreenUtilInit(
    designSize: const Size(375, 812),
    minTextAdapt: true,
    builder:
        // GetMaterialApp, as in the app: the in-call toast (Get.snackbar) needs it.
        (context, _) => GetMaterialApp(
          // Crucial — waitingForSuccess() reads context from this key.
          navigatorKey: NavigationService.navigatorKey,
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
  );
}

void main() {
  late _FakeViewInboxImageRx fakeView;
  late _FakeSendMessageRx fakeSend;
  late _FakeReactionRecorder fakeRecorder;

  // Stash the production singletons so we can restore them after each
  // test — keeps the test file from leaking fake state into anything
  // that runs after it (defensive; flutter_test runs files in isolated
  // processes, but per-test setUp/tearDown is the safe habit).
  late ViewInboxImageRx originalView;
  late SendMessageRx originalSend;
  late ReactionRecorder originalRecorder;

  setUp(() async {
    // Represent a primed user (the demo primes every first-timer) so the F8c
    // just-in-time primer is skipped and the tap → capture path runs direct.
    await initTestGetStorage();
    await appData.write(kKeyCamMicPrimerShown, true);

    // Put the walkthrough back to its first-run state, so every case below runs
    // with the "Sealed" coach mark armed on the placeholder. The mark wraps the
    // patent path's only tap target; running the whole file through it is what
    // proves the wrapping stayed decorative.
    FirstRunTour.resetAll();

    originalView = api_access.viewInboxImageRx;
    originalSend = api_access.sendMessageRx;
    originalRecorder = reactionRecorder;

    fakeView = _FakeViewInboxImageRx();
    fakeSend = _FakeSendMessageRx();
    fakeRecorder = _FakeReactionRecorder();

    api_access.viewInboxImageRx = fakeView;
    api_access.sendMessageRx = fakeSend;
    reactionRecorder = fakeRecorder;
  });

  tearDown(() {
    api_access.viewInboxImageRx = originalView;
    api_access.sendMessageRx = originalSend;
    reactionRecorder = originalRecorder;
  });

  /// Pump the async chain forward. The loading dialog uses a
  /// CircularProgressIndicator which is an infinite animation, so
  /// pumpAndSettle() would hang; manual pump cycles instead.
  Future<void> drainAsync(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets(
    'tapping the blur placeholder fires mark-viewed, records, and uploads as a reaction',
    (tester) async {
      const messageId = 7;
      const senderUserId = 42;

      await tester.pumpWidget(
        _wrap(
          ReceiverMessageWidget(
            message: '',
            avatar: '',
            file: 'https://example.invalid/photo.jpg',
            fileType: 'image',
            isBlurred: true,
            messageId: messageId,
            userId: senderUserId,
            isGroup: false,
            onUnblur: () {},
            onReply: () {},
            onLongPress: (_) {},
          ),
        ),
      );
      await tester.pump();

      // The receiver's only entry point into the patent flow.
      await tester.tap(find.text('Tap to open'));
      await drainAsync(tester);

      // Leg 1 — mark-viewed.
      expect(
        fakeView.callCount,
        1,
        reason: 'mark-viewed should fire exactly once',
      );
      expect(
        fakeView.lastId,
        messageId,
        reason: 'mark-viewed must carry the original message id',
      );

      // Leg 2 — recording.
      expect(
        fakeRecorder.callCount,
        1,
        reason: 'recordVideoSilently must run after mark-viewed succeeds',
      );

      // Leg 3 — reaction upload.
      expect(
        fakeSend.callCount,
        1,
        reason: 'reaction must be sent exactly once',
      );
      expect(
        fakeSend.lastId,
        senderUserId,
        reason: 'reaction is sent TO the original sender (alice)',
      );
      expect(
        fakeSend.lastType,
        'reaction',
        reason: 'message_type must be "reaction", not "normal"',
      );
      expect(
        fakeSend.lastReplyToId,
        messageId,
        reason: 'reaction must chain back via reply_to_id',
      );
      expect(
        fakeSend.lastFile,
        isNotNull,
        reason: 'the recorded video file must be attached to the upload',
      );
    },
  );

  // The refreshed sealed card (visual refresh, Phase B) is an opaque card with
  // no image. This pins that redrawing it left the patent trigger intact:
  // a tap on the card itself still runs mark-viewed first, then the silent
  // recording, then the reaction upload.
  testWidgets('tapping the opaque sealed card runs mark-viewed, then records', (
    tester,
  ) async {
    final calls = <String>[];
    fakeView.log = calls;
    fakeRecorder.log = calls;

    await tester.pumpWidget(
      _wrap(
        ReceiverMessageWidget(
          message: '',
          avatar: '',
          firstName: 'Maya',
          file: 'https://example.invalid/photo.jpg',
          fileType: 'image',
          isBlurred: true,
          messageId: 7,
          userId: 42,
          onUnblur: () {},
          onReply: () {},
          onLongPress: (_) {},
        ),
      ),
    );
    await tester.pump();

    // Before the tap: the card and its label, no word about the reaction,
    // and no image.
    final card = find.byKey(const Key('sealed-media-card'));
    expect(card, findsOneWidget);
    expect(find.text('Tap to open'), findsOneWidget);
    expect(find.textContaining('Your reaction'), findsNothing);
    expect(find.byType(Image), findsNothing);

    await tester.tap(card);
    await drainAsync(tester);

    expect(calls, ['mark-viewed', 'record']);
    expect(fakeView.lastId, 7);
    expect(fakeSend.lastType, 'reaction');
    expect(fakeSend.lastReplyToId, 7);
    // Opened: the card is gone.
    expect(card, findsNothing);
  });

  // Watch together (plan step 1.2): the reaction says where its media was
  // when the camera really started. A photo has no timeline, so the number
  // is zero (already on screen) or negative (it appeared late), never more.
  testWidgets('the reaction upload carries where the photo was when the '
      'camera started', (tester) async {
    fakeRecorder.startDelay = const Duration(milliseconds: 150);

    await tester.pumpWidget(
      _wrap(
        ReceiverMessageWidget(
          message: '',
          avatar: '',
          firstName: 'Maya',
          file: 'https://example.invalid/photo.jpg',
          fileType: 'image',
          isBlurred: true,
          messageId: 7,
          userId: 42,
          onUnblur: () {},
          onReply: () {},
          onLongPress: (_) {},
        ),
      ),
    );
    await tester.pump();
    // Put the photo in the image cache, as the real open does, so the widget
    // sees it appear (a network image never loads in a widget test).
    final card = find.byKey(const Key('sealed-media-card'));
    final provider = InboxCustomNetworkImage.providerOf(
      tester.element(card),
      'https://example.invalid/photo.jpg',
    );
    final pixel = (await tester.runAsync(() => createTestImage()))!;
    final key = await provider.obtainKey(ImageConfiguration.empty);
    // An earlier test's open left this URL loading for ever; start clean.
    imageCache.clear();
    imageCache.clearLiveImages();
    imageCache.putIfAbsent(
      key,
      () => OneFrameImageStreamCompleter(
        SynchronousFuture(ImageInfo(image: pixel)),
      ),
    );
    addTearDown(imageCache.clear);

    await tester.tap(card);
    await drainAsync(tester);

    expect(fakeSend.lastType, 'reaction');
    expect(fakeSend.lastMediaOffsetMs, isNotNull);
    expect(fakeSend.lastMediaOffsetMs, lessThanOrEqualTo(0));
  });

  testWidgets('a recorder that cannot tell when it started sends no offset', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        ReceiverMessageWidget(
          message: '',
          avatar: '',
          firstName: 'Maya',
          file: 'https://example.invalid/photo.jpg',
          fileType: 'image',
          isBlurred: true,
          messageId: 8,
          userId: 42,
          onUnblur: () {},
          onReply: () {},
          onLongPress: (_) {},
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('sealed-media-card')));
    await drainAsync(tester);

    expect(fakeSend.lastType, 'reaction');
    expect(fakeSend.lastMediaOffsetMs, isNull);
  });

  // The opening zoom is drawing only: the recording must already be running
  // while the photo is still growing into place, and media that was open
  // before must not animate at all.
  testWidgets('the opening zoom does not hold back the recording', (
    tester,
  ) async {
    ReceiverMessageWidget photo({required bool sealed}) =>
        ReceiverMessageWidget(
          message: '',
          avatar: '',
          firstName: 'Maya',
          file: 'https://example.invalid/photo.jpg',
          fileType: 'image',
          isBlurred: sealed,
          messageId: 7,
          userId: 42,
          onUnblur: () {},
          onReply: () {},
          onLongPress: (_) {},
        );
    final zoom = find.byKey(const Key('opening-zoom'));

    await tester.pumpWidget(_wrap(photo(sealed: true)));
    await tester.pump();
    expect(zoom, findsNothing);

    await tester.tap(find.byKey(const Key('sealed-media-card')));
    await drainAsync(tester);

    // Recording and upload ran as always...
    expect(fakeView.lastId, 7);
    expect(fakeRecorder.callCount, 1);
    expect(fakeSend.lastType, 'reaction');
    // ...and the photo is on screen inside the zoom, which then ends.
    expect(
      find.descendant(of: zoom, matching: find.byType(InboxCustomNetworkImage)),
      findsOneWidget,
    );
    double scale() =>
        tester
            .widget<Transform>(
              find.descendant(of: zoom, matching: find.byType(Transform)).first,
            )
            .transform
            .getMaxScaleOnAxis();
    await tester.pump(ReceiverMessageWidget.openingZoom);
    await tester.pump();
    expect(scale(), 1);
  });

  // Reduce Motion (iPhone) / Remove animations (Android): the photo is simply
  // there, and the silent recording runs exactly as it does with the zoom.
  testWidgets('with Reduce Motion on, media opens without a zoom and the '
      'recording still runs', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    await tester.pumpWidget(
      _wrap(
        ReceiverMessageWidget(
          message: '',
          avatar: '',
          firstName: 'Maya',
          file: 'https://example.invalid/photo.jpg',
          fileType: 'image',
          isBlurred: true,
          messageId: 7,
          userId: 42,
          onUnblur: () {},
          onReply: () {},
          onLongPress: (_) {},
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('sealed-media-card')));
    await drainAsync(tester);

    expect(fakeView.lastId, 7);
    expect(fakeRecorder.callCount, 1);
    expect(fakeSend.lastType, 'reaction');
    expect(find.byType(InboxCustomNetworkImage), findsOneWidget);
    expect(find.byKey(const Key('opening-zoom')), findsNothing);
  });

  testWidgets('media that was already open does not zoom', (tester) async {
    await tester.pumpWidget(
      _wrap(
        ReceiverMessageWidget(
          message: '',
          avatar: '',
          firstName: 'Maya',
          file: 'https://example.invalid/photo.jpg',
          fileType: 'image',
          isBlurred: false,
          messageId: 8,
          userId: 42,
          onUnblur: () {},
          onReply: () {},
          onLongPress: (_) {},
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(InboxCustomNetworkImage), findsOneWidget);
    expect(find.byKey(const Key('opening-zoom')), findsNothing);
  });

  testWidgets('a reaction upload cut off on the way is kept and sent again, '
      'as a reaction to the same message', (tester) async {
    const messageId = 7;
    const senderUserId = 42;
    final clip = File(
      '${Directory.systemTemp.createTempSync('cut_off').path}/reaction.mp4',
    )..writeAsStringSync('clip');
    fakeRecorder.path = clip.path;
    fakeSend.succeeds = false;
    final resent = <Map>[];
    final originalPending = pendingReactions;
    pendingReactions = PendingReactions(upload: (e) async => resent.add(e));
    addTearDown(() => pendingReactions = originalPending);

    await tester.pumpWidget(
      _wrap(
        ReceiverMessageWidget(
          message: '',
          avatar: '',
          file: 'https://example.invalid/photo.jpg',
          fileType: 'image',
          isBlurred: true,
          messageId: messageId,
          userId: senderUserId,
          isGroup: false,
          onUnblur: () {},
          onReply: () {},
          onLongPress: (_) {},
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Tap to open'));
    await drainAsync(tester);
    expect(fakeSend.callCount, 1);

    // Back in the app later: the kept clip goes out, once.
    await tester.runAsync(pendingReactions.resend);
    await tester.runAsync(pendingReactions.resend);

    expect(resent, hasLength(1));
    expect(resent.single, containsPair('path', clip.path));
    expect(resent.single, containsPair('to', senderUserId));
    expect(resent.single, containsPair('reply', messageId));
    expect(resent.single, containsPair('group', false));
  });

  testWidgets('the first-run "Sealed" coach mark leaves the flow intact', (
    tester,
  ) async {
    // The one-time tip that explains a sealed tile to a new user sits directly
    // on the patent path's only tap target. It is allowed to decorate the
    // placeholder and nothing else: if it ever intercepts, replaces or
    // swallows the tap, a first-time recipient records no reaction at all —
    // and it is precisely the first-time recipient the tip exists for.
    const messageId = 11;
    const senderUserId = 43;

    await tester.pumpWidget(
      _wrap(
        ReceiverMessageWidget(
          message: '',
          avatar: '',
          file: 'https://example.invalid/photo.jpg',
          fileType: 'image',
          isBlurred: true,
          messageId: messageId,
          userId: senderUserId,
          isGroup: false,
          onUnblur: () {},
          onReply: () {},
          onLongPress: (_) {},
        ),
      ),
    );
    await tester.pump();

    // The mark is genuinely armed — otherwise this test would pass by
    // accident on a build where the tip never renders.
    expect(
      find.byType(TourMark),
      findsOneWidget,
      reason: 'the first sealed tile of an install must carry the tip',
    );

    await tester.tap(find.text('Tap to open'));
    await drainAsync(tester);

    expect(fakeView.callCount, 1, reason: 'mark-viewed must still fire');
    expect(fakeRecorder.callCount, 1, reason: 'the recording must still run');
    expect(fakeSend.callCount, 1, reason: 'the reaction must still upload');
    expect(fakeSend.lastType, 'reaction');
    expect(fakeSend.lastReplyToId, messageId);
  });

  testWidgets('a one-timer carries the "One-time" tip instead of "Sealed", '
      'and the flow stays intact', (tester) async {
    const messageId = 12;
    const senderUserId = 44;

    await tester.pumpWidget(
      _wrap(
        ReceiverMessageWidget(
          message: '',
          avatar: '',
          file: 'https://example.invalid/one-time.jpg',
          fileType: 'image',
          isBlurred: true,
          messageId: messageId,
          userId: senderUserId,
          isGroup: false,
          oneTime: true,
          onUnblur: () {},
          onReply: () {},
          onLongPress: (_) {},
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(TourMark), findsOneWidget);
    expect(appData.read(kKeyTourOneTimeReceivedSeen), isTrue);
    expect(
      appData.read(kKeyTourSealedSeen),
      isNot(true),
      reason: 'the Sealed tip waits for an ordinary sealed tile',
    );

    await tester.tap(find.text('Tap to view once'));
    await drainAsync(tester);

    expect(fakeView.callCount, 1, reason: 'mark-viewed must still fire');
    expect(fakeRecorder.callCount, 1, reason: 'the recording must still run');
    expect(fakeSend.callCount, 1, reason: 'the reaction must still upload');
    expect(fakeSend.lastReplyToId, messageId);
  });

  testWidgets('only one message may carry the sealed mark at a time', (
    tester,
  ) async {
    // Two sealed tiles are ordinary — a thread catches up after a few hours
    // away. Both building the same GlobalKey is a hard crash, so the claim has
    // to hand the mark to exactly one of them.
    Widget tile(int id) => ReceiverMessageWidget(
      message: '',
      avatar: '',
      file: 'https://example.invalid/photo.jpg',
      fileType: 'image',
      isBlurred: true,
      messageId: id,
      userId: 42,
      isGroup: false,
      onUnblur: () {},
      onReply: () {},
      onLongPress: (_) {},
    );

    await tester.pumpWidget(
      _wrap(Column(children: [tile(21), tile(22), tile(23)])),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byType(TourMark), findsOneWidget);
  });

  testWidgets(
    'tapping the blur placeholder when the recorder returns null skips the upload',
    (tester) async {
      // Simulates the "no cameras available" or "user denied permission"
      // branch — the recorder returns null and the widget must NOT send
      // a reaction (otherwise we'd upload a stale or empty file).
      reactionRecorder = _NullReturningRecorder();

      await tester.pumpWidget(
        _wrap(
          ReceiverMessageWidget(
            message: '',
            avatar: '',
            file: 'https://example.invalid/photo.jpg',
            fileType: 'image',
            isBlurred: true,
            messageId: 7,
            userId: 42,
            onUnblur: () {},
            onReply: () {},
            onLongPress: (_) {},
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Tap to open'));
      await drainAsync(tester);

      // mark-viewed still fired (we did unblur the photo)
      expect(fakeView.callCount, 1);
      // but sendMessage did NOT — recorder returned null, no upload.
      expect(fakeSend.callCount, 0);
    },
  );

  testWidgets(
    'tapping the placeholder a second time after unblur does nothing',
    (tester) async {
      await tester.pumpWidget(
        _wrap(
          ReceiverMessageWidget(
            message: '',
            avatar: '',
            file: 'https://example.invalid/photo.jpg',
            fileType: 'image',
            isBlurred: true,
            messageId: 7,
            userId: 42,
            onUnblur: () {},
            onReply: () {},
            onLongPress: (_) {},
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Tap to open'));
      await drainAsync(tester);

      // After unblur, the placeholder is gone — there's nothing to tap.
      expect(find.text('Tap to open'), findsNothing);
      expect(fakeView.callCount, 1);
      expect(fakeSend.callCount, 1);
    },
  );

  testWidgets('tapping with a null messageId is a no-op (guarded, no crash)', (
    tester,
  ) async {
    // An optimistic/malformed realtime message can carry a null id. The
    // tap handler must guard it rather than force-unwrap and throw.
    await tester.pumpWidget(
      _wrap(
        ReceiverMessageWidget(
          message: '',
          avatar: '',
          file: 'https://example.invalid/photo.jpg',
          fileType: 'image',
          isBlurred: true,
          messageId: null,
          userId: 42,
          isGroup: false,
          onUnblur: () {},
          onReply: () {},
          onLongPress: (_) {},
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Tap to open'));
    await drainAsync(tester);

    // Nothing fired — no mark-viewed, no recording, no upload, no exception.
    expect(fakeView.callCount, 0);
    expect(fakeRecorder.callCount, 0);
    expect(fakeSend.callCount, 0);
  });

  testWidgets(
    'when mark-viewed fails the media stays blurred and nothing is recorded or sent',
    (tester) async {
      // mark-viewed returning false must not unblur, record, or upload — the
      // placeholder stays so the user can retry.
      final failing = _FailingViewInboxImageRx();
      api_access.viewInboxImageRx = failing;

      await tester.pumpWidget(
        _wrap(
          ReceiverMessageWidget(
            message: '',
            avatar: '',
            file: 'https://example.invalid/photo.jpg',
            fileType: 'image',
            isBlurred: true,
            messageId: 7,
            userId: 42,
            isGroup: false,
            onUnblur: () {},
            onReply: () {},
            onLongPress: (_) {},
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Tap to open'));
      await drainAsync(tester);

      expect(failing.callCount, 1);
      // Still blurred (placeholder present), and the rest of the chain skipped.
      expect(find.text('Tap to open'), findsOneWidget);
      expect(fakeRecorder.callCount, 0);
      expect(fakeSend.callCount, 0);
    },
  );

  testWidgets(
    'during a call the media stays sealed: no mark-viewed, no recording, no upload',
    (tester) async {
      // A call holds the mic, so the reaction would come out empty. The tap
      // must stop before mark-viewed so the media opens normally later.
      final original = callStatus;
      callStatus = _FakeCallStatus(inCall: true);
      addTearDown(() => callStatus = original);

      await tester.pumpWidget(
        _wrap(
          ReceiverMessageWidget(
            message: '',
            avatar: '',
            file: 'https://example.invalid/photo.jpg',
            fileType: 'image',
            isBlurred: true,
            messageId: 7,
            userId: 42,
            isGroup: false,
            onUnblur: () {},
            onReply: () {},
            onLongPress: (_) {},
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Tap to open'));
      await drainAsync(tester);

      expect(fakeView.callCount, 0, reason: 'nothing may be marked viewed');
      expect(find.text('Tap to open'), findsOneWidget);
      expect(fakeRecorder.callCount, 0);
      expect(fakeSend.callCount, 0);
      expect(find.text(kInCallOpenMessage), findsOneWidget);
      // Let the toast run out, so its animation ends before the test does.
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
    },
  );

  testWidgets('from someone who is no longer a friend the media stays sealed: '
      'no mark-viewed, no recording, no upload', (tester) async {
    // Opening films the viewer and sends the clip to the sender. Once the
    // two are not friends (or one blocked the other) that must not happen.
    await tester.pumpWidget(
      _wrap(
        ReceiverMessageWidget(
          message: '',
          avatar: '',
          file: 'https://example.invalid/photo.jpg',
          fileType: 'image',
          isBlurred: true,
          messageId: 7,
          userId: 42,
          isGroup: false,
          canOpenSealed: false,
          onUnblur: () {},
          onReply: () {},
          onLongPress: (_) {},
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Tap to open'));
    await drainAsync(tester);

    expect(fakeView.callCount, 0, reason: 'nothing may be marked viewed');
    expect(find.text('Tap to open'), findsOneWidget);
    expect(fakeRecorder.callCount, 0);
    expect(fakeSend.callCount, 0);
    expect(find.text(kNotFriendsOpenMessage), findsOneWidget);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
  });

  testWidgets(
    'only a tap opens sealed media: a swipe, a scroll or a long press never '
    'marks it viewed or records',
    (tester) async {
      // Instagram's Instants (2026) sent photos when people swiped its screen
      // away. Here opening films the viewer, so nothing but a deliberate tap
      // may count as opening.
      var longPressed = 0;
      var replied = 0;
      await tester.pumpWidget(
        _wrap(
          SizedBox(
            height: 600,
            child: ListView(
              children: [
                ReceiverMessageWidget(
                  message: '',
                  avatar: '',
                  file: 'https://example.invalid/photo.jpg',
                  fileType: 'image',
                  isBlurred: true,
                  messageId: 7,
                  userId: 42,
                  isGroup: false,
                  onUnblur: () {},
                  onReply: () => replied++,
                  onLongPress: (_) => longPressed++,
                ),
                const SizedBox(height: 2000),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      final card = find.text('Tap to open');

      await tester.longPress(card, warnIfMissed: false); // the message menu
      await drainAsync(tester);
      await tester.drag(card, const Offset(120, 0)); // swipe to reply
      await drainAsync(tester);
      await tester.drag(card, const Offset(0, -300)); // scroll the chat
      await drainAsync(tester);

      expect(fakeView.callCount, 0, reason: 'nothing may be marked viewed');
      expect(fakeRecorder.callCount, 0);
      expect(fakeSend.callCount, 0);
      expect(
        find.text('Tap to open', skipOffstage: false),
        findsOneWidget,
        reason: 'still sealed',
      );
      expect(
        longPressed + replied,
        greaterThan(0),
        reason: 'the gestures landed',
      );
    },
  );

  testWidgets('after the call ends the same tap opens and records as usual', (
    tester,
  ) async {
    final original = callStatus;
    callStatus = _FakeCallStatus(inCall: false);
    addTearDown(() => callStatus = original);

    await tester.pumpWidget(
      _wrap(
        ReceiverMessageWidget(
          message: '',
          avatar: '',
          file: 'https://example.invalid/photo.jpg',
          fileType: 'image',
          isBlurred: true,
          messageId: 7,
          userId: 42,
          isGroup: false,
          onUnblur: () {},
          onReply: () {},
          onLongPress: (_) {},
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.text('Tap to open'));
    await drainAsync(tester);

    expect(fakeView.callCount, 1);
    expect(fakeRecorder.callCount, 1);
    expect(fakeSend.lastType, 'reaction');
  });

  group('a sealed video', () {
    const address = 'https://example.invalid/first-watch.mp4';
    late VideoPlayerPlatform realPlatform;

    setUp(() => realPlatform = installFakeVideoPlayerPlatform());

    tearDown(() async {
      await VideoControllerCache.clear();
      VideoPlayerPlatform.instance = realPlatform;
    });

    // The first watch is the one the reaction is recorded on, so nothing may
    // sit over the picture: no pause button, no progress bar. They stay one
    // tap away.
    testWidgets('opens and plays with no controls over the picture, and a tap '
        'brings them back', (tester) async {
      await tester.pumpWidget(
        _wrap(
          ReceiverMessageWidget(
            message: '',
            avatar: '',
            firstName: 'Maya',
            file: address,
            fileType: 'video',
            isBlurred: true,
            messageId: 9,
            userId: 42,
            onUnblur: () {},
            onReply: () {},
            onLongPress: (_) {},
          ),
        ),
      );
      await tester.pump();
      final player = VideoControllerCache.getFlickManager(address);
      // Sealed: the player shows its controls, as it does for any video that
      // is not playing.
      expect(player.flickDisplayManager!.showPlayerControls, isTrue);

      await tester.tap(find.byKey(const Key('sealed-media-card')));
      await drainAsync(tester);

      // The loop still ran: opened, recorded, sent as a reaction.
      expect(fakeView.lastId, 9);
      expect(fakeRecorder.callCount, 1);
      expect(fakeSend.lastType, 'reaction');
      // And the video plays with a clean picture.
      expect(
        player.flickVideoManager!.videoPlayerController!.value.isPlaying,
        isTrue,
      );
      expect(player.flickDisplayManager!.showPlayerControls, isFalse);

      player.flickDisplayManager!.handleVideoTap();
      expect(player.flickDisplayManager!.showPlayerControls, isTrue);

      // Close the player and let its own timers run out.
      await tester.runAsync(
        () => player.flickVideoManager!.videoPlayerController!.pause(),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(VideoControllerCache.clear);
      await tester.pump(const Duration(seconds: 6));
    });
  });
}

/// Fake [CallStatus] with a fixed answer, so no platform channel is touched.
class _FakeCallStatus extends CallStatus {
  _FakeCallStatus({required this.inCall});

  final bool inCall;

  @override
  Future<bool> isInCall() async => inCall;
}

/// Fake viewInboxImageRx whose mark-viewed call fails (returns false).
class _FailingViewInboxImageRx extends ViewInboxImageRx {
  _FailingViewInboxImageRx()
    : super(empty: {}, dataFetcher: BehaviorSubject<Map>());

  int callCount = 0;

  @override
  Future<bool> viewInboxImage({required int id}) async {
    callCount++;
    return false;
  }
}

/// Used by the "null clip" test to simulate a failed recording.
class _NullReturningRecorder extends ReactionRecorder {
  @override
  Future<XFile?> record({
    Duration minDuration = const Duration(seconds: 4),
    Duration maxDuration = const Duration(seconds: 4),
    Future<void>? stopEarly,
  }) async {
    return null;
  }
}

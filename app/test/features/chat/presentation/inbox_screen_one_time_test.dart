// One-time ("view once") media through the real 1:1 chat screen.
//
// The exchange, end to end:
//
//   the sender sends a one-time photo
//     -> the recipient taps the sealed tile: mark-viewed, the silent reaction
//        recording and its upload run EXACTLY as for ordinary media (the
//        patent loop; one-time must never change it)
//     -> the original sender watches the reaction to the end
//     -> the app reports "finished", the server erases both messages and both
//        phones drop both bubbles.
//
// Around the loop: what each side sees instead of the media (the sender's
// tile, the recipient's "Opened" tile as soon as their reaction is recorded),
// that a one-timer can be neither quoted nor forwarded, and screenshots (kept
// out on Android; on an iPhone reported, and the sender's tile says so).
//
// Fakes: the conversation loader, mark-viewed, the send, the recorder, the
// realtime socket, the video platform and the "finished" call. No network, no
// camera.

import 'dart:async';
import 'dart:convert';

import 'package:camera/camera.dart';
import 'package:dart_pusher_channels/dart_pusher_channels.dart';
import 'package:dio/dio.dart';
import 'package:flick_video_player/flick_video_player.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/analytics/analytics_service.dart';
import 'package:reacti_app/analytics/events.dart';
import 'package:reacti_app/common_widget/inbox_custom_network_image.dart';
import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/features/chat/data/chat_realtime_service.dart';
import 'package:reacti_app/features/chat/data/one_time_finish_api.dart';
import 'package:reacti_app/features/chat/data/reaction_recorder/recorder.dart';
import 'package:reacti_app/features/chat/data/rx_get_inbox_message/rx.dart';
import 'package:reacti_app/features/chat/data/rx_send_message/rx.dart';
import 'package:reacti_app/features/chat/data/rx_view_inbox_image/rx.dart';
import 'package:reacti_app/features/chat/model/inbox_response.dart';
import 'package:reacti_app/features/chat/presentation/full_screen_image_viewer.dart';
import 'package:reacti_app/features/chat/presentation/full_screen_video_viewer.dart';
import 'package:reacti_app/features/chat/presentation/inbox_screen.dart';
import 'package:reacti_app/features/chat/presentation/widget/media_meta_chip.dart';
import 'package:reacti_app/helpers/di.dart';
import 'package:reacti_app/helpers/navigation_service.dart';
import 'package:reacti_app/helpers/secure_screen.dart';
import 'package:reacti_app/helpers/video_controller_cache.dart';
import 'package:reacti_app/networks/api_access.dart' as api_access;
import 'package:rxdart/subjects.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import '../../../support/fake_analytics_service.dart';
import '../../../support/fake_chat_realtime_service.dart';
import '../../../support/fake_video_player_platform.dart';
import '../../../support/test_storage.dart';

const int _myUserId = 1;
const int _peerUserId = 42;
const int _mediaId = 7;
const int _reactionId = 8;
const int _roomId = 99;

/// Emits a canned conversation instead of calling the network.
class _FakeGetInboxMessageRx extends GetInboxMessageRx {
  _FakeGetInboxMessageRx(this._chats)
    : super(
        empty: InboxResponse(),
        dataFetcher: BehaviorSubject<InboxResponse>(),
      );

  final List<Chat> _chats;
  int callCount = 0;

  @override
  Future<bool> getInboxMessage({
    required int id,
    int? before,
    int? limit,
  }) async {
    callCount++;
    isBlocked = false;
    roomId = _roomId;
    handleSuccessWithReturn(
      InboxResponse(
        success: true,
        data: Data(isBlocked: false, chat: List.of(_chats)),
      ),
    );
    return true;
  }
}

/// Mark-viewed that records the id and succeeds.
class _FakeViewInboxImageRx extends ViewInboxImageRx {
  _FakeViewInboxImageRx()
    : super(empty: {}, dataFetcher: BehaviorSubject<Map>());

  final List<int> ids = [];

  /// When set, the server takes until this completes to answer, with its
  /// value (false plays a server that could not be reached).
  Completer<bool>? hold;

  @override
  Future<bool> viewInboxImage({required int id}) async {
    ids.add(id);
    return await hold?.future ?? true;
  }
}

/// Send that records what the reaction upload was given.
class _FakeSendMessageRx extends SendMessageRx {
  _FakeSendMessageRx() : super(empty: {}, dataFetcher: BehaviorSubject<Map>());

  int callCount = 0;
  String? lastType;
  int? lastReplyToId;
  int? lastId;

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
    lastType = type;
    lastReplyToId = replyToId;
    return true;
  }
}

/// Recorder that returns a canned clip without touching the camera.
class _FakeReactionRecorder extends ReactionRecorder {
  int callCount = 0;

  /// When set, the recording lasts until this completes (a real one takes
  /// seconds); otherwise it is over at once.
  Completer<void>? hold;

  /// How long the last recording was asked to run at most.
  Duration? lastLength;

  /// The recording's result; null plays a phone that could not record.
  XFile? clip = XFile('fake/reaction.mp4');

  /// How often the camera was switched on ahead, and switched off unused.
  int warmUps = 0, coolDowns = 0;

  @override
  void warmUp() => warmUps++;

  @override
  Future<void> coolDown() async => coolDowns++;

  @override
  Future<XFile?> record({
    Duration minDuration = const Duration(seconds: 4),
    Duration maxDuration = const Duration(seconds: 4),
    Future<void>? stopEarly,
  }) async {
    callCount++;
    lastLength = maxDuration;
    await hold?.future;
    return clip;
  }
}

/// A realtime event carrying only what the screen reads: a name and a body.
class _FakeEvent extends Fake implements ChannelReadEvent {
  _FakeEvent(this.name, Map<String, Object?> body) : data = json.encode(body);

  @override
  final String name;

  @override
  final dynamic data;
}

/// A one-time photo. [mine] picks who sent it; [opened] whether its recipient
/// has already opened it.
Chat _oneTimePhoto({required bool mine, bool opened = false}) => Chat(
  id: _mediaId,
  senderId: mine ? _myUserId : _peerUserId,
  receiverId: mine ? _peerUserId : _myUserId,
  roomId: _roomId,
  text: '',
  file: 'https://example.invalid/one-time/7/sig/media.jpg',
  mediaType: 'image',
  messageType: 'normal',
  oneTime: true,
  isBlurred: !opened,
  isViewed: opened ? 1 : 0,
  humanizeDate: 'now',
  sender: Receiver(id: mine ? _myUserId : _peerUserId, firstName: 'A'),
  receiver: Receiver(id: mine ? _peerUserId : _myUserId, firstName: 'B'),
);

/// The peer's one-time reaction to my one-time photo. Each test passes its
/// own [url]: the video player cache is static and keyed by URL, so a shared
/// one would hand a later test the previous test's player.
Chat _oneTimeReactionFromPeer(String url) => Chat(
  id: _reactionId,
  senderId: _peerUserId,
  receiverId: _myUserId,
  roomId: _roomId,
  text: '',
  file: url,
  mediaType: 'video',
  messageType: 'reaction',
  oneTime: true,
  isBlurred: false,
  humanizeDate: 'now',
  replyTo: ReplyTo(id: _mediaId, senderId: _myUserId),
  sender: Receiver(id: _peerUserId, firstName: 'Alice'),
  receiver: Receiver(id: _myUserId, firstName: 'Me'),
);

Widget _wrap(Widget screen) => ScreenUtilInit(
  designSize: const Size(375, 812),
  minTextAdapt: true,
  builder:
      (context, _) => MaterialApp(
        navigatorKey: NavigationService.navigatorKey,
        home: screen,
      ),
);

void main() {
  late _FakeViewInboxImageRx fakeView;
  late _FakeSendMessageRx fakeSend;
  late _FakeReactionRecorder fakeRecorder;
  late FakeChatRealtimeService fakeRealtime;
  late FakeAnalyticsService fakeAnalytics;
  late List<int> finishedReactionIds;
  late List<int> reportedScreenshots;

  late GetInboxMessageRx originalGetInbox;
  late ViewInboxImageRx originalView;
  late SendMessageRx originalSend;
  late ReactionRecorder originalRecorder;
  late ChatRealtimeService Function() originalFactory;
  late VideoPlayerPlatform originalVideoPlatform;
  late Future<bool> Function(int) originalFinish;
  late Future<bool> Function(int) originalReport;
  late SecureScreen originalSecureScreen;

  setUp(() async {
    await initTestGetStorage();
    initTestSecureStorage();
    await appData.write(kKeyUserId, _myUserId);
    await appData.write(kKeyCamMicPrimerShown, true);

    originalVideoPlatform = installFakeVideoPlayerPlatform();

    fakeAnalytics = FakeAnalyticsService();
    if (locator.isRegistered<AnalyticsService>()) {
      locator.unregister<AnalyticsService>();
    }
    locator.registerSingleton<AnalyticsService>(fakeAnalytics);

    originalGetInbox = api_access.getInboxMessageRx;
    originalView = api_access.viewInboxImageRx;
    originalSend = api_access.sendMessageRx;
    originalRecorder = reactionRecorder;
    originalFactory = chatRealtimeServiceFactory;
    originalFinish = finishOneTimeExchange;
    originalReport = reportOneTimeScreenshot;
    originalSecureScreen = secureScreen;

    fakeView = _FakeViewInboxImageRx();
    fakeSend = _FakeSendMessageRx();
    fakeRecorder = _FakeReactionRecorder();
    fakeRealtime = FakeChatRealtimeService();
    finishedReactionIds = [];

    api_access.viewInboxImageRx = fakeView;
    api_access.sendMessageRx = fakeSend;
    reactionRecorder = fakeRecorder;
    chatRealtimeServiceFactory = () => fakeRealtime;
    finishOneTimeExchange = (id) async {
      finishedReactionIds.add(id);
      return true;
    };
    reportedScreenshots = [];
    reportOneTimeScreenshot = (id) async {
      reportedScreenshots.add(id);
      return true;
    };
    secureScreen = SecureScreen(onPhone: false);
  });

  tearDown(() {
    api_access.getInboxMessageRx = originalGetInbox;
    api_access.viewInboxImageRx = originalView;
    api_access.sendMessageRx = originalSend;
    reactionRecorder = originalRecorder;
    chatRealtimeServiceFactory = originalFactory;
    finishOneTimeExchange = originalFinish;
    reportOneTimeScreenshot = originalReport;
    secureScreen = originalSecureScreen;
    VideoPlayerPlatform.instance = originalVideoPlatform;
    if (locator.isRegistered<AnalyticsService>()) {
      locator.unregister<AnalyticsService>();
    }
  });

  /// Opens the chat screen on a conversation holding [chats].
  Future<void> openChat(WidgetTester tester, List<Chat> chats) async {
    api_access.getInboxMessageRx = _FakeGetInboxMessageRx(chats);
    await tester.pumpWidget(
      _wrap(
        const InboxScreen(
          id: _peerUserId,
          roomId: _roomId,
          name: 'Alice',
          image: '',
        ),
      ),
    );
    await drain(tester);
  }

  testWidgets('opening one-time media runs the full patent loop, unchanged', (
    tester,
  ) async {
    fakeRecorder.hold = Completer<void>();
    await openChat(tester, [_oneTimePhoto(mine: false)]);

    // Sealed like any media, and marked as a one-timer.
    expect(find.text('Tap to view once'), findsOneWidget);

    await tester.tap(find.text('Tap to view once'));
    await drain(tester);

    // Leg 1: mark-viewed, for this message.
    expect(fakeView.ids, [_mediaId]);
    // Leg 2: the silent recording is running, with the photo on screen: full
    // screen, and nothing on it says how long it stays.
    expect(fakeRecorder.callCount, 1);
    expect(find.byKey(const Key('one-time-opened')), findsNothing);
    expect(
      find.descendant(
        of: find.byType(FullScreenImageViewer),
        matching: find.byType(InboxCustomNetworkImage),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(FullScreenImageViewer),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsNothing,
    );
    expect(fakeAnalytics.countOf(Events.oneTimeOpened), 1);
    // The photo stays open exactly as long as its reaction records: 5
    // seconds, one value for both.
    expect(ReactionRecorder.photoLength, const Duration(seconds: 5));
    expect(fakeRecorder.lastLength, ReactionRecorder.photoLength);

    fakeRecorder.hold!.complete();
    await drain(tester);

    // Leg 3: the reaction went to the sender, typed and chained to the media.
    expect(fakeSend.callCount, 1);
    expect(fakeSend.lastId, _peerUserId);
    expect(fakeSend.lastType, 'reaction');
    expect(fakeSend.lastReplyToId, _mediaId);

    // The one viewing is over: the full-screen view closes and "Opened" takes
    // the media's place right away, without leaving the chat.
    expect(find.byType(FullScreenImageViewer), findsNothing);
    expect(find.byKey(const Key('one-time-opened')), findsOneWidget);
    expect(find.byType(InboxCustomNetworkImage), findsNothing);
    // Nothing ends the exchange here: that is the original sender's move.
    expect(finishedReactionIds, isEmpty);
  });

  group('instant open', () {
    testWidgets('a one-timer goes full screen at the tap and shows the photo '
        'only once the view is recorded', (tester) async {
      fakeView.hold = Completer<bool>();
      fakeRecorder.hold = Completer<void>();
      await openChat(tester, [_oneTimePhoto(mine: false)]);

      await tester.tap(find.text('Tap to view once'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // The server has not answered: the dark stage is up, the camera is
      // being switched on, and nothing of the photo is built or recorded.
      expect(fakeView.ids, [_mediaId]);
      expect(find.byKey(const Key('one-time-stage-waiting')), findsOneWidget);
      expect(find.byType(FullScreenImageViewer), findsNothing);
      expect(find.byType(InboxCustomNetworkImage), findsNothing);
      expect(fakeRecorder.warmUps, 1);
      expect(fakeRecorder.callCount, 0);
      // No loading box over the chat while it waits.
      expect(find.byType(CircularProgressIndicator), findsNothing);

      fakeView.hold!.complete(true);
      await drain(tester);

      // Answered: the photo takes the stage and the reaction records.
      expect(find.byKey(const Key('one-time-stage-waiting')), findsNothing);
      expect(find.byType(FullScreenImageViewer), findsOneWidget);
      expect(fakeRecorder.callCount, 1);
      expect(fakeRecorder.coolDowns, 0);

      fakeRecorder.hold!.complete();
      await drain(tester);
    });

    testWidgets('when the view cannot be recorded the stage closes, the camera '
        'is switched off and the media stays sealed', (tester) async {
      fakeView.hold = Completer<bool>();
      await openChat(tester, [_oneTimePhoto(mine: false)]);

      await tester.tap(find.text('Tap to view once'));
      await tester.pump();
      // A second tap while the first is being answered is dropped.
      await tester.pump(const Duration(milliseconds: 200));
      expect(fakeView.ids, [_mediaId]);

      fakeView.hold!.complete(false);
      await drain(tester);

      expect(find.byKey(const Key('one-time-stage-waiting')), findsNothing);
      expect(find.byType(FullScreenImageViewer), findsNothing);
      expect(find.text('Tap to view once'), findsOneWidget);
      expect(fakeRecorder.callCount, 0);
      expect(fakeRecorder.coolDowns, 1);
      expect(fakeSend.callCount, 0);
      expect(fakeAnalytics.countOf(Events.oneTimeOpened), 0);

      // Still sealed, so it can be tried again, and then it opens.
      fakeView.hold = null;
      await tester.tap(find.text('Tap to view once'));
      await drain(tester);
      expect(fakeView.ids, [_mediaId, _mediaId]);
      expect(fakeRecorder.callCount, 1);
    });

    testWidgets('ordinary sealed media switches the camera on at the tap too, '
        'and opens in the chat', (tester) async {
      fakeView.hold = Completer<bool>();
      fakeRecorder.hold = Completer<void>();
      await openChat(tester, [
        _oneTimePhoto(mine: false).copyWith(oneTime: false),
      ]);

      await tester.tap(find.text('Tap to open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(fakeRecorder.warmUps, 1);
      expect(fakeRecorder.callCount, 0);
      expect(find.byKey(const Key('sealed-opening')), findsOneWidget);
      expect(find.byType(InboxCustomNetworkImage), findsNothing);
      // A tap while it is being answered does not ask the server again.
      await tester.tap(find.text('Tap to open'), warnIfMissed: false);
      await tester.pump();
      expect(fakeView.ids, [_mediaId]);

      fakeView.hold!.complete(true);
      await drain(tester);

      expect(find.byType(FullScreenImageViewer), findsNothing);
      expect(find.byType(InboxCustomNetworkImage), findsOneWidget);
      expect(fakeRecorder.callCount, 1);

      fakeRecorder.hold!.complete();
      await drain(tester);
    });

    testWidgets('leaving the chat before the server answers switches the '
        'camera off', (tester) async {
      fakeView.hold = Completer<bool>();
      await openChat(tester, [
        _oneTimePhoto(mine: false).copyWith(oneTime: false),
      ]);

      await tester.tap(find.text('Tap to open'));
      await tester.pump();
      expect(fakeRecorder.warmUps, 1);

      await tester.pumpWidget(const SizedBox());
      expect(fakeRecorder.coolDowns, 1);

      // The answer arriving afterwards finds nobody: nothing is recorded.
      fakeView.hold!.complete(true);
      await drain(tester);
      expect(fakeRecorder.callCount, 0);
    });
  });

  testWidgets('closing the full-screen view early leaves the photo in the '
      'chat until the reaction is recorded', (tester) async {
    fakeRecorder.hold = Completer<void>();
    await openChat(tester, [_oneTimePhoto(mine: false)]);
    await tester.tap(find.text('Tap to view once'));
    await drain(tester);

    await tester.tap(find.byIcon(Icons.close));
    await drain(tester);
    expect(find.byType(FullScreenImageViewer), findsNothing);
    expect(find.byType(InboxCustomNetworkImage), findsOneWidget);

    fakeRecorder.hold!.complete();
    await drain(tester);

    expect(find.byKey(const Key('one-time-opened')), findsOneWidget);
  });

  testWidgets('pausing a one-time video keeps it open; its end closes it', (
    tester,
  ) async {
    const url = 'https://example.invalid/one-time/pause/media.mp4';
    await openChat(tester, [
      _oneTimePhoto(mine: false).copyWith(mediaType: 'video', file: url),
    ]);
    await tester.tap(find.text('Tap to view once'));
    await drain(tester);
    expect(fakeSend.callCount, 1, reason: 'the reaction was recorded');

    final controller =
        VideoControllerCache.getFlickManager(
          url,
        ).flickVideoManager!.videoPlayerController!;
    // Paused part way, say by an accidental tap: it stays open.
    await controller.pause();
    controller.value = controller.value.copyWith(
      position: const Duration(milliseconds: 500),
    );
    await drain(tester);
    expect(find.byKey(const Key('one-time-opened')), findsNothing);
    expect(secureScreen.isOn, isTrue, reason: 'still on screen, still kept');

    // Played to its end: closed for good.
    controller.value = controller.value.copyWith(
      position: controller.value.duration,
    );
    await drain(tester);
    expect(find.byKey(const Key('one-time-opened')), findsOneWidget);
    expect(secureScreen.isOn, isFalse);

    // The video package keeps its controls up after a video ends with a
    // year-long timer; cancel it so the test does not end with it pending.
    VideoControllerCache.getFlickManager(
      url,
    ).flickDisplayManager?.handleShowPlayerControls(showWithTimeout: false);
  });

  testWidgets('a one-time video opens full screen by itself; its end closes '
      'the view and the media', (tester) async {
    const url = 'https://example.invalid/one-time/full/media.mp4';
    await openChat(tester, [
      _oneTimePhoto(mine: false).copyWith(mediaType: 'video', file: url),
    ]);
    await tester.tap(find.text('Tap to view once'));
    await drain(tester);

    // The patent loop ran as for any video: viewed, recorded, sent.
    expect(fakeView.ids, [_mediaId]);
    expect(fakeSend.callCount, 1);
    expect(fakeSend.lastType, 'reaction');
    expect(fakeSend.lastReplyToId, _mediaId);
    // And the video is up full screen, in a view of its own: no button to the
    // player's built-in full screen, which only the bubble could take down.
    expect(find.byType(FullScreenVideoViewer), findsOneWidget);
    expect(find.byIcon(Icons.fullscreen), findsNothing);
    expect(secureScreen.isOn, isTrue);

    // Played to its end: the view closes and "Opened" takes the media's place.
    final controller =
        VideoControllerCache.getFlickManager(
          url,
        ).flickVideoManager!.videoPlayerController!;
    controller.value = controller.value.copyWith(
      position: controller.value.duration,
    );
    await drain(tester);
    expect(find.byType(FullScreenVideoViewer), findsNothing);
    expect(find.byKey(const Key('one-time-opened')), findsOneWidget);
    expect(secureScreen.isOn, isFalse);

    await _stopPlayer(url);
  });

  testWidgets('closing the full-screen video early leaves it in the chat '
      'until it ends', (tester) async {
    const url = 'https://example.invalid/one-time/full-early/media.mp4';
    await openChat(tester, [
      _oneTimePhoto(mine: false).copyWith(mediaType: 'video', file: url),
    ]);
    await tester.tap(find.text('Tap to view once'));
    await drain(tester);

    await tester.tap(find.byIcon(Icons.close));
    await drain(tester);
    expect(find.byType(FullScreenVideoViewer), findsNothing);
    expect(find.byType(FlickVideoPlayer), findsOneWidget);
    expect(find.byKey(const Key('one-time-opened')), findsNothing);

    final controller =
        VideoControllerCache.getFlickManager(
          url,
        ).flickVideoManager!.videoPlayerController!;
    controller.value = controller.value.copyWith(
      position: controller.value.duration,
    );
    await drain(tester);
    expect(find.byKey(const Key('one-time-opened')), findsOneWidget);

    await _stopPlayer(url);
  });

  testWidgets('an ordinary video opens in the chat, not full screen', (
    tester,
  ) async {
    const url = 'https://example.invalid/one-time/ordinary/media.mp4';
    await openChat(tester, [
      _oneTimePhoto(
        mine: false,
      ).copyWith(oneTime: false, mediaType: 'video', file: url),
    ]);
    await tester.tap(find.text('Tap to open'));
    await drain(tester);

    expect(fakeSend.callCount, 1);
    expect(find.byType(FullScreenVideoViewer), findsNothing);
    expect(find.byType(FlickVideoPlayer), findsOneWidget);
    // The first watch is clean: the in-chat controls stay hidden until a tap.
    expect(find.byIcon(Icons.fullscreen), findsNothing);

    VideoControllerCache.getFlickManager(
      url,
    ).flickDisplayManager!.handleVideoTap();
    await tester.pump();
    expect(find.byIcon(Icons.fullscreen), findsOneWidget);

    await _stopPlayer(url);
  });

  testWidgets('an ordinary photo opens in the chat, not full screen', (
    tester,
  ) async {
    fakeRecorder.hold = Completer<void>();
    await openChat(tester, [
      _oneTimePhoto(mine: false).copyWith(oneTime: false),
    ]);
    await tester.tap(find.text('Tap to open'));
    await drain(tester);

    expect(fakeRecorder.callCount, 1);
    expect(find.byType(FullScreenImageViewer), findsNothing);
    expect(find.byType(InboxCustomNetworkImage), findsOneWidget);
    expect(secureScreen.isOn, isFalse, reason: 'screenshots stay allowed');

    fakeRecorder.hold!.complete();
    await drain(tester);
    // And it stays: only one-time media closes.
    expect(find.byType(InboxCustomNetworkImage), findsOneWidget);
  });

  testWidgets('with no reaction recorded the opened media stays in view', (
    tester,
  ) async {
    // A phone that cannot record answers at once; closing then would hide
    // media the viewer had no time to see.
    fakeRecorder.clip = null;
    await openChat(tester, [_oneTimePhoto(mine: false)]);
    await tester.tap(find.text('Tap to view once'));
    await drain(tester);

    expect(fakeSend.callCount, 0);
    expect(find.byType(InboxCustomNetworkImage), findsOneWidget);
    expect(find.byKey(const Key('one-time-opened')), findsNothing);
  });

  group('screenshots', () {
    testWidgets('an open one-time photo is kept out of screenshots until it '
        'closes', (tester) async {
      fakeRecorder.hold = Completer<void>();
      await openChat(tester, [_oneTimePhoto(mine: false)]);
      expect(secureScreen.isOn, isFalse, reason: 'nothing shows while sealed');

      await tester.tap(find.text('Tap to view once'));
      await drain(tester);
      expect(secureScreen.isOn, isTrue);

      // An iPhone cannot block one: it reports it, and the sender is told.
      secureScreen.debugScreenshot();
      await drain(tester);
      expect(reportedScreenshots, [_mediaId]);
      expect(fakeAnalytics.countOf(Events.oneTimeScreenshot), 1);

      fakeRecorder.hold!.complete();
      await drain(tester);
      expect(find.byKey(const Key('one-time-opened')), findsOneWidget);
      expect(secureScreen.isOn, isFalse);

      // Once it has closed, a screenshot shows nothing of it.
      secureScreen.debugScreenshot();
      await drain(tester);
      expect(reportedScreenshots, [_mediaId]);
    });

    testWidgets("the peer's one-time reaction is covered until it plays, "
        'then kept out of screenshots', (tester) async {
      await openChat(tester, [
        _oneTimeReactionFromPeer(
          'https://example.invalid/one-time/screenshot/media.mp4',
        ),
        _oneTimePhoto(mine: true, opened: true),
      ]);
      // Not played yet: covered, and the chat can be captured as usual.
      expect(secureScreen.isOn, isFalse);
      expect(find.byKey(const Key('one-time-reaction-cover')), findsOneWidget);
      secureScreen.debugScreenshot();
      await drain(tester);
      expect(reportedScreenshots, isEmpty);

      final controller =
          VideoControllerCache.getFlickManager(
            'https://example.invalid/one-time/screenshot/media.mp4',
          ).flickVideoManager!.videoPlayerController!;
      controller.value = controller.value.copyWith(isPlaying: true);
      await drain(tester);
      expect(secureScreen.isOn, isTrue);
      expect(find.byKey(const Key('one-time-reaction-cover')), findsNothing);

      secureScreen.debugScreenshot();
      await drain(tester);
      expect(reportedScreenshots, [_reactionId]);

      await tester.pumpWidget(_wrap(const SizedBox.shrink()));
      await drain(tester);
      expect(secureScreen.isOn, isFalse, reason: 'let go when it leaves');
    });

    testWidgets("the sender's tile says when the peer took a screenshot", (
      tester,
    ) async {
      await openChat(tester, [_oneTimePhoto(mine: true)]);

      fakeRealtime.emit(
        _FakeEvent('OneTimeScreenshotEvent', {
          'chatId': _mediaId,
          'roomId': _roomId,
        }),
      );
      await drain(tester);

      expect(find.text('Screenshot attempt'), findsOneWidget);
      expect(find.text('One-time photo'), findsNothing);
    });

    testWidgets('a screenshot reported earlier shows when the chat opens', (
      tester,
    ) async {
      await openChat(tester, [
        _oneTimePhoto(mine: true).copyWith(oneTimeScreenshot: true),
      ]);

      expect(find.text('Screenshot attempt'), findsOneWidget);
    });
  });

  testWidgets('one-time media opened on an earlier visit shows "Opened"', (
    tester,
  ) async {
    await openChat(tester, [_oneTimePhoto(mine: false, opened: true)]);

    expect(find.byKey(const Key('one-time-opened')), findsOneWidget);
    expect(find.text('Opened'), findsOneWidget);
    // The file is never loaded a second time.
    expect(find.byType(InboxCustomNetworkImage), findsNothing);
    expect(find.text('Tap to view once'), findsNothing);
  });

  testWidgets('the sender sees a tile, never their own one-time media', (
    tester,
  ) async {
    await openChat(tester, [_oneTimePhoto(mine: true)]);

    expect(find.byKey(const Key('one-time-sent')), findsOneWidget);
    expect(find.text('One-time photo'), findsOneWidget);
    expect(find.byType(InboxCustomNetworkImage), findsNothing);
  });

  testWidgets('the sender\'s tile turns to "Opened" when the peer opens it', (
    tester,
  ) async {
    await openChat(tester, [_oneTimePhoto(mine: true)]);

    fakeRealtime.emit(
      _FakeEvent('MessageReadEvent', {
        'roomId': _roomId,
        'userId': _peerUserId,
        'messageId': _mediaId,
      }),
    );
    await drain(tester);

    expect(find.text('Opened'), findsOneWidget);
    expect(find.text('One-time photo'), findsNothing);
  });

  testWidgets(
    'watching the one-time reaction to the end finishes the exchange',
    (tester) async {
      await openChat(tester, [
        _oneTimeReactionFromPeer(
          'https://example.invalid/one-time/watch-to-end/media.mp4',
        ),
        _oneTimePhoto(mine: true, opened: true),
      ]);
      expect(find.text('Plays once'), findsOneWidget);
      expect(find.byKey(const Key('one-time-sent')), findsOneWidget);

      // Press play, then let it run to its end.
      final controller =
          VideoControllerCache.getFlickManager(
            'https://example.invalid/one-time/watch-to-end/media.mp4',
          ).flickVideoManager!.videoPlayerController!;
      controller.value = controller.value.copyWith(isPlaying: true);
      await tester.pump();
      expect(finishedReactionIds, isEmpty, reason: 'not before it has ended');

      controller.value = controller.value.copyWith(
        position: controller.value.duration,
        isPlaying: false,
      );
      await drain(tester);

      // The server is asked, once, to erase the exchange...
      expect(finishedReactionIds, [_reactionId]);
      expect(fakeAnalytics.countOf(Events.oneTimeReactionWatched), 1);
      // ...the reaction is gone at once and the photo leaves its trace.
      expect(find.text('Plays once'), findsNothing);
      expect(find.text('One-time photo · reacted'), findsOneWidget);

      // The video package keeps its controls up after a video ends with a
      // year-long timer; cancel it so the test does not end with it pending.
      VideoControllerCache.getFlickManager(
        'https://example.invalid/one-time/watch-to-end/media.mp4',
      ).flickDisplayManager?.handleShowPlayerControls(showWithTimeout: false);
    },
  );

  testWidgets('leaving mid-watch still finishes the exchange', (tester) async {
    await openChat(tester, [
      _oneTimeReactionFromPeer(
        'https://example.invalid/one-time/leave-mid-watch/media.mp4',
      ),
      _oneTimePhoto(mine: true, opened: true),
    ]);

    final controller =
        VideoControllerCache.getFlickManager(
          'https://example.invalid/one-time/leave-mid-watch/media.mp4',
        ).flickVideoManager!.videoPlayerController!;
    controller.value = controller.value.copyWith(isPlaying: true);
    await tester.pump();

    // Leave the chat without reaching the end.
    await tester.pumpWidget(_wrap(const SizedBox.shrink()));
    await drain(tester);

    expect(finishedReactionIds, [_reactionId]);
  });

  testWidgets('a one-time reaction that was never played is left alone', (
    tester,
  ) async {
    await openChat(tester, [
      _oneTimeReactionFromPeer(
        'https://example.invalid/one-time/never-played/media.mp4',
      ),
      _oneTimePhoto(mine: true, opened: true),
    ]);

    await tester.pumpWidget(_wrap(const SizedBox.shrink()));
    await drain(tester);

    expect(finishedReactionIds, isEmpty);
  });

  testWidgets('the server\'s erase signal removes the bubbles on the peer', (
    tester,
  ) async {
    // The recipient's side: their own one-time reaction and the opened media.
    await openChat(tester, [_oneTimePhoto(mine: false, opened: true)]);
    expect(find.byKey(const Key('one-time-opened')), findsOneWidget);

    fakeRealtime.emit(
      _FakeEvent('MessageDeletedEvent', {
        'chatId': _mediaId,
        'roomId': _roomId,
        'deleteType': 'for_everyone',
      }),
    );
    await drain(tester);

    expect(find.byKey(const Key('one-time-opened')), findsNothing);
  });

  testWidgets('the server\'s erase signal leaves a trace of the media on the '
      'peer, which a late conversation answer does not undo', (tester) async {
    await openChat(tester, [_oneTimePhoto(mine: false, opened: true)]);
    expect(find.text('Opened'), findsOneWidget);

    fakeRealtime.emit(
      _FakeEvent('MessageDeletedEvent', {
        'chatId': _mediaId,
        'roomId': _roomId,
        'deleteType': 'one_time_erased',
      }),
    );
    await drain(tester);
    expect(find.text('One-time photo · reacted'), findsOneWidget);

    // A fetch that started before the erase answers now, still holding the
    // media as it was (the fake replays the same conversation).
    await api_access.getInboxMessageRx.getInboxMessage(id: _peerUserId);
    await drain(tester);

    expect(find.text('One-time photo · reacted'), findsOneWidget);
    expect(find.text('Opened'), findsNothing);
  });

  testWidgets('an erased one-timer loaded with the chat shows only its trace', (
    tester,
  ) async {
    await openChat(tester, [
      _oneTimePhoto(mine: false, opened: true).copyWith(oneTimeErased: true),
      _oneTimePhoto(
        mine: true,
      ).copyWith(id: _mediaId + 100, oneTimeErased: true),
    ]);

    // Opened and reacted to on one side; erased unopened on the other.
    expect(find.text('One-time photo · reacted'), findsOneWidget);
    expect(find.text('One-time photo · not opened'), findsOneWidget);
    expect(find.byType(InboxCustomNetworkImage), findsNothing);
    expect(find.text('Tap to view once'), findsNothing);
  });

  testWidgets('a conversation answer that lands after the erase does not '
      'bring the bubbles back', (tester) async {
    await openChat(tester, [_oneTimePhoto(mine: false, opened: true)]);

    fakeRealtime.emit(
      _FakeEvent('MessageDeletedEvent', {
        'chatId': _mediaId,
        'roomId': _roomId,
        'deleteType': 'for_everyone',
      }),
    );
    await drain(tester);
    expect(find.byKey(const Key('one-time-opened')), findsNothing);

    // A fetch that started before the erase answers now, still holding the
    // erased message (the fake replays the same conversation).
    await api_access.getInboxMessageRx.getInboxMessage(id: _peerUserId);
    await drain(tester);

    expect(find.byKey(const Key('one-time-opened')), findsNothing);
  });

  testWidgets('a one-timer that arrives live reloads the chat instead of '
      'showing the broadcast, which carries no link', (tester) async {
    await openChat(tester, []);
    final loader = api_access.getInboxMessageRx as _FakeGetInboxMessageRx;
    final loads = loader.callCount;

    fakeRealtime.emit(
      _FakeEvent('App\\Events\\MessageSendEvent', {
        'chat': {
          'id': _mediaId,
          'sender_id': _peerUserId,
          'receiver_id': _myUserId,
          'room_id': _roomId,
          'text': 'One-time photo. Update Reacti to open it.',
          'file': null,
          'is_blurred': false,
          'media_type': 'image',
          'message_type': 'normal',
          'is_one_time': true,
          'humanize_date': 'now',
          'sender': {'id': _peerUserId, 'first_name': 'Alice'},
          'receiver': {'id': _myUserId, 'first_name': 'Me'},
          'reply_to': null,
        },
      }),
    );
    await drain(tester);

    expect(loader.callCount, loads + 1);
    expect(
      find.text('One-time photo. Update Reacti to open it.'),
      findsNothing,
    );
  });

  testWidgets('a one-timer can be neither quoted nor forwarded', (
    tester,
  ) async {
    await openChat(tester, [_oneTimePhoto(mine: true)]);

    await tester.longPress(find.byKey(const Key('one-time-sent')));
    await drain(tester);

    expect(find.text('Delete'), findsOneWidget, reason: 'the menu opened');
    expect(find.text('Reply'), findsNothing);
    expect(find.text('Forward'), findsNothing);
  });

  testWidgets("a reaction's menu starts with its own rows: Full screen and "
      'Replay', (tester) async {
    const url = 'https://example.invalid/menu/reaction.mp4';
    await openChat(tester, [
      _oneTimeReactionFromPeer(url).copyWith(oneTime: false),
    ]);

    await tester.longPress(find.byKey(const Key('reaction-bubble')));
    await drain(tester);

    expect(find.text('Full screen'), findsOneWidget);
    expect(find.text('Replay'), findsOneWidget);
    expect(find.text('Reply'), findsOneWidget, reason: 'the usual rows stay');
    expect(
      tester.getTopLeft(find.text('Full screen')).dy,
      lessThan(tester.getTopLeft(find.text('Reply')).dy),
    );
    await _stopPlayer(url);
  });

  // The sender's tracker under an ordinary (not one-time) sealed photo:
  // Sealed -> Opened (live, from the read event) -> Reaction back.
  group('seal tracker', () {
    Chat mySealedPhoto() => _oneTimePhoto(mine: true).copyWith(oneTime: false);

    testWidgets('starts at "Sealed" and moves to "Opened" when the peer opens '
        'it', (tester) async {
      await openChat(tester, [mySealedPhoto()]);

      expect(find.byKey(const Key('seal-tracker')), findsOneWidget);
      expect(_currentSealStep(tester), 'Sealed');

      fakeRealtime.emit(
        _FakeEvent('MessageReadEvent', {
          'roomId': _roomId,
          'userId': _peerUserId,
          'messageId': _mediaId,
        }),
      );
      await drain(tester);

      expect(_currentSealStep(tester), 'Opened');
    });

    // On a narrow portrait photo the corner chip had no room for both, and
    // the time was cut off (staging 1255): the status now sits under it.
    testWidgets('the status is a line under the photo, not in its corner', (
      tester,
    ) async {
      await openChat(tester, [mySealedPhoto()]);

      final status = find.byKey(const Key('seal-tracker'));
      expect(
        find.ancestor(of: status, matching: find.byType(MediaMetaChip)),
        findsNothing,
      );
      expect(
        tester.getTopLeft(status).dy,
        greaterThan(tester.getBottomLeft(find.byType(MediaMetaChip).first).dy),
      );
    });

    testWidgets(
      'shows "Reaction back" once a reaction to it is in the thread',
      (tester) async {
        const url = 'https://example.invalid/seal-tracker/reaction.mp4';
        await openChat(tester, [
          _oneTimeReactionFromPeer(url).copyWith(oneTime: false),
          mySealedPhoto().copyWith(isViewed: 1),
        ]);

        expect(_currentSealStep(tester), 'Reaction back');
        await _stopPlayer(url);
      },
    );

    testWidgets('a one-time photo keeps its own tile and gets no tracker', (
      tester,
    ) async {
      await openChat(tester, [_oneTimePhoto(mine: true)]);

      expect(find.byKey(const Key('seal-tracker')), findsNothing);
    });
  });
}

/// The word the seal status in the media's corner shows now.
String _currentSealStep(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('seal-tracker-current'))).data!;

/// Lets a test end with the video at [url] still open: a playing video
/// polls its position on a timer, and the video package keeps its controls
/// up after a video ends with a year-long one; neither may be left pending.
Future<void> _stopPlayer(String url) async {
  final manager = VideoControllerCache.getFlickManager(url);
  await manager.flickVideoManager!.videoPlayerController!.pause();
  manager.flickDisplayManager?.handleShowPlayerControls(showWithTimeout: false);
}

/// Pumps the async chain forward. The loading dialog behind mark-viewed
/// animates forever, so pumpAndSettle() would hang; the last long pump clears
/// the video controls' one-shot auto-hide timer.
Future<void> drain(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pump(const Duration(seconds: 6));
}

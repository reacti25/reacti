// Tests for ClipShareSheet, the sheet behind "Share" on "Watch together":
// the clip is made first (ring, cancel, retry), then goes to the phone's
// share list (with or without the invite line), to Photos, or into Reacti.
// The clip maker, the invite service, the share list and the clipboard are
// faked.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:reacti_app/analytics/analytics_service.dart';
import 'package:reacti_app/analytics/events.dart';
import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/features/chat/logic/clip_recipe.dart';
import 'package:reacti_app/features/chat/logic/pair_timeline.dart';
import 'package:reacti_app/features/chat/presentation/clip_share_sheet.dart';
import 'package:reacti_app/features/chat/presentation/watch_together_screen.dart';
import 'package:reacti_app/features/invite/data/invite_service.dart';
import 'package:reacti_app/helpers/clip_maker.dart';
import 'package:reacti_app/helpers/di.dart';

import '../../../support/fake_analytics_service.dart';
import '../../../support/test_storage.dart';

/// A clip maker the test finishes by hand.
class _FakeClipMaker extends ClipMaker {
  /// Completes or fails the clip being made. Created by [make], inside the
  /// test's own fake clock: one created before the test would never answer.
  late Completer<String> pending;
  final List<String> keys = [];
  int cancels = 0;
  String? saved;
  bool saveWorks = true;
  void Function(double)? progress;

  @override
  bool get available => true;

  @override
  Future<String> make({
    required String key,
    required String mediaUrl,
    required bool mediaIsVideo,
    required String reactionUrl,
    required ClipRecipe recipe,
    void Function(double fraction)? onProgress,
  }) {
    keys.add(key);
    progress = onProgress;
    pending = Completer<String>();
    return pending.future;
  }

  @override
  Future<void> cancel() async => cancels++;

  @override
  Future<bool> saveToPhotos(String path) async {
    saved = path;
    return saveWorks;
  }
}

/// An invite service that answers [code] without the network.
class _FakeInviteService extends InviteService {
  _FakeInviteService(this.code);

  final String? code;

  @override
  Future<String?> mintCode() async => code;
}

const _pair = WatchTogetherPair(
  mediaUrl: 'https://example.invalid/uploads/chat/video.mp4',
  mediaIsVideo: true,
  reactionUrl: 'https://example.invalid/uploads/chat/reaction.mp4',
  reactionLabel: 'Maya',
  reactionId: 42,
);

final _recipe = ClipRecipe(
  mediaAspect: 9 / 16,
  timeline: const PairTimeline(reaction: Duration(seconds: 5)),
);

Future<void> _pumpSheet(
  WidgetTester tester, {
  WatchTogetherPair pair = _pair,
}) async {
  await tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(375, 812),
      builder:
          (_, _) => GetMaterialApp(
            home: Scaffold(body: ClipShareSheet(pair: pair, recipe: _recipe)),
          ),
    ),
  );
  await tester.pump();
}

/// Lets work that was waiting on a fake finish, then redraws.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

/// Lets a toast slide in and run out, so no timer is left pending.
Future<void> _letToastPass(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(seconds: 4));
  await tester.pump(const Duration(seconds: 2));
}

void main() {
  const shareChannel = MethodChannel('dev.fluttercommunity.plus/share');
  late _FakeClipMaker maker;
  late ClipMaker realMaker;
  late InviteService realInvites;
  late FakeAnalyticsService tracked;
  late List<MethodCall> shares;

  /// What the sheet copied, oldest first.
  late List<String> copied;

  setUp(() async {
    await initTestGetStorage();
    await appData.remove(kKeyClipInviteLink);
    realMaker = clipMaker;
    clipMaker = maker = _FakeClipMaker();
    realInvites = InviteService.instance;
    InviteService.instance = _FakeInviteService('abc123');
    tracked = FakeAnalyticsService();
    if (locator.isRegistered<AnalyticsService>()) {
      locator.unregister<AnalyticsService>();
    }
    locator.registerSingleton<AnalyticsService>(tracked);
    shares = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(shareChannel, (call) async {
          shares.add(call);
          return 'net.whatsapp.WhatsApp.ShareExtension';
        });
    copied = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        });
  });

  tearDown(() {
    clipMaker = realMaker;
    InviteService.instance = realInvites;
    locator.unregister<AnalyticsService>();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(shareChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  /// Finishes the clip being made and lets the sheet redraw.
  Future<void> finishClip(WidgetTester tester) async {
    maker.pending.complete('/cache/clips/v1-s42.mp4');
    await _settle(tester);
  }

  /// The properties of the one [event] counted so far.
  Map<String, Object?> only(String event) =>
      tracked.events.singleWhere((e) => e.name == event).props;

  testWidgets('a ring shows while the clip is made, then the three choices', (
    tester,
  ) async {
    await _pumpSheet(tester);

    expect(find.byKey(const Key('clip-share-progress')), findsOneWidget);
    expect(find.byKey(const Key('clip-share-system')), findsNothing);
    // One kept clip per reaction, private and group ids kept apart.
    // The tail says how the reaction is cut (here: around the middle).
    expect(maker.keys, ['v2-s42-13-0-75']);

    maker.progress!(0.5);
    await tester.pump();
    expect(
      tester
          .widget<CircularProgressIndicator>(
            find.byKey(const Key('clip-share-progress')),
          )
          .value,
      0.5,
    );

    await finishClip(tester);

    expect(find.byKey(const Key('clip-share-progress')), findsNothing);
    expect(find.text('Send in Reacti'), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);
    expect(find.text('Save to Photos'), findsOneWidget);
    expect(only(Events.clipMade), containsPair(Props.result, 'success'));
  });

  testWidgets('a group reaction keeps its clip under a group key', (
    tester,
  ) async {
    await _pumpSheet(
      tester,
      pair: const WatchTogetherPair(
        mediaUrl: 'https://example.invalid/a.jpg',
        mediaIsVideo: false,
        reactionUrl: 'https://example.invalid/r.mp4',
        reactionLabel: 'Maya',
        reactionId: 42,
        isGroup: true,
      ),
    );

    expect(maker.keys, ['v2-g42-13-0-75']);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a clip that cannot be made says so, is counted with its '
      'reason, and "Try again" makes it again', (tester) async {
    await _pumpSheet(tester);

    maker.pending.completeError(const ClipFailure('read'));
    await _settle(tester);

    expect(find.text("Couldn't make the clip. Try again."), findsOneWidget);
    expect(only(Events.clipMade), containsPair(Props.failureReason, 'read'));

    await tester.tap(find.byKey(const Key('clip-share-retry')));
    await _settle(tester);
    expect(maker.keys, hasLength(2));

    await finishClip(tester);
    expect(find.text('Share'), findsOneWidget);
  });

  testWidgets('closing the sheet while it works stops the clip', (
    tester,
  ) async {
    await _pumpSheet(tester);

    await tester.pumpWidget(const SizedBox.shrink());

    expect(maker.cancels, 1);
  });

  testWidgets('a finished clip is not cancelled when the sheet closes', (
    tester,
  ) async {
    await _pumpSheet(tester);
    await finishClip(tester);

    await tester.pumpWidget(const SizedBox.shrink());

    expect(maker.cancels, 0);
  });

  testWidgets('Share hands the clip over with "Made with Reacti" and my '
      'invite link, tagged as coming from a clip', (tester) async {
    await _pumpSheet(tester);
    await finishClip(tester);

    await tester.tap(find.byKey(const Key('clip-share-system')));
    await _settle(tester);

    final sent = shares.single.arguments as Map;
    expect(sent['paths'], ['/cache/clips/v1-s42.mp4']);
    expect(sent['text'], startsWith('Made with Reacti\n'));
    expect(sent['text'], endsWith('/i/abc123?s=clip'));
    // WhatsApp on iPhone drops the words, so the same line is copied too.
    expect(copied, [sent['text']]);
    final shared = only(Events.clipShared);
    expect(shared[Props.shareTarget], 'system');
    expect(shared[Props.inviteLine], isTrue);
    expect(shared[Props.shareApp], 'net.whatsapp.WhatsApp.ShareExtension');
  });

  testWidgets('with the switch off the clip goes out alone, and the choice '
      'is remembered', (tester) async {
    await _pumpSheet(tester);
    await finishClip(tester);

    await tester.tap(find.byKey(const Key('clip-share-invite')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('clip-share-system')));
    await _settle(tester);

    expect((shares.single.arguments as Map)['text'], isNull);
    expect(copied, isEmpty);
    expect(only(Events.clipShared)[Props.inviteLine], isFalse);
    expect(appData.read(kKeyClipInviteLink), isFalse);

    // The next sheet starts with the switch off.
    await tester.pumpWidget(const SizedBox.shrink());
    await _pumpSheet(tester);
    await finishClip(tester);
    expect(
      tester
          .widget<SwitchListTile>(find.byKey(const Key('clip-share-invite')))
          .value,
      isFalse,
    );
  });

  testWidgets('Save to Photos saves the clip and says so', (tester) async {
    await _pumpSheet(tester);
    await finishClip(tester);

    await tester.tap(find.byKey(const Key('clip-share-save')));
    await _settle(tester);

    expect(maker.saved, '/cache/clips/v1-s42.mp4');
    expect(find.text('Saved to Photos'), findsOneWidget);
    expect(only(Events.clipShared)[Props.shareTarget], 'save');
    await _letToastPass(tester);
  });

  testWidgets('a refused save explains where to allow it', (tester) async {
    maker.saveWorks = false;
    await _pumpSheet(tester);
    await finishClip(tester);

    await tester.tap(find.byKey(const Key('clip-share-save')));
    await _settle(tester);

    expect(
      find.text("Couldn't save. Allow Reacti to add to Photos in Settings."),
      findsOneWidget,
    );
    expect(tracked.events.where((e) => e.name == Events.clipShared), isEmpty);
    await _letToastPass(tester);
  });

  testWidgets('Send in Reacti opens the "choose who" screen', (tester) async {
    await _pumpSheet(tester);
    await finishClip(tester);

    await tester.tap(find.byKey(const Key('clip-share-reacti')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Send to'), findsOneWidget);
  });
}

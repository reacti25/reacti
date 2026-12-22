// "Watch together" on a device, against the throwaway test server: the app's
// account sent a video, a scripted friend's reaction came back, and the app
// opens the two side by side. Both halves must really play, and opening the
// reaction there must count as watching it.
//
// The reaction is uploaded by the script, so this runs on the iPhone
// simulator too, which has no camera. That a real recording carries its
// timing number is checked in patent_loop_test.dart.
//
// The reaction is a video of a real face that glides from the top-left to
// the bottom-right of the picture. The phone's own face finder must find it
// and follow it, and the reaction circle in the chat must show it framed
// around the face (face framing, docs/PLAN-face-framing-2026-12-12.md).
//
// A tap on the progress line must move both halves to that moment.
//
// The journey goes on to Share: the clip is made on the device and sent into
// the smoke group, where it must arrive as a normal tall video that ends on
// the end card.
//
// Driven by the testing lab (.github/workflows/testing-lab.yml). Plan:
// docs/PLAN-watch-together-2026-12-10.md, step 1.

import 'dart:convert';
import 'dart:io' show Platform;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:reacti_app/features/chat/logic/clip_recipe.dart';
import 'package:reacti_app/features/chat/presentation/widget/face_framed_video.dart';
import 'package:reacti_app/features/chat/presentation/widget/receiver_message_widget.dart';
import 'package:reacti_app/helpers/clip_maker.dart';
import 'package:reacti_app/main.dart' as app;
import 'package:reacti_app/networks/endpoints.dart' as endpoints;
import 'package:video_player/video_player.dart';

import 'support/app_session.dart';
import 'support/e2e_api.dart';
import 'support/host.dart';
import 'support/wait.dart';

/// A real video WITH sound, for the media. The lab's server hands it out
/// (e2e_backend.sh puts it under public/). Sound matters: the clip maker
/// keeps the reaction's sound, and a silent file never runs that part of it
/// (how a clip that hung on a real iPhone passed here).
const _clipFile = 'lab_clip_with_sound.mp4';

/// The reaction: six seconds of a real face gliding from the top-left to the
/// bottom-right of a tall picture, with a sound track too, stored lying on
/// its side with a "turn me" note as an Android phone stores a recording
/// (see e2e_backend.sh).
const _faceFile = 'lab_face_clip.mp4';

/// Downloads [address] whole.
Future<List<int>> _download(String address) async {
  final reply = await Dio().get<List<int>>(
    address,
    options: Options(responseType: ResponseType.bytes),
  );
  return reply.data!;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a returned reaction opens beside its video, both play, and it '
      'counts as watched', (tester) async {
    final bravo = await E2eUser.login(endpoints.url, userBEmail);
    final alpha = await E2eUser.login(endpoints.url, userAEmail);
    // endpoints.url is the server's /api address; files sit beside it.
    final files = endpoints.url.replaceFirst(RegExp(r'/api/?$'), '');
    final clip = await _download('$files/$_clipFile');
    final face = await _download('$files/$_faceFile');

    // alpha (this phone's account) sent a video; bravo opened it and their
    // reaction came back.
    final mediaId = await alpha.sendFile(bravo.id, clip, 'media.mp4');
    await bravo.markViewed(mediaId);
    final reactionId = await bravo.sendReaction(
      alpha.id,
      face,
      replyTo: mediaId,
      mediaOffsetMs: -200,
    );

    await startLoggedIn(tester, app.main, userAEmail);
    await pumpUntilFound(tester, find.text('Smoke Bravo'));
    await tester.tap(find.text('Smoke Bravo'));

    // Earlier journeys leave other reactions in this chat: tap this one.
    // A tap on the reaction itself opens Watch together.
    final button = find.descendant(
      of: find.byWidgetPredicate(
        (w) => w is ReceiverMessageWidget && w.messageId == reactionId,
      ),
      matching: find.byKey(const Key('reaction-open')),
    );
    await pumpUntilFound(tester, button);
    await tester.ensureVisible(button);
    await tester.pump(const Duration(seconds: 1));

    await seeTheCircleFramed(tester, reactionId);

    await tester.tap(button);

    // Both halves are on screen...
    final pair = find.byKey(const Key('watch-together-pair'));
    // "Couldn't play this" is a failure of its own: say so at once. The
    // lab's screenshot can come too late to show what was on screen.
    await waitFor(
      () async {
        final refused = find.byKey(const Key('watch-together-retry'));
        if (refused.evaluate().isNotEmpty) {
          fail('Watch together could not play the two files');
        }
        return pair.evaluate().isNotEmpty;
      },
      what: 'the media and the reaction side by side',
      tester: tester,
    );
    expect(find.byKey(const Key('watch-together-media')), findsOneWidget);
    expect(find.byKey(const Key('watch-together-reaction')), findsOneWidget);

    // ...and both are really moving, not just loaded.
    await waitFor(
      () async {
        final players =
            tester
                .widgetList<VideoPlayer>(
                  find.descendant(of: pair, matching: find.byType(VideoPlayer)),
                )
                .toList();
        return players.length == 2 &&
            players.every((p) => p.controller.value.position > Duration.zero);
      },
      what: 'the video and the reaction to both play',
      tester: tester,
      timeout: const Duration(minutes: 2),
    );
    // The bar follows on the screen's own clock, a moment after the players
    // start: wait for it, do not read it the instant they move.
    await waitFor(
      () async =>
          tester
              .widget<LinearProgressIndicator>(
                find.byKey(const Key('watch-together-progress')),
              )
              .value! >
          0,
      what: 'the progress bar to move',
      tester: tester,
    );

    // A picture of the screen for a person to look at
    // (watch_together-pair.png in the lab's files).
    askHost('screenshot pair');
    await _draw(tester, 3);

    // A tap on the face watches the reaction alone, the media in a small
    // window in the corner (watch_together-alone.png); a tap on that window
    // brings the two back side by side.
    await tester.tap(find.byKey(const Key('watch-together-reaction')));
    await _draw(tester, 1);
    expect(
      tester.getSize(find.byKey(const Key('watch-together-reaction'))),
      tester.getSize(pair),
    );
    askHost('screenshot alone');
    await _draw(tester, 3);
    await tester.tap(find.byKey(const Key('watch-together-media')));
    await _draw(tester, 1);

    await jumpToTheMiddle(tester);

    await followTheFace(
      _playerOf(tester, 'watch-together-reaction').dataSource,
    );

    // Watching it here is watching it: bravo's "watched" mark fills.
    await waitFor(
      () async => (await bravo.conversation(alpha.id)).any(
        (m) =>
            m['id'] == reactionId &&
            (m['is_viewed'] == true || m['is_viewed'] == 1),
      ),
      what: 'the reaction to be marked watched',
      tester: tester,
    );

    // Sharing the pair as one clip, made by the phone's own video tools.
    await shareClipToGroup(tester, alpha);

    await tester.tap(find.byKey(const Key('watch-together-close')));
    await letPopupsFinish(tester);
  });
}

/// Draws frames for [seconds]. The lab draws a frame only when pumped, so
/// this is what keeps the screen alive while the host takes a picture.
Future<void> _draw(WidgetTester tester, int seconds) async {
  for (var i = 0; i < seconds * 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The player inside the half of the pair keyed [half].
VideoPlayerController _playerOf(WidgetTester tester, String half) =>
    tester
        .widget<VideoPlayer>(
          find.descendant(
            of: find.byKey(Key(half)),
            matching: find.byType(VideoPlayer),
          ),
        )
        .controller;

/// In the chat: the bubble of the reaction [reactionId] must come to show
/// the picture moved in on the face. The face in the lab's reaction is
/// small, so a bubble that found it lays the picture out bigger than a plain
/// fill would; one that did not keeps the plain fill for ever.
Future<void> seeTheCircleFramed(WidgetTester tester, int reactionId) async {
  final circle = find.descendant(
    of: find.byWidgetPredicate(
      (w) => w is ReceiverMessageWidget && w.messageId == reactionId,
    ),
    matching: find.byType(FaceFramedVideo),
  );
  final picture = find.descendant(
    of: circle,
    matching: find.byKey(const Key('face-framed-picture')),
  );
  await waitFor(
    () async =>
        picture.evaluate().isNotEmpty &&
        tester.getSize(picture).width > tester.getSize(circle).width * 1.2,
    what: 'the reaction bubble to move in on the face',
    tester: tester,
    // The phone downloads the reaction and looks at it twice a second.
    timeout: const Duration(minutes: 3),
  );
  // A picture of the framed circle for a person to look at
  // (watch_together-face-circle.png in the lab's files).
  await _draw(tester, 1);
  askHost('screenshot face-circle');
  await _draw(tester, 3);
}

/// The phone's own face finder must find the face in the reaction at
/// [address] in most of the moments it looks at, and see it go from the
/// top-left towards the bottom-right, as it does.
Future<void> followTheFace(String address) async {
  final answer = await clipMaker.trackFace(address);
  debugPrint('watch_together: the face finder answered $answer');
  expect(answer, isNotNull, reason: 'the phone could not look at the video');
  final looked = answer!.first;
  final sightings = (answer.length - 1) ~/ 5;
  expect(looked, greaterThanOrEqualTo(6));
  expect(
    sightings,
    greaterThanOrEqualTo(looked * 0.6),
    reason: 'a face in $sightings of $looked moments',
  );
  // Each sighting is a time and a box: left, top, width, height.
  Offset middle(int sighting) {
    final at = 1 + sighting * 5;
    return Offset(
      answer[at + 1] + answer[at + 3] / 2,
      answer[at + 2] + answer[at + 4] / 2,
    );
  }

  final first = middle(0), last = middle(sightings - 1);
  expect(first.dx, lessThan(0.45), reason: 'starts on the left: $first');
  expect(first.dy, lessThan(0.45), reason: 'starts at the top: $first');
  expect(last.dx, greaterThan(0.5), reason: 'ends on the right: $last');
  expect(last.dy, greaterThan(0.5), reason: 'ends at the bottom: $last');
}

/// On "Watch together": pauses the pair (a tap on the media: one on the
/// face would make it fill the screen instead), taps the middle of the
/// progress line and waits for both halves to be at the pair's middle, then lets the
/// pair carry on.
Future<void> jumpToTheMiddle(WidgetTester tester) async {
  final reaction = _playerOf(tester, 'watch-together-reaction');
  final media = _playerOf(tester, 'watch-together-media');
  // The camera ran 0.2 s before the media appeared (mediaOffsetMs: -200):
  // the pair is the reaction without that part.
  const lead = Duration(milliseconds: 200);
  final half = (reaction.value.duration - lead) * 0.5;

  await tester.tap(find.byKey(const Key('watch-together-media')));
  await pumpUntilFound(tester, find.byKey(const Key('watch-together-paused')));
  await tester.tapAt(
    tester.getCenter(find.byKey(const Key('watch-together-scrub'))),
  );
  bool near(Duration at, Duration wanted) =>
      (at - wanted).inMilliseconds.abs() < 400;
  await waitFor(
    () async =>
        near(reaction.value.position, half + lead) &&
        near(media.value.position, half),
    what:
        'both halves at the middle after a tap on the line '
        '(wanted reaction ${half + lead} and media $half)',
    tester: tester,
  );
  expect(
    tester
        .widget<LinearProgressIndicator>(
          find.byKey(const Key('watch-together-progress')),
        )
        .value,
    closeTo(0.5, 0.05),
  );

  await tester.tap(find.byKey(const Key('watch-together-media')));
  await waitFor(
    () async =>
        find.byKey(const Key('watch-together-paused')).evaluate().isEmpty,
    what: 'the pair to carry on',
    tester: tester,
  );
}

/// From "Watch together": makes the clip of the pair on screen and sends it
/// into the smoke group with "Send in Reacti". What arrives must be a normal
/// video (not a reaction): tall, playable, and as long as the part of the
/// reaction the pair plays plus the end card. Leaves the app back on "Watch
/// together".
Future<void> shareClipToGroup(WidgetTester tester, E2eUser alpha) async {
  final groupId = await alpha.groupId(smokeGroupName);
  final before = {for (final m in await alpha.groupMessages(groupId)) m['id']};
  final reaction =
      tester
          .widget<VideoPlayer>(
            find.descendant(
              of: find.byKey(const Key('watch-together-reaction')),
              matching: find.byType(VideoPlayer),
            ),
          )
          .controller;

  await tester.tap(find.byKey(const Key('watch-together-share')));
  // The clip is made on the device: slow on a busy simulator.
  final sendInReacti = find.byKey(const Key('clip-share-reacti'));
  final tryAgain = find.byKey(const Key('clip-share-retry'));
  await pumpUntilFound(
    tester,
    find.byWidgetPredicate(
      (w) =>
          w.key == const Key('clip-share-reacti') ||
          w.key == const Key('clip-share-retry'),
      description: 'the finished clip, or "Try again"',
    ),
    timeout: const Duration(minutes: 4),
  );
  // The Android emulator's own video decoder (libcodec2_goldfish_avcdec, not
  // on any real phone) can crash, and takes the clip with it. The
  // app then offers "Try again": press it once, as a person would. A second
  // failure, or any failure on the iPhone, still fails the journey.
  if (Platform.isAndroid && tryAgain.evaluate().isNotEmpty) {
    debugPrint('The first clip failed; trying again once.');
    await tester.tap(tryAgain);
  }
  await pumpUntilFound(
    tester,
    sendInReacti,
    timeout: const Duration(minutes: 4),
  );
  await tester.pump(const Duration(seconds: 1));
  // The sheet's three choices, for a person to look at.
  askHost('screenshot share-sheet');
  await _draw(tester, 3);
  await tester.tap(sendInReacti);

  final group = find.widgetWithText(CheckboxListTile, smokeGroupName);
  await pumpUntilFound(tester, group);
  // The screen slides in: a tap mid-animation misses the row.
  await tester.pump(const Duration(seconds: 1));
  await tester.tap(group);
  await pumpUntilFound(tester, find.byType(FloatingActionButton));
  await tester.pump(const Duration(seconds: 1));
  await tester.tap(find.byType(FloatingActionButton));

  Map<String, dynamic>? clip;
  await waitFor(
    () async {
      final fresh = (await alpha.groupMessages(groupId)).where(
        (m) =>
            !before.contains(m['id']) &&
            m['sender_id'] == alpha.id &&
            m['media_type'] == 'video',
      );
      clip = fresh.isEmpty ? null : fresh.first;
      return clip != null;
    },
    what: 'the clip to reach the group as a video',
    tester: tester,
    timeout: const Duration(minutes: 3),
  );
  expect(clip!['message_type'], isNot('reaction'));

  // The file that arrived is the recipe's picture (the lab's video is wide,
  // so 9:16; a tall media's clip is shaped to its pair), and lasts as long
  // as the reaction minus the 0.2 s the camera ran before the media, plus
  // the end card.
  final arrived = VideoPlayerController.networkUrl(
    Uri.parse('${clip!['file']}'),
  );
  addTearDown(arrived.dispose);
  await arrived.initialize();
  // Sides, not width and height: Android writes a tall video lying on its
  // side with a "turn me" note, and players differ in which way they report
  // that. Any player shows it upright.
  expect(arrived.value.size.shortestSide, 720);
  expect(arrived.value.size.longestSide, 1280);
  final expected =
      reaction.value.duration -
      const Duration(milliseconds: 200) +
      const Duration(milliseconds: ClipRecipe.endCardMs);
  expect(
    (arrived.value.duration - expected).inMilliseconds.abs(),
    lessThan(500),
    reason: 'clip ${arrived.value.duration}, expected about $expected',
  );

  // The reaction's sound came along: the file holds an AAC sound track
  // ("mp4a" names one inside an mp4).
  final bytes = await _download('${clip!['file']}');
  expect(
    latin1.decode(bytes).contains('mp4a'),
    isTrue,
    reason: 'the clip has no sound track',
  );

  // Back from the "choose who" screen the sheet is still up.
  await pumpUntilFound(tester, sendInReacti);
  final navigator = Navigator.of(tester.element(sendInReacti));

  // Nothing above can tell whether the two halves sit where they should, or
  // which way up: the lab keeps a picture of the arrived clip playing, for a
  // person to look at (watch_together-shared-clip.png in the lab's files).
  navigator.push(
    MaterialPageRoute<void>(
      builder:
          (_) => ColoredBox(
            color: Colors.black,
            child: Center(
              child: AspectRatio(
                aspectRatio: arrived.value.aspectRatio,
                child: VideoPlayer(arrived),
              ),
            ),
          ),
    ),
  );
  await arrived.setVolume(0);
  await arrived.play();
  // Step through the screen's slide-in and a moment of the clip, and keep
  // drawing while the host takes its picture.
  await _draw(tester, 2);
  askHost('screenshot shared-clip');
  await _draw(tester, 4);
  // And of how it ends: the clip runs out and stays on its last picture,
  // the end card (watch_together-shared-clip-end.png).
  await arrived.seekTo(
    arrived.value.duration - const Duration(milliseconds: 1000),
  );
  await arrived.play();
  await _draw(tester, 3);
  askHost('screenshot shared-clip-end');
  await _draw(tester, 4);
  navigator.pop();
  await tester.pump(const Duration(seconds: 1));

  // Close the sheet.
  navigator.pop();
  await tester.pump(const Duration(seconds: 1));
}

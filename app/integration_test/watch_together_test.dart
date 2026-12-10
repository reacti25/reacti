// "Watch together" on a device, against the throwaway test server: the app's
// account sent a video, a scripted friend's reaction came back, and the app
// opens the two side by side. Both halves must really play, and opening the
// reaction there must count as watching it.
//
// The reaction is uploaded by the script, so this runs on the iPhone
// simulator too, which has no camera. That a real recording carries its
// timing number is checked in patent_loop_test.dart.
//
// Driven by the testing lab (.github/workflows/testing-lab.yml). Plan:
// docs/PLAN-watch-together-2026-12-10.md, step 1.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:reacti_app/features/chat/presentation/widget/receiver_message_widget.dart';
import 'package:reacti_app/main.dart' as app;
import 'package:reacti_app/networks/endpoints.dart' as endpoints;
import 'package:video_player/video_player.dart';

import 'support/app_session.dart';
import 'support/e2e_api.dart';
import 'support/wait.dart';

/// A real video from the app's own assets, for both the media and the
/// reaction: the players only need files they can play.
const _clipAsset = 'assets/demo/friend_moment.mp4';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a returned reaction opens beside its video, both play, and it '
      'counts as watched', (tester) async {
    final bravo = await E2eUser.login(endpoints.url, userBEmail);
    final alpha = await E2eUser.login(endpoints.url, userAEmail);
    final clip = (await rootBundle.load(_clipAsset)).buffer.asUint8List();

    // alpha (this phone's account) sent a video; bravo opened it and their
    // reaction came back.
    final mediaId = await alpha.sendFile(bravo.id, clip, 'media.mp4');
    await bravo.markViewed(mediaId);
    final reactionId = await bravo.sendReaction(
      alpha.id,
      clip,
      replyTo: mediaId,
      mediaOffsetMs: -200,
    );

    await startLoggedIn(tester, app.main, userAEmail);
    await pumpUntilFound(tester, find.text('Smoke Bravo'));
    await tester.tap(find.text('Smoke Bravo'));

    // Earlier journeys leave other reactions in this chat: tap this one's.
    final button = find.descendant(
      of: find.byWidgetPredicate(
        (w) => w is ReceiverMessageWidget && w.messageId == reactionId,
      ),
      matching: find.byKey(const Key('reaction-watch-together')),
    );
    await pumpUntilFound(tester, button);
    await tester.ensureVisible(button);
    await tester.pump(const Duration(seconds: 1));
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

    await tester.tap(find.byKey(const Key('watch-together-close')));
    await letPopupsFinish(tester);
  });
}

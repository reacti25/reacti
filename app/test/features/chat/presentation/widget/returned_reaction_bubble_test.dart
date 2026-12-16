// Tests for ReturnedReactionBubble, the layout of a reaction someone sent
// back. Uses a plain box for the clip: playback belongs to the receiver
// bubble and is covered by its own tests.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/presentation/widget/returned_reaction_bubble.dart';

import '../../../../support/widget_harness.dart';

void main() {
  const clip = ColoredBox(key: Key('clip'), color: Colors.black);

  test('title names the reactor, or says "Reaction" without a name', () {
    const named = ReturnedReactionBubble(
      name: 'Maya',
      subtitle: '18:41',
      video: clip,
    );
    const unnamed = ReturnedReactionBubble(
      name: ' ',
      subtitle: '18:41',
      video: clip,
    );
    expect(named.title, "Maya's reaction");
    expect(unnamed.title, 'Reaction');
  });

  testWidgets('shows the clip inside the ring, with the subtitle', (
    tester,
  ) async {
    await pumpInApp(
      tester,
      const ReturnedReactionBubble(
        name: 'Maya',
        subtitle: '18:41',
        video: clip,
      ),
    );

    expect(
      find.descendant(
        of: find.byKey(const Key('reaction-ring')),
        matching: find.byKey(const Key('clip')),
      ),
      findsOneWidget,
    );
    expect(find.text('18:41'), findsOneWidget);
  });

  testWidgets('the circle is round, and shrinks to fit a narrow column', (
    tester,
  ) async {
    const bubble = ReturnedReactionBubble(
      name: 'Maya',
      subtitle: '18:41',
      video: clip,
    );
    await pumpInApp(tester, bubble);
    final wide = tester.getSize(find.byKey(const Key('clip')));
    expect(wide.width, wide.height);

    // A group's reaction cluster gives the bubble less room than the circle
    // would like: it gets smaller, never oval, never cut off.
    await pumpInApp(tester, const SizedBox(width: 150, child: bubble));
    final narrow = tester.getSize(find.byKey(const Key('clip')));
    expect(narrow.width, narrow.height);
    expect(narrow.width, lessThan(wide.width));
    expect(
      tester.getSize(find.byKey(const Key('reaction-ring'))).width,
      lessThanOrEqualTo(150),
    );
  });

  testWidgets('"Replay" calls back, full screen calls back', (tester) async {
    var replays = 0;
    var fullScreens = 0;
    // Scrollable: on the small test screen the buttons sit below the circle,
    // as they would under the fold in a real thread.
    await pumpInApp(
      tester,
      SingleChildScrollView(
        child: ReturnedReactionBubble(
          name: 'Maya',
          subtitle: '18:41',
          video: clip,
          onReplay: () => replays++,
          onFullScreen: () => fullScreens++,
        ),
      ),
    );

    await tester.ensureVisible(find.text('Replay'));
    await tester.tap(find.text('Replay'));
    await tester.tap(find.byKey(const Key('reaction-full-screen')));

    expect(replays, 1);
    expect(fullScreens, 1);
  });

  testWidgets('without callbacks there are no buttons (a one-time reaction)', (
    tester,
  ) async {
    await pumpInApp(
      tester,
      const ReturnedReactionBubble(
        name: 'Maya',
        subtitle: 'Plays once',
        video: clip,
      ),
    );

    expect(find.text('Replay'), findsNothing);
    expect(find.byKey(const Key('reaction-full-screen')), findsNothing);
  });

  testWidgets('shows the original thumbnail when given one', (tester) async {
    await pumpInApp(
      tester,
      const ReturnedReactionBubble(
        name: 'Maya',
        subtitle: '18:41',
        video: clip,
        original: ColoredBox(key: Key('original'), color: Colors.orange),
      ),
    );

    expect(find.byKey(const Key('original')), findsOneWidget);
  });

  testWidgets('tapping the original thumbnail calls back', (tester) async {
    var taps = 0;
    await pumpInApp(
      tester,
      ReturnedReactionBubble(
        name: 'Maya',
        subtitle: '18:41',
        video: clip,
        original: const ColoredBox(color: Colors.orange),
        onOriginalTap: () => taps++,
      ),
    );

    await tester.tap(find.byKey(const Key('reaction-original')));
    expect(taps, 1);

    // And through a screen reader.
    final semantics = tester.ensureSemantics();
    await tester.pump();
    tester.semantics.tap(
      find.semantics.byLabel('Your photo this reaction answers'),
    );
    expect(taps, 2);
    semantics.dispose();
  });

  testWidgets('my own reaction is titled "Your reaction" and carries the '
      'mark after its time', (tester) async {
    await pumpInApp(
      tester,
      const ReturnedReactionBubble(
        outgoing: true,
        name: null,
        subtitle: '18:41',
        video: clip,
        trailing: Icon(Icons.circle, key: Key('watched-dot')),
      ),
    );

    expect(find.text('Your reaction'), findsOneWidget);
    expect(find.byKey(const Key('watched-dot')), findsOneWidget);
  });

  testWidgets('"Watch together" shows only when there is a pair to open, and '
      'opens it', (tester) async {
    await pumpInApp(
      tester,
      const ReturnedReactionBubble(
        name: 'Maya',
        subtitle: '18:41',
        video: clip,
      ),
    );
    expect(find.byKey(const Key('reaction-watch-together')), findsNothing);

    var opened = 0;
    await pumpInApp(
      tester,
      ReturnedReactionBubble(
        name: 'Maya',
        subtitle: '18:41',
        video: clip,
        onWatchTogether: () => opened++,
      ),
    );
    expect(find.text('Watch together'), findsOneWidget);

    // The bubble is taller than the test viewport: bring the button in.
    await tester.ensureVisible(
      find.byKey(const Key('reaction-watch-together')),
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('reaction-watch-together')));
    expect(opened, 1);
  });

  testWidgets('with "Watch together" the three actions share one line: it is '
      'the pill, and Replay steps back to a round button that still works', (
    tester,
  ) async {
    var replays = 0;
    await pumpInApp(
      tester,
      SingleChildScrollView(
        child: ReturnedReactionBubble(
          outgoing: true,
          name: null,
          subtitle: '18:41',
          video: clip,
          onReplay: () => replays++,
          onFullScreen: () {},
          onWatchTogether: () {},
        ),
      ),
    );
    final together = find.byKey(const Key('reaction-watch-together'));
    final replay = find.byKey(const Key('reaction-replay'));
    final fullScreen = find.byKey(const Key('reaction-full-screen'));

    expect(find.text('Replay'), findsNothing);
    expect(find.byTooltip('Replay'), findsOneWidget);
    expect(tester.getCenter(replay).dy, tester.getCenter(together).dy);
    expect(tester.getCenter(fullScreen).dy, tester.getCenter(together).dy);
    expect(
      tester.getCenter(together).dx,
      lessThan(tester.getCenter(replay).dx),
    );

    await tester.ensureVisible(replay);
    await tester.tap(replay);
    expect(replays, 1);
  });
}

// Tests for ReturnedReactionBubble, a reaction drawn as one media message:
// the face fills a photo-shaped bubble, the original is pinned in its
// corner, the time sits in the other corner. Uses a plain box for the clip:
// playback belongs to the message bubbles and is covered by their tests.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/presentation/widget/media_meta_chip.dart';
import 'package:reacti_app/features/chat/presentation/widget/returned_reaction_bubble.dart';

import '../../../../support/widget_harness.dart';

void main() {
  const clip = ColoredBox(key: Key('clip'), color: Colors.black);
  const photo = ColoredBox(key: Key('photo'), color: Colors.blue);

  test('label names the reactor, says "Your reaction" for mine, and '
      '"Reaction" without a name', () {
    const named = ReturnedReactionBubble(name: 'Maya', meta: '', video: clip);
    const unnamed = ReturnedReactionBubble(name: ' ', meta: '', video: clip);
    const mine = ReturnedReactionBubble(outgoing: true, meta: '', video: clip);
    expect(named.label, "Maya's reaction");
    expect(unnamed.label, 'Reaction');
    expect(mine.label, 'Your reaction');
  });

  test('the corner says the name only when asked to', () {
    const oneToOne = ReturnedReactionBubble(
      name: 'Maya',
      meta: '18:41',
      video: clip,
    );
    const group = ReturnedReactionBubble(
      name: 'Maya',
      nameInCorner: true,
      meta: '18:41',
      video: clip,
    );
    expect(oneToOne.cornerText, '18:41');
    expect(group.cornerText, 'Maya · 18:41');
  });

  testWidgets('the clip fills a portrait bubble with the time in a corner '
      'chip, and nothing else around it', (tester) async {
    await pumpInApp(
      tester,
      const ReturnedReactionBubble(name: 'Maya', meta: '18:41', video: clip),
    );

    final bubble = tester.getSize(find.byKey(const Key('reaction-bubble')));
    expect(tester.getSize(find.byKey(const Key('clip'))), bubble);
    expect(bubble.width / bubble.height, closeTo(3 / 4, 0.01));
    expect(
      find.descendant(
        of: find.byType(MediaMetaChip),
        matching: find.text('18:41'),
      ),
      findsOneWidget,
    );
    // No buttons, no title row: the bubble is the media alone.
    expect(find.byType(IconButton), findsNothing);
    expect(find.textContaining('reaction'), findsNothing);
  });

  testWidgets('fills a narrow column (a cell of the group grid) instead of '
      'spilling out of it', (tester) async {
    const bubble = ReturnedReactionBubble(meta: '18:41', video: clip);
    await pumpInApp(tester, bubble);
    final wide = tester.getSize(find.byKey(const Key('reaction-bubble')));

    await pumpInApp(
      tester,
      const Center(child: SizedBox(width: 120, child: bubble)),
    );
    final narrow = tester.getSize(find.byKey(const Key('reaction-bubble')));
    expect(narrow.width, 120);
    expect(narrow.width, lessThan(wide.width));
    expect(narrow.width / narrow.height, closeTo(3 / 4, 0.01));
  });

  testWidgets('a tap anywhere on the face runs onTap', (tester) async {
    var taps = 0;
    await pumpInApp(
      tester,
      ReturnedReactionBubble(meta: '18:41', video: clip, onTap: () => taps++),
    );

    await tester.tap(find.byKey(const Key('reaction-bubble')));
    expect(taps, 1);
  });

  testWidgets('without onTap the tap reaches the clip itself (a one-time '
      'reaction plays from its own player)', (tester) async {
    var clipTaps = 0;
    await pumpInApp(
      tester,
      ReturnedReactionBubble(
        meta: 'Plays once',
        video: GestureDetector(
          key: const Key('clip'),
          onTap: () => clipTaps++,
          child: const ColoredBox(color: Colors.black),
        ),
      ),
    );

    expect(find.byKey(const Key('reaction-open')), findsNothing);
    await tester.tap(find.byKey(const Key('clip')));
    expect(clipTaps, 1);
  });

  testWidgets('pins the original in the corner; its tap is its own', (
    tester,
  ) async {
    var originalTaps = 0;
    var bubbleTaps = 0;
    await pumpInApp(
      tester,
      ReturnedReactionBubble(
        meta: '18:41',
        video: clip,
        original: photo,
        onOriginalTap: () => originalTaps++,
        onTap: () => bubbleTaps++,
      ),
    );

    final sticker = find.byKey(const Key('reaction-original'));
    expect(
      find.descendant(of: sticker, matching: find.byKey(const Key('photo'))),
      findsOneWidget,
    );
    // Top-left corner of the face, inside it.
    final bubble = tester.getRect(find.byKey(const Key('reaction-bubble')));
    final pinned = tester.getRect(sticker);
    expect(pinned.left, greaterThan(bubble.left));
    expect(pinned.top, greaterThan(bubble.top));
    expect(pinned.center.dx, lessThan(bubble.center.dx));
    expect(pinned.center.dy, lessThan(bubble.center.dy));

    await tester.tap(sticker);
    expect(originalTaps, 1);
    expect(bubbleTaps, 0);
  });

  testWidgets('no sticker without an original', (tester) async {
    await pumpInApp(
      tester,
      const ReturnedReactionBubble(meta: '18:41', video: clip),
    );
    expect(find.byKey(const Key('reaction-original')), findsNothing);
  });

  testWidgets('the trailing mark sits in the corner chip', (tester) async {
    await pumpInApp(
      tester,
      const ReturnedReactionBubble(
        outgoing: true,
        meta: '18:41',
        video: clip,
        trailing: SizedBox(key: Key('dot'), width: 8, height: 8),
      ),
    );
    expect(
      find.descendant(
        of: find.byType(MediaMetaChip),
        matching: find.byKey(const Key('dot')),
      ),
      findsOneWidget,
    );
  });

  testWidgets('mine sits against the right edge, a friend\'s the left', (
    tester,
  ) async {
    Future<double> leftOf(bool outgoing) async {
      await pumpInApp(
        tester,
        Align(
          alignment: outgoing ? Alignment.centerRight : Alignment.centerLeft,
          child: ReturnedReactionBubble(
            outgoing: outgoing,
            meta: '18:41',
            video: clip,
          ),
        ),
      );
      return tester.getTopLeft(find.byKey(const Key('reaction-bubble'))).dx;
    }

    expect(await leftOf(true), greaterThan(await leftOf(false)));
  });

  testWidgets('a screen reader hears whose reaction it is, can open it, and '
      'can open the photo it answers', (tester) async {
    final semantics = tester.ensureSemantics();
    var opened = 0;
    var originals = 0;
    await pumpInApp(
      tester,
      ReturnedReactionBubble(
        name: 'Maya',
        meta: '18:41',
        video: clip,
        original: photo,
        onOriginalTap: () => originals++,
        onTap: () => opened++,
      ),
    );

    expect(find.bySemanticsLabel(RegExp("Maya's reaction")), findsOneWidget);
    tester.semantics.tap(find.semantics.byLabel(RegExp("Maya's reaction")));
    expect(opened, 1);
    tester.semantics.tap(
      find.semantics.byLabel('The photo this reaction answers'),
    );
    expect(originals, 1);
    semantics.dispose();
  });
}

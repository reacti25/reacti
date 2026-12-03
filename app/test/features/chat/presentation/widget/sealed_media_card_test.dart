// Unit tests for SealedMediaCard's own wording and texture. The card's place
// in the patent flow (no image, tap still opens) is covered by
// test/features/chat/widget/receiver_message_widget_test.dart and
// patent_flow_interactive_test.dart.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/presentation/widget/sealed_media_card.dart';

import '../../../../support/widget_harness.dart';

void main() {
  group('reactionLine', () {
    test('names the sender in a one-to-one chat', () {
      const card = SealedMediaCard(
        mediaKind: 'image',
        oneTime: false,
        isGroup: false,
        firstName: 'Noa',
      );
      expect(card.reactionLine, 'Your reaction will be shared with Noa');
    });

    test('falls back to "the sender" when the name is missing', () {
      const card = SealedMediaCard(
        mediaKind: 'image',
        oneTime: false,
        isGroup: false,
        firstName: '  ',
      );
      expect(card.reactionLine, 'Your reaction will be shared with the sender');
    });

    test('says "the group" in a group, whoever sent it', () {
      const card = SealedMediaCard(
        mediaKind: 'video',
        oneTime: false,
        isGroup: true,
        firstName: 'Noa',
      );
      expect(card.reactionLine, 'Your reaction will be shared with the group');
    });
  });

  testWidgets('shows no "Sealed" title, only how to open it', (tester) async {
    await pumpInApp(
      tester,
      const SealedMediaCard(mediaKind: 'video', oneTime: false, isGroup: false),
    );
    expect(find.textContaining('Sealed'), findsNothing);
    expect(find.text(SealedMediaCard.openLabel), findsOneWidget);
  });

  testWidgets('still tells a screen reader it is a sealed video', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpInApp(
      tester,
      const SealedMediaCard(mediaKind: 'video', oneTime: false, isGroup: false),
    );
    expect(find.bySemanticsLabel(RegExp('^Sealed video')), findsOneWidget);
    handle.dispose();
  });

  testWidgets('the open pill is as wide as its words, not the card', (
    tester,
  ) async {
    await pumpInApp(
      tester,
      const SealedMediaCard(mediaKind: 'image', oneTime: false, isGroup: false),
    );
    final card = tester.getSize(find.byKey(const Key('sealed-media-card')));
    final pill = tester.getSize(
      find
          .ancestor(
            of: find.text(SealedMediaCard.openLabel),
            matching: find.byType(Container),
          )
          .first,
    );
    // The test font is far wider than a phone's, so only "narrower than the
    // card" is asserted (it used to stretch edge to edge).
    expect(pill.width, lessThan(card.width));
  });

  group('SpecklePainter', () {
    test('never repaints: the pattern is fixed', () {
      const painter = SpecklePainter();
      expect(painter.shouldRepaint(const SpecklePainter()), isFalse);
    });
  });
}

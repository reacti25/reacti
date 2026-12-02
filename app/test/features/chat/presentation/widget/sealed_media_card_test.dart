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

  testWidgets('titles a sealed video as a video', (tester) async {
    await pumpInApp(
      tester,
      const SealedMediaCard(mediaKind: 'video', oneTime: false, isGroup: false),
    );
    expect(find.text('Sealed video'), findsOneWidget);
  });

  group('SpecklePainter', () {
    test('repaints only when the seed changes', () {
      const painter = SpecklePainter();
      expect(painter.shouldRepaint(const SpecklePainter()), isFalse);
      expect(painter.shouldRepaint(const SpecklePainter(seed: 8)), isTrue);
    });
  });
}

// Unit tests for SealedMediaCard's own wording and texture. The card's place
// in the patent flow (no image, tap still opens) is covered by
// test/features/chat/widget/receiver_message_widget_test.dart and
// patent_flow_interactive_test.dart.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/presentation/widget/sealed_media_card.dart';

import '../../../../support/widget_harness.dart';

void main() {
  testWidgets('shows no "Sealed" title, only how to open it', (tester) async {
    await pumpInApp(
      tester,
      const SealedMediaCard(mediaKind: 'video', oneTime: false),
    );
    expect(find.textContaining('Sealed'), findsNothing);
    expect(find.text(SealedMediaCard.openLabel), findsOneWidget);
  });

  testWidgets('says nothing about the reaction or the camera', (tester) async {
    await pumpInApp(
      tester,
      const SealedMediaCard(
        mediaKind: 'image',
        oneTime: false,
        firstName: 'Noa',
      ),
    );

    // The owner's rule: no reminder of the camera at the moment of opening.
    expect(find.textContaining('reaction'), findsNothing);
    expect(find.byIcon(Icons.photo_camera_outlined), findsNothing);
  });

  testWidgets('names the sender only when asked to (a group)', (tester) async {
    await pumpInApp(
      tester,
      const SealedMediaCard(
        mediaKind: 'image',
        oneTime: false,
        firstName: 'Noa',
        time: '13:05',
      ),
    );
    expect(find.text('Noa'), findsNothing);
    expect(find.text('13:05'), findsOneWidget);

    await pumpInApp(
      tester,
      const SealedMediaCard(
        mediaKind: 'image',
        oneTime: false,
        firstName: 'Noa',
        showName: true,
        time: '13:05',
      ),
    );
    expect(find.text('Noa'), findsOneWidget);
  });

  testWidgets('the time sits in the bottom corner of the card', (tester) async {
    await pumpInApp(
      tester,
      const SealedMediaCard(mediaKind: 'image', oneTime: true, time: '13:05'),
    );

    final card = tester.getRect(find.byKey(const Key('sealed-media-card')));
    final time = tester.getRect(find.text('13:05'));
    expect(time.center.dx, greaterThan(card.center.dx));
    expect(time.center.dy, greaterThan(card.center.dy));
    expect(time.bottom, lessThanOrEqualTo(card.bottom));
    expect(time.right, lessThanOrEqualTo(card.right));
  });

  testWidgets('still tells a screen reader it is a sealed video', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpInApp(
      tester,
      const SealedMediaCard(mediaKind: 'video', oneTime: false),
    );
    expect(find.bySemanticsLabel(RegExp('^Sealed video')), findsOneWidget);
    handle.dispose();
  });

  testWidgets('the open pill is as wide as its words, not the card', (
    tester,
  ) async {
    await pumpInApp(
      tester,
      const SealedMediaCard(mediaKind: 'image', oneTime: false),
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

  testWidgets('presses in under a finger and springs back on release', (
    tester,
  ) async {
    await pumpInApp(
      tester,
      const SealedMediaCard(mediaKind: 'image', oneTime: false),
    );
    double scale() =>
        tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale;
    expect(scale(), 1);

    final finger = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('sealed-media-card'))),
    );
    await tester.pump();
    expect(scale(), lessThan(1));

    await finger.up();
    await tester.pump();
    expect(scale(), 1);
  });

  testWidgets('its animations end, so a screen with a sealed card settles', (
    tester,
  ) async {
    await pumpInApp(
      tester,
      const SealedMediaCard(mediaKind: 'image', oneTime: false),
    );

    // Throws if anything on the card animates forever.
    await tester.pumpAndSettle();
    expect(tester.hasRunningAnimations, isFalse);
  });
}

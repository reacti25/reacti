// Settings, Privacy, "How Reacti uses your camera": the permanent, honest
// page about the reaction camera.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/profile/presentation/camera_explained_screen.dart';
import 'package:reacti_app/theme/app_theme.dart';

import '../../../support/widget_harness.dart';

void main() {
  testWidgets('says when it films, who sees it, and what delete cannot undo', (
    tester,
  ) async {
    await pumpInApp(
      tester,
      const SizedBox(height: 700, child: CameraExplainedScreen()),
      theme: AppTheme.light,
    );

    for (final heading in [
      'When it films',
      'Who sees your reaction',
      'Deleting a reaction',
      'What deleting cannot undo',
    ]) {
      await tester.scrollUntilVisible(
        find.text(heading),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text(heading), findsOneWidget);
    }
  });
}

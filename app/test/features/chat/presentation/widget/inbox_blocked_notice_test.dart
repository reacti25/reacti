// Widget test for InboxBlockedNotice — the static "you have been blocked"
// notice shown in InboxScreen in place of the composer.

import 'package:reacti_app/features/chat/presentation/widget/inbox_blocked_notice.dart';
import 'package:reacti_app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../support/widget_harness.dart';

void main() {
  group('InboxBlockedNotice', () {
    testWidgets('renders the blocked explanation text', (tester) async {
      await pumpInApp(tester, const InboxBlockedNotice());

      expect(
        find.text("You can't send messages here. This person has blocked you."),
        findsOneWidget,
      );
    });

    // It was white text in a white outline, invisible on the light page.
    testWidgets('is readable in light mode', (tester) async {
      await pumpInApp(
        tester,
        const InboxBlockedNotice(),
        theme: AppTheme.light,
      );

      final text = tester.widget<Text>(find.byType(Text));
      expect(text.style!.color, ReactiColors.light.textSecondary);
    });
  });
}

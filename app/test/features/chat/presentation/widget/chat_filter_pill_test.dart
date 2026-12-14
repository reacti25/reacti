// The chat-list filter pill at large text sizes, and what it tells a screen
// reader.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/presentation/widget/chat_filter_pill.dart';
import 'package:reacti_app/theme/app_theme.dart';

/// Pumps a row of pills the way the chat list lays them out: a horizontal
/// list as tall as [ChatFilterPill.heightFor] says, on a phone-sized screen.
Future<void> _pumpRow(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1125, 2436);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(375, 812),
      minTextAdapt: true,
      builder:
          (_, _) => MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: Builder(
                builder:
                    (context) => SizedBox(
                      height: ChatFilterPill.heightFor(context),
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          ChatFilterPill(
                            label: 'All',
                            selected: true,
                            onTap: () {},
                          ),
                          ChatFilterPill(
                            label: 'Unread',
                            selected: false,
                            count: 3,
                            onTap: () {},
                          ),
                        ],
                      ),
                    ),
              ),
            ),
          ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('at normal text size the pill keeps its 32 height', (
    tester,
  ) async {
    await _pumpRow(tester);

    expect(tester.getSize(find.byType(ChatFilterPill).first).height, 32);
  });

  testWidgets('at triple text size the pill grows and nothing is cut off', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await _pumpRow(tester);

    expect(tester.takeException(), isNull);
    final pill = tester.getSize(find.byType(ChatFilterPill).first).height;
    final label = tester.getSize(find.text('All')).height;
    expect(pill, greaterThan(32));
    expect(pill, greaterThanOrEqualTo(label));
  });

  testWidgets('the active filter is announced as selected', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pumpRow(tester);

    expect(
      tester.getSemantics(find.byType(ChatFilterPill).first),
      matchesSemantics(
        label: 'All',
        isButton: true,
        isSelected: true,
        hasSelectedState: true,
        hasTapAction: true,
        isFocusable: true,
        hasFocusAction: true,
      ),
    );
    semantics.dispose();
  });
}

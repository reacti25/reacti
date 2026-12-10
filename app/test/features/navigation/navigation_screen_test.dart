// Widget tests for the bottom navigation (visual refresh Phase A).
//
// The active tab sits on a pill: a solid `brandFill` pill with `onBrandFill`
// content in light, a faint lime tint with lime content in dark. A positive
// badge count puts a lime CountBadge on the icon (the Requests tab). The item
// and the bar are pumped in isolation to avoid booting the tab bodies'
// realtime/network timers.

import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/common_widget/count_badge.dart';
import 'package:reacti_app/features/friends/model/get_request_response.dart';
import 'package:reacti_app/features/navigation/presentation/navigation_screen.dart';
import 'package:reacti_app/features/navigation/presentation/widget/floating_nav_bar.dart';
import 'package:reacti_app/gen/assets.gen.dart';
import 'package:reacti_app/theme/app_theme.dart';

void main() {
  /// Pumps [child] in the minimal themed shell the nav widgets need.
  Future<void> pumpShell(
    WidgetTester tester,
    Widget child, {
    required ThemeData theme,
  }) async {
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(375, 812),
        builder:
            (_, _) => MaterialApp(theme: theme, home: Scaffold(body: child)),
      ),
    );
    await tester.pump();
  }

  Future<void> pumpItem(
    WidgetTester tester, {
    required ThemeData theme,
    required bool selected,
    VoidCallback? onTap,
    int badgeCount = 0,
  }) => pumpShell(
    tester,
    Row(
      children: [
        NavBarItem(
          icon: Assets.icons.chat,
          label: 'Chat',
          selected: selected,
          badgeCount: badgeCount,
          onTap: onTap ?? () {},
        ),
      ],
    ),
    theme: theme,
  );

  Color? pillColor(WidgetTester tester) {
    final c = tester.widget<AnimatedContainer>(find.byType(AnimatedContainer));
    return (c.decoration as BoxDecoration?)?.color;
  }

  Color? labelColor(WidgetTester tester) =>
      tester.widget<Text>(find.text('Chat')).style?.color;

  testWidgets('light selected: filled brandFill pill', (tester) async {
    await pumpItem(tester, theme: AppTheme.light, selected: true);
    expect(pillColor(tester), ReactiColors.light.brandFill);
    expect(labelColor(tester), ReactiColors.light.onBrandFill);
  });

  // Lime on a white bar is too faint to mark a state by colour alone.
  testWidgets('the selected label is bolder than an unselected one', (
    tester,
  ) async {
    FontWeight? weight() =>
        tester.widget<Text>(find.text('Chat')).style?.fontWeight;

    await pumpItem(tester, theme: AppTheme.light, selected: true);
    expect(weight(), FontWeight.w700);

    await pumpItem(tester, theme: AppTheme.light, selected: false);
    expect(weight(), isNot(FontWeight.w700));
  });

  testWidgets('light unselected: transparent pill', (tester) async {
    await pumpItem(tester, theme: AppTheme.light, selected: false);
    expect(pillColor(tester), Colors.transparent);
  });

  testWidgets('light: tapping the item fires onTap', (tester) async {
    var taps = 0;
    await pumpItem(
      tester,
      theme: AppTheme.light,
      selected: false,
      onTap: () => taps++,
    );
    await tester.tap(find.text('Chat'));
    expect(taps, 1);
  });

  testWidgets('dark selected: lime-tinted pill and a lime label', (
    tester,
  ) async {
    await pumpItem(tester, theme: AppTheme.dark, selected: true);
    expect(
      pillColor(tester),
      ReactiColors.dark.brandAccent.withValues(alpha: 0.13),
    );
    expect(labelColor(tester), ReactiColors.dark.brandAccent);
  });

  testWidgets('dark unselected: no pill, grey label', (tester) async {
    await pumpItem(tester, theme: AppTheme.dark, selected: false);
    expect(pillColor(tester), Colors.transparent);
    expect(labelColor(tester), ReactiColors.dark.textSecondary);
  });

  testWidgets('a positive badge count shows a lime badge on the icon', (
    tester,
  ) async {
    await pumpItem(
      tester,
      theme: AppTheme.dark,
      selected: false,
      badgeCount: 2,
    );
    final badge = find.byKey(const ValueKey('nav-item-badge'));
    expect(tester.widget<CountBadge>(badge).count, 2);
    expect(find.text('2'), findsOneWidget);
  });

  testWidgets('no badge without pending requests', (tester) async {
    await pumpItem(tester, theme: AppTheme.dark, selected: false);
    expect(find.byKey(const ValueKey('nav-item-badge')), findsNothing);
  });

  testWidgets('the floating bar blurs behind a translucent card fill', (
    tester,
  ) async {
    await pumpShell(
      tester,
      const Align(
        alignment: Alignment.bottomCenter,
        child: FloatingNavBar(children: [Expanded(child: Text('tab'))]),
      ),
      theme: AppTheme.dark,
    );

    expect(find.byType(BackdropFilter), findsOneWidget);
    final fill = tester.widget<Container>(
      find.byKey(const ValueKey('floating-nav-bar-fill')),
    );
    final color = (fill.decoration as BoxDecoration).color!;
    expect(color.toARGB32() & 0xFFFFFF, 0x1C1C1E);
    expect(color.a, closeTo(FloatingNavBar.fillOpacity, 0.01));
    expect(find.text('tab'), findsOneWidget);
    expect(
      tester.widget<BackdropFilter>(find.byType(BackdropFilter)).filter,
      isA<ImageFilter>(),
    );
  });

  group('pendingRequestCount', () {
    test('counts the incoming requests in a response', () {
      final response = GetRequestResponse(
        data: Data(requests: [Request(), Request(), Request()]),
      );
      expect(pendingRequestCount(response), 3);
    });

    test('is zero before anything loaded or for an empty payload', () {
      expect(pendingRequestCount(null), 0);
      expect(pendingRequestCount(GetRequestResponse()), 0);
      expect(pendingRequestCount(GetRequestResponse(data: Data())), 0);
    });

    test('is zero for anything that is not a requests response', () {
      expect(pendingRequestCount(<String, dynamic>{}), 0);
    });
  });
}

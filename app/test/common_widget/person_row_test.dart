// The shared person row of the Friends, Contacts and Requests lists.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/common_widget/avatar_circle.dart';
import 'package:reacti_app/common_widget/person_row.dart';
import 'package:reacti_app/theme/app_theme.dart';

import '../support/widget_harness.dart';

void main() {
  testWidgets('shows the name, the grey handle and the trailing action', (
    tester,
  ) async {
    await pumpInApp(
      tester,
      const PersonRow(name: 'Maya', handle: 'maya.k', trailing: Text('action')),
      theme: AppTheme.dark,
    );

    expect(find.text('Maya'), findsOneWidget);
    expect(find.text('action'), findsOneWidget);
    final name = tester.widget<Text>(find.text('Maya'));
    expect(name.style?.fontWeight, FontWeight.w600);
    expect(name.style?.color, ReactiColors.dark.textPrimary);
    final handle = tester.widget<Text>(find.text('maya.k'));
    expect(handle.style?.color, ReactiColors.dark.textSecondary);
  });

  testWidgets('without a photo the avatar is the initial, 52 across', (
    tester,
  ) async {
    await pumpInApp(tester, const PersonRow(name: 'Noa'), theme: AppTheme.dark);

    expect(find.text('N'), findsOneWidget);
    final avatar = tester.widget<AvatarCircle>(find.byType(AvatarCircle));
    // .r scales the 52 to the test surface, as it does on a phone.
    expect(avatar.size, closeTo(PersonRow.avatarSize.r, 0.01));
  });

  testWidgets('leaves the handle line out when there is none', (tester) async {
    await pumpInApp(
      tester,
      const PersonRow(name: 'Noa', handle: ''),
      theme: AppTheme.dark,
    );
    // The avatar's initial and the name, nothing else.
    expect(find.byType(Text), findsNWidgets(2));
  });

  testWidgets('a tap on the row calls onTap', (tester) async {
    var taps = 0;
    await pumpInApp(
      tester,
      PersonRow(name: 'Daniel', onTap: () => taps++),
      theme: AppTheme.dark,
    );
    await tester.tap(find.text('Daniel'));
    expect(taps, 1);
  });

  testWidgets('the name reads in light mode too', (tester) async {
    await pumpInApp(
      tester,
      const PersonRow(name: 'Yoni'),
      theme: AppTheme.light,
    );
    final name = tester.widget<Text>(find.text('Yoni'));
    expect(name.style?.color, ReactiColors.light.textPrimary);
  });
}

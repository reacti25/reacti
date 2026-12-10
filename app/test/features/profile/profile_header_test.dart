// The profile header of the visual refresh: large avatar, name, username,
// bio, one stats line and the Edit Profile button, legible in both themes.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/common_widget/avatar_circle.dart';
import 'package:reacti_app/features/profile/model/profile_response.dart';
import 'package:reacti_app/features/profile/presentation/profile_screen.dart';
import 'package:reacti_app/theme/app_theme.dart';

import '../../support/widget_harness.dart';

void main() {
  group('statsLine', () {
    test('counts friends and groups in the plural', () {
      expect(ProfileHeader.statsLine(48, 3), '48 friends · 3 groups');
    });

    test('uses the singular for one', () {
      expect(ProfileHeader.statsLine(1, 1), '1 friend · 1 group');
    });

    test('zero is plural', () {
      expect(ProfileHeader.statsLine(0, 0), '0 friends · 0 groups');
    });
  });

  final data = Data(
    fullName: 'Daniel Levi',
    firstName: 'Daniel',
    lastName: 'Levi',
    username: 'daniel.l',
    bio: 'Always behind the camera',
    totalFriends: 48,
    totalGroups: 3,
  );

  testWidgets('shows who you are, your counts and Edit Profile', (
    tester,
  ) async {
    await pumpInApp(tester, ProfileHeader(data: data), theme: AppTheme.dark);

    expect(find.text('Daniel Levi'), findsOneWidget);
    expect(find.text('daniel.l'), findsOneWidget);
    expect(find.text('Always behind the camera'), findsOneWidget);
    expect(find.text('48 friends · 3 groups'), findsOneWidget);
    // The integration lab taps this exact label.
    expect(find.text('Edit Profile'), findsOneWidget);
    // No photo: the initials stand in.
    expect(find.byType(AvatarCircle), findsOneWidget);
    expect(find.text('DL'), findsOneWidget);
  });

  testWidgets('an empty bio leaves no blank line', (tester) async {
    await pumpInApp(
      tester,
      ProfileHeader(data: Data(fullName: 'Noa', bio: '  ')),
      theme: AppTheme.dark,
    );
    // Initial, name, username (empty), stats and Edit Profile.
    expect(find.byType(Text), findsNWidgets(5));
  });

  testWidgets('the name is dark on the light theme, not hardcoded white', (
    tester,
  ) async {
    await pumpInApp(tester, ProfileHeader(data: data), theme: AppTheme.light);

    final name = tester.widget<Text>(find.text('Daniel Levi'));
    expect(name.style?.color, ReactiColors.light.textPrimary);
  });

  testWidgets('a missing profile draws an empty header, not an error', (
    tester,
  ) async {
    await pumpInApp(
      tester,
      const ProfileHeader(data: null),
      theme: AppTheme.dark,
    );
    expect(find.text('0 friends · 0 groups'), findsOneWidget);
  });
}

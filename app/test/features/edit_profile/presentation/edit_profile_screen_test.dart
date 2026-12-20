// Edit profile shows you as every other screen does: your photo, or your
// initials on your colour, never an empty ring; the camera badge is white,
// so the screen's one lime thing stays its Save button.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/common_widget/avatar_circle.dart';
import 'package:reacti_app/features/edit_profile/presentation/edit_profile_screen.dart';
import 'package:reacti_app/features/profile/model/profile_response.dart';
import 'package:reacti_app/networks/api_access.dart';
import 'package:reacti_app/theme/app_theme.dart';

void main() {
  testWidgets('without a photo the avatar shows the initials', (tester) async {
    getProfileRx.dataFetcher.add(
      ProfileResponse(data: Data(firstName: 'Smoke', lastName: 'Alpha')),
    );
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(375, 812),
        builder:
            (_, _) => MaterialApp(
              theme: AppTheme.light,
              home: const EditProfileScreen(),
            ),
      ),
    );
    await tester.pump();

    final avatar = find.byKey(const Key('edit-profile-avatar'));
    expect(avatar, findsOneWidget);
    expect(tester.widget(avatar), isA<AvatarCircle>());
    expect(
      find.descendant(of: avatar, matching: find.text('SA')),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Change photo'), findsOneWidget);
  });
}

// Tapping someone in a group's member list opens their profile, as in a
// WhatsApp group; tapping yourself does nothing (your profile is a tab).

import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/features/group_details/model/group_details_response.dart';
import 'package:reacti_app/features/group_details/presentation/group_details_screen.dart';
import 'package:reacti_app/features/profile/presentation/friend_profile_screen.dart';
import 'package:reacti_app/helpers/di.dart';
import 'package:reacti_app/theme/app_theme.dart';

import '../../support/fake_public_profile_service.dart';
import '../../support/test_storage.dart';
import '../../support/widget_harness.dart';

void main() {
  late FakePublicProfileService profiles;

  final me = Member(role: 'owner', user: Creator(id: 1, firstName: 'Me'));
  final abi = Member(
    role: 'member',
    user: Creator(id: 7, firstName: 'Abi', lastName: 'Levi'),
  );

  setUp(() async {
    await initTestGetStorage();
    await appData.write(kKeyUserId, 1);
    profiles = FakePublicProfileService.install();
  });

  Future<void> pumpTile(WidgetTester tester, Member member) => pumpInApp(
    tester,
    GroupMemberListTile(data: member, members: [me, abi], id: 5),
    theme: AppTheme.light,
  );

  testWidgets('tapping another member opens their profile', (tester) async {
    await pumpTile(tester, abi);

    await tester.tap(find.text('Abi Levi'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(find.byType(FriendProfileScreen), findsOneWidget);
    expect(profiles.asked, [7]);
  });

  testWidgets('tapping yourself opens nothing', (tester) async {
    await pumpTile(tester, me);

    await tester.tap(find.text('Me'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(FriendProfileScreen), findsNothing);
    expect(profiles.asked, isEmpty);
  });
}

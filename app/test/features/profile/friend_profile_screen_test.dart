// The friend profile: what one user sees of another (name, photo,
// @username and "About"), opened from the chat header, the friends list and
// a group's member list.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/profile/model/public_profile.dart';
import 'package:reacti_app/features/profile/presentation/friend_profile_screen.dart';
import 'package:reacti_app/theme/app_theme.dart';

import '../../support/fake_public_profile_service.dart';
import '../../support/widget_harness.dart';

void main() {
  late FakePublicProfileService fake;

  setUp(() => fake = FakePublicProfileService.install());

  const dana = PublicProfile(
    id: 7,
    firstName: 'Dana',
    lastName: 'Cohen',
    username: 'dana.c',
    bio: 'Coffee first',
  );

  Future<void> pumpProfile(WidgetTester tester) => pumpInApp(
    tester,
    const SizedBox(
      height: 700,
      child: FriendProfileScreen(userId: 7, name: 'Dana C'),
    ),
    theme: AppTheme.light,
  );

  /// Lets the server answer with [profile] and draws the result: one pump
  /// delivers the future to the FutureBuilder, the next one paints it.
  Future<void> answer(WidgetTester tester, PublicProfile? profile) async {
    fake.reply.complete(profile);
    await tester.pump();
    await tester.pump();
  }

  testWidgets('draws the name it was given at once, then the server data', (
    tester,
  ) async {
    await pumpProfile(tester);

    expect(fake.asked, [7]);
    expect(find.text('Dana C'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('About'), findsNothing);

    await answer(tester, dana);

    expect(find.text('Dana Cohen'), findsOneWidget);
    expect(find.text('dana.c'), findsOneWidget);
    expect(find.text('About'), findsOneWidget);
    expect(find.text('Coffee first'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('no bio means no empty About card', (tester) async {
    await pumpProfile(tester);
    await answer(
      tester,
      const PublicProfile(id: 7, firstName: 'Dana', username: 'dana.c'),
    );

    expect(find.text('Dana'), findsOneWidget);
    expect(find.text('About'), findsNothing);
  });

  testWidgets('no answer (offline, or blocked) keeps the name and photo', (
    tester,
  ) async {
    await pumpProfile(tester);
    await answer(tester, null);

    expect(find.text('Dana C'), findsOneWidget);
    expect(find.text('About'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('a Hebrew bio reads right to left', (tester) async {
    await pumpProfile(tester);
    await answer(
      tester,
      const PublicProfile(id: 7, firstName: 'Dana', bio: 'קפה קודם'),
    );

    final bio = tester.widget<Text>(find.text('קפה קודם'));
    expect(bio.textDirection, TextDirection.rtl);
  });

  testWidgets('only a real photo can be tapped to enlarge', (tester) async {
    await pumpProfile(tester);
    await answer(
      tester,
      const PublicProfile(
        id: 7,
        firstName: 'Dana',
        avatar: 'https://reacti.io/default/default_image.jpg',
      ),
    );

    // The server's default image is no photo: initials, nothing to enlarge.
    expect(find.text('D'), findsOneWidget);
    expect(find.byKey(const Key('friend-profile-photo')), findsNothing);
  });
}

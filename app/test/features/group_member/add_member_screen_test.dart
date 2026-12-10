// The Add members screen: it used to be an empty page. It lists the friends
// who are not in the group yet, adds the ticked ones and closes with `true`.
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/common_widget/custom_button.dart';
import 'package:reacti_app/features/friends/model/friend_list_response.dart';
import 'package:reacti_app/features/group_member/data/add_group_members_api.dart';
import 'package:reacti_app/features/group_member/presentation/add_member_screen.dart';
import 'package:reacti_app/theme/app_theme.dart';

/// A fake [AddGroupMembersApi]: serves [list] (or fails) and records adds.
class _FakeApi implements AddGroupMembersApi {
  /// The friends to serve.
  List<Datum> list = [
    Datum(id: 1, name: 'Dana Levi', username: 'dana'),
    Datum(id: 2, name: 'Omer Katz', username: 'omer'),
    Datum(id: 3, name: 'Noa Bar', username: 'noa'),
  ];

  /// Whether loading the friends fails.
  bool friendsFail = false;

  /// Whether the server accepts an add.
  bool accepts = true;

  /// The member ids of each add request, in order.
  final added = <List<int>>[];

  @override
  Future<List<Datum>> friends() async =>
      friendsFail ? throw Exception('offline') : list;

  @override
  Future<bool> add({required int groupId, required List<int> memberIds}) async {
    added.add(memberIds);
    return accepts;
  }
}

void main() {
  late _FakeApi api;
  Object? poppedWith;

  setUp(() {
    api = _FakeApi();
    poppedWith = null;
  });

  /// Opens the screen from a launcher page, so a pop and its value show.
  Future<void> open(
    WidgetTester tester, {
    Set<int> memberIds = const {},
  }) async {
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(375, 812),
        builder:
            (_, _) => MaterialApp(
              theme: AppTheme.light,
              home: Builder(
                builder:
                    (context) => TextButton(
                      onPressed: () async {
                        poppedWith = await Navigator.of(context).push(
                          MaterialPageRoute(
                            builder:
                                (_) => AddMemberScreen(
                                  groupId: 9,
                                  memberIds: memberIds,
                                  api: api,
                                ),
                          ),
                        );
                      },
                      child: const Text('open'),
                    ),
              ),
            ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  VoidCallback? addButton(WidgetTester tester) =>
      tester.widget<CustomButton>(find.byType(CustomButton)).onTap;

  testWidgets('lists friends who are not in the group yet', (tester) async {
    await open(tester, memberIds: {2});

    expect(find.text('Dana Levi'), findsOneWidget);
    expect(find.text('Noa Bar'), findsOneWidget);
    expect(find.text('Omer Katz'), findsNothing);
    expect(addButton(tester), isNull);
  });

  testWidgets('adds the ticked friends and closes with true', (tester) async {
    await open(tester);

    await tester.tap(find.text('Dana Levi'));
    await tester.tap(find.text('Noa Bar'));
    await tester.pump();
    await tester.tap(find.text('Add 2'));
    await tester.pumpAndSettle();

    expect(api.added, [
      [1, 3],
    ]);
    expect(poppedWith, isTrue);
  });

  testWidgets('a refused add stays on the screen and says so', (tester) async {
    api.accepts = false;
    await open(tester);

    await tester.tap(find.text('Dana Levi'));
    await tester.pump();
    await tester.tap(find.text('Add 1'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('add-members-error')), findsOneWidget);
    expect(find.byType(AddMemberScreen), findsOneWidget);
    expect(addButton(tester), isNotNull);
  });

  testWidgets('everyone already in the group shows a plain line', (
    tester,
  ) async {
    await open(tester, memberIds: {1, 2, 3});

    expect(
      find.text('All your friends are already in this group.'),
      findsOneWidget,
    );
  });

  testWidgets('a friend list that fails to load offers "Try again"', (
    tester,
  ) async {
    api.friendsFail = true;
    await open(tester);
    expect(find.text("Couldn't load your friends."), findsOneWidget);

    api.friendsFail = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Dana Levi'), findsOneWidget);
  });
}

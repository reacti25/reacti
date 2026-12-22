// The incoming friend requests list in the visual refresh: each request is a
// PersonRow with a lime Accept and a quiet Decline, and each pill still calls
// the same endpoint the old tick and cross icons did.

import 'package:reacti_app/features/navigation/presentation/navigation_screen.dart';
import 'package:reacti_app/features/tour/first_run_tour.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/common_widget/person_row.dart';
import 'package:reacti_app/common_widget/pill_button.dart';
import 'package:reacti_app/features/friends/data/rx_accept_request/rx.dart';
import 'package:reacti_app/features/friends/data/rx_decline_request/rx.dart';
import 'package:reacti_app/features/friends/data/rx_get_request/rx.dart';
import 'package:reacti_app/features/friends/model/get_request_response.dart';
import 'package:reacti_app/features/friends/presentation/requests_widget.dart';
import 'package:reacti_app/helpers/navigation_service.dart';
import 'package:reacti_app/networks/api_access.dart' as api_access;
import 'package:reacti_app/theme/app_theme.dart';
import 'package:rxdart/subjects.dart';

/// Holds a fixed request list and counts refreshes.
class _FakeGetRequestRx extends GetRequestRx {
  _FakeGetRequestRx()
    : super(
        empty: GetRequestResponse(),
        dataFetcher: BehaviorSubject<GetRequestResponse>(),
      );

  int refreshes = 0;

  void seed(List<Request> requests) =>
      dataFetcher.add(GetRequestResponse(data: Data(requests: requests)));

  @override
  Future<bool> getRequest() async {
    refreshes++;
    return true;
  }
}

/// Records the accepted id; fails, so no success toast is needed.
class _FakeAcceptRequestRx extends AcceptRequestRx {
  _FakeAcceptRequestRx()
    : super(empty: {}, dataFetcher: BehaviorSubject<Map>());

  int? lastId;

  @override
  Future<bool> acceptRequest({required int id}) async {
    lastId = id;
    return false;
  }
}

/// Records the declined id and succeeds.
class _FakeDeclineRequestRx extends DeclineRequestRx {
  _FakeDeclineRequestRx()
    : super(empty: {}, dataFetcher: BehaviorSubject<Map>());

  int? lastId;

  @override
  Future<bool> declineRequest({required int id}) async {
    lastId = id;
    return true;
  }
}

/// Pumps a fixed number of frames; a loading avatar can spin forever, so
/// pumpAndSettle might never return.
Future<void> _drain(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Pumps [RequestsScreen] in the dark theme with the global navigator key
/// that `waitingForSuccess` opens its spinner through.
Future<void> _pump(WidgetTester tester) async {
  await tester.pumpWidget(
    ScreenUtilInit(
      designSize: const Size(375, 812),
      minTextAdapt: true,
      builder:
          (_, _) => MaterialApp(
            navigatorKey: NavigationService.navigatorKey,
            theme: AppTheme.dark,
            home: const RequestsScreen(),
          ),
    ),
  );
  await _drain(tester);
}

void main() {
  late _FakeGetRequestRx list;
  late _FakeAcceptRequestRx accept;
  late _FakeDeclineRequestRx decline;
  late GetRequestRx originalList;
  late AcceptRequestRx originalAccept;
  late DeclineRequestRx originalDecline;

  setUp(() {
    originalList = api_access.getRequestRx;
    originalAccept = api_access.acceptRequestRx;
    originalDecline = api_access.declineRequestRx;
    list = _FakeGetRequestRx();
    accept = _FakeAcceptRequestRx();
    decline = _FakeDeclineRequestRx();
    api_access.getRequestRx = list;
    api_access.acceptRequestRx = accept;
    api_access.declineRequestRx = decline;
    list.seed([
      Request(person: Person(id: 7, firstName: 'Gili', username: 'gili_r')),
    ]);
  });

  tearDown(() {
    api_access.getRequestRx = originalList;
    api_access.acceptRequestRx = originalAccept;
    api_access.declineRequestRx = originalDecline;
  });

  testWidgets('a request is a person row with Accept and Decline pills', (
    tester,
  ) async {
    await _pump(tester);

    final row = find.byType(PersonRow);
    expect(row, findsOneWidget);
    expect(find.descendant(of: row, matching: find.text('Gili')), findsOne);
    expect(find.descendant(of: row, matching: find.text('gili_r')), findsOne);
    expect(find.widgetWithText(PillButton, 'Accept'), findsOneWidget);
    expect(find.widgetWithText(PillButton, 'Decline'), findsOneWidget);
  });

  testWidgets('Accept sends the requester id', (tester) async {
    await _pump(tester);

    await tester.tap(find.text('Accept'));
    await _drain(tester);

    expect(accept.lastId, 7);
    expect(decline.lastId, isNull);
  });

  testWidgets('Decline sends the requester id and refreshes the list', (
    tester,
  ) async {
    await _pump(tester);
    final before = list.refreshes;

    await tester.tap(find.text('Decline'));
    await _drain(tester);

    expect(decline.lastId, 7);
    expect(accept.lastId, isNull);
    expect(list.refreshes, before + 1);
  });

  testWidgets('the empty state says so and offers a way to find friends', (
    tester,
  ) async {
    list.seed([]);
    await _pump(tester);

    expect(find.text('No friend requests'), findsOneWidget);
    expect(find.byType(PersonRow), findsNothing);

    int? tab;
    NavigationScreen.goToTab = (index) => tab = index;
    addTearDown(() => NavigationScreen.goToTab = null);
    await tester.tap(find.byKey(const Key('requests-empty-action')));
    expect(tab, FirstRunTour.friendsTabIndex);
  });
}

// The username search: it opens ready to type, asks the server only once
// typing pauses, and leaves cleanly.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/search/data/rx_search_user/rx.dart';
import 'package:reacti_app/features/search/model/all_user_response.dart';
import 'package:reacti_app/features/search/presentation/search_screen.dart';
import 'package:reacti_app/networks/api_access.dart' as api_access;
import 'package:rxdart/subjects.dart';

import '../../../support/widget_harness.dart';

/// Stands in for the server search: records each name it is asked for and
/// answers at once, so a test can count the requests the screen makes.
class _RecordingSearchRx extends SearchUserRx {
  _RecordingSearchRx()
    : super(
        empty: AllUserResponse(),
        dataFetcher: BehaviorSubject<AllUserResponse>(),
      );

  /// Every name asked for, in order.
  final List<String> searches = <String>[];

  @override
  Future<bool> searchUser({required String search, String? mode}) async {
    searches.add(search);
    return true;
  }
}

/// Pumps the search screen at a height its list can lay out in.
Future<void> _pumpSearch(WidgetTester tester) =>
    pumpInApp(tester, const SizedBox(height: 600, child: SearchScreen()));

void main() {
  late SearchUserRx original;
  late _RecordingSearchRx fake;

  setUp(() {
    original = api_access.searchUserRx;
    fake = _RecordingSearchRx();
    api_access.searchUserRx = fake;
  });

  tearDown(() => api_access.searchUserRx = original);

  // It opened with a title and a magnifier that had to be tapped first.
  testWidgets('opens with the search field showing', (tester) async {
    await _pumpSearch(tester);

    expect(find.byType(TextFormField), findsOneWidget);
    expect(find.text('Search by username'), findsOneWidget);
  });

  testWidgets('leaving the screen disposes cleanly', (tester) async {
    await _pumpSearch(tester);
    await tester.pumpWidget(const SizedBox());

    // It cleared its field after disposing it: "A TextEditingController was
    // used after being disposed" (found by the testing lab, #542).
    expect(tester.takeException(), isNull);
  });

  // Each of these used to be a request. Together with one per keystroke they
  // used up the server's per-minute search limit after two names.
  testWidgets('opening and leaving ask the server nothing', (tester) async {
    await _pumpSearch(tester);
    await tester.pumpWidget(const SizedBox());

    expect(fake.searches, isEmpty);
  });

  testWidgets('a name too short to match is not sent', (tester) async {
    await _pumpSearch(tester);
    await tester.enterText(find.byType(TextFormField), '@ab');
    await tester.pump(const Duration(seconds: 1));

    expect(fake.searches, isEmpty);
    expect(find.textContaining('Keep typing'), findsOneWidget);
  });

  testWidgets('fast typing sends one search, once it pauses', (tester) async {
    await _pumpSearch(tester);
    for (final typed in <String>['ach', 'achi', 'achia']) {
      await tester.enterText(find.byType(TextFormField), typed);
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(fake.searches, isEmpty);

    await tester.pump(const Duration(milliseconds: 500));
    expect(fake.searches, <String>['achia']);
  });

  testWidgets('leaving while typing sends nothing afterwards', (tester) async {
    await _pumpSearch(tester);
    await tester.enterText(find.byType(TextFormField), 'achia');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));

    expect(fake.searches, isEmpty);
  });
}

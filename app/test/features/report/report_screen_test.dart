// The Report screen: pick a reason, send, and see the outcome. "Submit" used
// to do nothing at all.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/report/data/report_user_api.dart';
import 'package:reacti_app/features/report/presentation/report_screen.dart';
import 'package:reacti_app/theme/app_theme.dart';

import '../../support/widget_harness.dart';

/// A fake [ReportUserApi] that records the call and answers with [result].
class _FakeReportApi implements ReportUserApi {
  /// What every [report] call resolves with: `null` for success.
  String? result;

  /// The arguments of each [report] call, in order.
  final calls = <({int userId, String reason, String? description})>[];

  @override
  Future<String?> report({
    required int userId,
    required String reason,
    String? description,
  }) async {
    calls.add((userId: userId, reason: reason, description: description));
    return result;
  }
}

void main() {
  late _FakeReportApi api;

  setUp(() => api = _FakeReportApi());

  Future<void> pumpScreen(WidgetTester tester) => pumpInApp(
    tester,
    SizedBox(height: 800, child: ReportScreen(id: 42, name: 'Dana', api: api)),
    theme: AppTheme.light,
  );

  Future<void> tapSend(WidgetTester tester) async {
    // Lets a reason picked just before reach the button, which is off until
    // one is chosen.
    await tester.pump();
    await tester.ensureVisible(find.text('Send report'));
    await tester.tap(find.text('Send report'));
    await tester.pumpAndSettle();
  }

  testWidgets('names the person, lists every reason and says what reporting '
      'does', (tester) async {
    await pumpScreen(tester);

    expect(find.text('Report Dana'), findsOneWidget);
    expect(find.text('Why are you reporting Dana?'), findsOneWidget);
    for (final reason in ReportScreen.reasons) {
      expect(find.text(reason), findsOneWidget);
    }
    expect(
      find.text('Reporting also removes Dana from your friends.'),
      findsOneWidget,
    );
  });

  testWidgets('Send does nothing until a reason is picked', (tester) async {
    await pumpScreen(tester);

    await tapSend(tester);

    expect(api.calls, isEmpty);
    expect(find.byKey(const Key('report-thanks')), findsNothing);
  });

  testWidgets('sends the person, the reason and the details, then says '
      'thanks', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('Spam'));
    await tester.enterText(find.byType(TextFormField), 'Sent me ten links');
    await tapSend(tester);

    expect(api.calls, [
      (userId: 42, reason: 'Spam', description: 'Sent me ten links'),
    ]);
    expect(find.byKey(const Key('report-thanks')), findsOneWidget);
    expect(find.text('Send report'), findsNothing);
  });

  testWidgets('a failed report shows why and keeps the form to send again', (
    tester,
  ) async {
    api.result = ReportUserApi.failed;
    await pumpScreen(tester);

    await tester.tap(find.text('Spam'));
    await tapSend(tester);

    expect(find.byKey(const Key('report-error')), findsOneWidget);
    expect(find.text(ReportUserApi.failed), findsOneWidget);
    expect(find.byKey(const Key('report-thanks')), findsNothing);

    // The same form sends again once the problem is gone.
    api.result = null;
    await tapSend(tester);
    expect(api.calls, hasLength(2));
    expect(find.byKey(const Key('report-thanks')), findsOneWidget);
  });

  testWidgets('nothing on the form is white on the light page', (tester) async {
    await pumpScreen(tester);

    for (final text in tester.widgetList<Text>(find.byType(Text))) {
      expect(text.style?.color, isNot(const Color(0xFFFFFFFF)));
    }
  });
}

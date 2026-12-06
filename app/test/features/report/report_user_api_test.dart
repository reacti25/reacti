// ReportUserApi.messageFor: what the user is told for each server answer.
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/report/data/report_user_api.dart';

void main() {
  test('success has no message', () {
    expect(ReportUserApi.messageFor(200), isNull);
    expect(ReportUserApi.messageFor(201), isNull);
  });

  test('a repeat report says it was already reported', () {
    expect(ReportUserApi.messageFor(409), ReportUserApi.alreadyReported);
  });

  test('every other answer, and no answer, asks to try again', () {
    for (final status in [400, 404, 422, 500, null]) {
      expect(ReportUserApi.messageFor(status), ReportUserApi.failed);
    }
  });
}

import 'package:dio/dio.dart';

import '../../../networks/dio/dio.dart';
import '../../../networks/endpoints.dart';

/// Sends a report about another user to the server.
///
/// One call, no stream: the Report screen shows the outcome itself. Not
/// `final`, so a test can pass a fake that `implements` it.
class ReportUserApi {
  /// Creates the data source.
  const ReportUserApi();

  /// Shown when the server says this person was already reported by the
  /// current user (HTTP 409).
  static const String alreadyReported =
      'You have already reported this person.';

  /// Shown for every other failure, including no connection.
  static const String failed = "Couldn't send the report. Try again.";

  /// Reports the user [userId] for [reason], with an optional free-text
  /// [description].
  ///
  /// Returns `null` when the server accepted the report, otherwise a short
  /// sentence to show the user. It never throws.
  ///
  /// The server also removes the friendship and any pending friend request
  /// between the two users, which is why the screen says so before sending.
  Future<String?> report({
    required int userId,
    required String reason,
    String? description,
  }) async {
    final details = description?.trim() ?? '';
    try {
      final response = await postHttp(EndPoints.reportUser(userId), {
        'reason': reason,
        if (details.isNotEmpty) 'description': details,
      });
      return messageFor(response.statusCode);
    } on DioException catch (error) {
      return messageFor(error.response?.statusCode) ?? failed;
    } catch (_) {
      return failed;
    }
  }

  /// The sentence for an HTTP [status], or `null` for success.
  static String? messageFor(int? status) => switch (status) {
    200 || 201 => null,
    409 => alreadyReported,
    _ => failed,
  };
}

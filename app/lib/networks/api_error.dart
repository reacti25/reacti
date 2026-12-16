import 'package:dio/dio.dart';

/// Shown when a request got no reply at all (offline, timeout, server down).
const kNoConnectionMessage =
    "Couldn't reach Reacti. Check your connection and try again.";

/// The message to show for a failed request: the server's own `message`, or
/// [fallback] (by default [kNoConnectionMessage]) when there was no reply or
/// it carried none.
///
/// The reply is not always JSON: a proxy in front of the server answers a too
/// large upload (413) or a restart (502) with an HTML page. Reading
/// `data['message']` off that text throws, so only a decoded map is read.
/// Error handlers also used to read the message through `error.response!`,
/// which threw a null-check error whenever the phone was offline.
///
/// Example: `ToastUtil.showErrorMessage(apiErrorMessage(error));`
String apiErrorMessage(
  DioException error, {
  String fallback = kNoConnectionMessage,
}) {
  final data = error.response?.data;
  final message = data is Map ? data['message'] : null;
  return message is String ? message : fallback;
}

import 'dart:developer';

import 'package:dio/dio.dart';
import 'package:reacti_app/networks/api_error.dart';
import 'package:rxdart/streams.dart';

import '../../../../constants/app_constants.dart';
import '../../../../helpers/all_routes.dart';
import '../../../../helpers/di.dart';
import '../../../../helpers/navigation_service.dart';
import '../../../../helpers/toast.dart';
import '../../../../networks/rx_base.dart';
import '../../../../networks/stream_cleaner.dart';
import '../../model/get_request_response.dart';
import 'api.dart';

/// Reactive wrapper around [GetRequestApi] that publishes the fetched
/// incoming friend requests on a broadcast stream.
///
/// Extends [RxResponseInt] with a [GetRequestResponse] payload so the request
/// list and any error are observable by widgets via [getRequestStream].
class GetRequestRx extends RxResponseInt<GetRequestResponse> {
  /// The underlying HTTP data source used to perform the request.
  ///
  /// Injectable: in production it defaults to the shared [GetRequestApi]
  /// singleton, but a test can pass a fake so the Rx logic can be exercised
  /// without real HTTP.
  final GetRequestApi api;

  /// Creates the Rx data source.
  ///
  /// [api] defaults to the shared [GetRequestApi] singleton when omitted —
  /// so production call sites are unaffected — and tests may inject a fake.
  /// [empty] and [dataFetcher] are forwarded to [RxResponseInt].
  GetRequestRx({
    GetRequestApi? api,
    required super.empty,
    required super.dataFetcher,
  }) : api = api ?? GetRequestApi.instance;

  /// The stream of incoming-request responses, exposed read-only to consumers.
  ValueStream get getRequestStream => dataFetcher.stream;

  /// Fetches the incoming friend requests and publishes them on [dataFetcher].
  ///
  /// Returns `true` once the response has been pushed to the stream. On
  /// failure [handleErrorWithReturn] reports the error and returns `false`.
  Future<bool> getRequest() async {
    try {
      final data = await api.getRequest();
      handleSuccessWithReturn(data);
      return true;
    } catch (error) {
      return handleErrorWithReturn(error);
    }
  }

  /// Fetches the incoming friend requests like [getRequest], but never shows
  /// an error toast.
  ///
  /// For background fetches the user did not ask for, such as the Requests
  /// tab badge loaded when the home screen starts: a failure there only hides
  /// the badge, and a "Warning!" banner on launch would be noise. An expired
  /// session (401) still sends the user to the login screen. Returns `true`
  /// once the response has been pushed to the stream, `false` on any error
  /// (which is still added to [dataFetcher], so listeners see it).
  Future<bool> getRequestSilently() async {
    try {
      final data = await api.getRequest();
      handleSuccessWithReturn(data);
      return true;
    } catch (error) {
      _expireSessionOn401(error);
      return _publishError(error);
    }
  }

  /// Handles a failed incoming-requests fetch.
  ///
  /// Overrides [RxResponseInt.handleErrorWithReturn]: a `401` clears local
  /// data and routes to the login screen, while any other [DioException]
  /// surfaces the server message via a toast. The error is logged, added to
  /// [dataFetcher], and `false` is returned.
  @override
  handleErrorWithReturn(dynamic error) {
    if (!_expireSessionOn401(error) && error is DioException) {
      ToastUtil.showErrorMessage(apiErrorMessage(error));
    }
    return _publishError(error);
  }

  /// Signs the user out when [error] is a `401` (the session expired): wipes
  /// local state and routes to the login screen. Returns whether it did.
  bool _expireSessionOn401(Object? error) {
    if (error is! DioException || error.response?.statusCode != 401) {
      return false;
    }
    totalDataClean();
    appData.write(kKeyIsLoggedIn, false);
    NavigationService.navigateToReplacementUntil(Routes.loginScreen);
    return true;
  }

  /// Logs [error], adds it to [dataFetcher] and returns `false`.
  bool _publishError(Object error) {
    log(error.toString());
    dataFetcher.sink.addError(error);
    return false;
  }
}

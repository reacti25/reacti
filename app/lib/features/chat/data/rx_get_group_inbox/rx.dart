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
import '../../../../networks/thread_memory.dart';
import '../../model/group_inbox_response.dart';
import 'api.dart';

/// Reactive wrapper around [GetGroupInboxApi].
///
/// Extends [RxResponseInt] so the group inbox screen can observe the
/// loaded [GroupInboxResponse] through a stream.
class GetGroupInboxRx extends RxResponseInt<GroupInboxResponse>
    with ThreadMemory<GroupInboxResponse> {
  /// The underlying HTTP data source used to load the group inbox.
  ///
  /// Injectable: in production it defaults to the shared
  /// [GetGroupInboxApi] singleton, but a test can pass a fake so the Rx
  /// logic can be exercised without real HTTP.
  final GetGroupInboxApi api;

  /// Creates the reactive source with its [empty] value and [dataFetcher].
  ///
  /// [api] defaults to the shared [GetGroupInboxApi] singleton when
  /// omitted — so the production call sites are unaffected — and tests
  /// may inject a fake.
  GetGroupInboxRx({
    GetGroupInboxApi? api,
    required super.empty,
    required super.dataFetcher,
  }) : api = api ?? GetGroupInboxApi.instance;

  /// Stream of the latest group inbox for widgets to observe.
  ValueStream get getGroupInboxStream => dataFetcher.stream;

  /// Loads the group inbox for [id] and pushes the result onto the stream.
  ///
  /// Pass [limit] (and optionally [before]) for cursor pagination — used for the
  /// initial newest page; older pages should use [fetchOlder] so they don't
  /// reset the stream-driven screen. The newest page is remembered (see
  /// [ThreadMemory]), and an answer for a group that is no longer on screen
  /// stays off the stream. Returns `true` on success; on failure delegates
  /// to [handleErrorWithReturn] which returns `false`.
  Future<bool> getGroupInboxMessage({
    required int id,
    int? before,
    int? limit,
  }) async {
    try {
      final data = await api.getGroupInboxMessage(
        id: id,
        before: before,
        limit: limit,
      );
      if (before == null) remember(id, data);
      if (isOnScreen(id)) handleSuccessWithReturn(data);
      return true;
    } catch (error) {
      return handleErrorWithReturn(error);
    }
  }

  /// Fetches an older page (messages before [before]) **without** pushing onto
  /// the stream, so the screen can append the result to its existing list
  /// instead of rebuilding. Returns the parsed response, or `null` on failure
  /// (logged; never throws into the UI).
  Future<GroupInboxResponse?> fetchOlder({
    required int id,
    required int before,
    required int limit,
  }) async {
    try {
      return await api.getGroupInboxMessage(
        id: id,
        before: before,
        limit: limit,
      );
    } catch (error) {
      log('fetchOlder failed: $error');
      return null;
    }
  }

  /// Handles a failed group-inbox request.
  ///
  /// On an HTTP 401 the local session is cleared and the user is sent
  /// back to the login screen; other [DioException]s surface a toast
  /// with the server message. The [error] is logged and forwarded to
  /// the stream, and `false` is returned to signal failure.
  @override
  handleErrorWithReturn(dynamic error) {
    if (error is DioException) {
      if (error.response?.statusCode == 401) {
        totalDataClean();
        appData.write(kKeyIsLoggedIn, false);
        NavigationService.navigateToReplacementUntil(Routes.loginScreen);
      } else {
        ToastUtil.showErrorMessage(apiErrorMessage(error));
      }
    }
    log(error.toString());
    dataFetcher.sink.addError(error);
    return false;
  }
}

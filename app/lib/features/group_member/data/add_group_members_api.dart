import '../../../networks/dio/dio.dart';
import '../../../networks/endpoints.dart';
import '../../friends/data/rx_get_friend_list/api.dart';
import '../../friends/model/friend_list_response.dart';

/// What the Add members screen needs from the server: the friends to pick
/// from, and the request that adds the picked ones to a group.
///
/// Not `final`, so a test can pass a fake that `implements` it.
class AddGroupMembersApi {
  /// Creates the data source.
  const AddGroupMembersApi();

  /// The signed-in person's friends. Throws when the list cannot be loaded.
  Future<List<Datum>> friends() async =>
      (await GetFriendListApi.instance.getFriendList()).data ?? [];

  /// Adds [memberIds] to group [groupId]. Only the owner and admins may; the
  /// server skips anyone who is already a member.
  ///
  /// Returns whether the server accepted it. It never throws: no connection
  /// and a refusal both come back as `false`.
  Future<bool> add({required int groupId, required List<int> memberIds}) async {
    try {
      final response = await postHttp(EndPoints.addGroupMembers(groupId), {
        'members': memberIds,
      });
      return response.statusCode == 200 || response.statusCode == 201;
    } catch (_) {
      return false;
    }
  }
}

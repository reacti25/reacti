import '../../../networks/dio/dio.dart';
import '../../../networks/endpoints.dart';
import '../model/public_profile.dart';

/// Loads another user's public profile for `FriendProfileScreen`.
///
/// The mutable [instance] is the seam tests swap with a fake.
class PublicProfileService {
  /// The shared instance (swappable in tests).
  static PublicProfileService instance = PublicProfileService();

  /// The profile of user [userId]; null when they do not exist, a block
  /// stands between the two users (the server answers 404), or the call
  /// fails. The screen then keeps the name and photo it already had.
  Future<PublicProfile?> fetch(int userId) async {
    try {
      final res = await getHttp(EndPoints.publicProfile(userId));
      final data = res.data['data'];
      if (res.statusCode == 200 && data is Map) {
        return PublicProfile.fromJson(Map<String, dynamic>.from(data));
      }
    } catch (_) {
      // A 404 arrives as an exception; either way there is nothing to add.
    }
    return null;
  }
}

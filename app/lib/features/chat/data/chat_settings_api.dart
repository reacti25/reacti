import '../../../networks/dio/dio.dart';
import '../../../networks/endpoints.dart';

/// Mute and "mark as unread" for one chat ([type] `single` with the friend's
/// id, or `group` with the group id). Returns whether the server saved it.
Future<bool> updateChatSettings({
  required String type,
  required int id,
  String? mute,
  bool? unread,
}) async {
  try {
    final res = await putHttp(EndPoints.chatSettings(), {
      'type': type,
      'id': id,
      if (mute != null) 'mute': mute,
      if (unread != null) 'unread': unread,
    });
    return res.statusCode == 200;
  } catch (_) {
    return false;
  }
}

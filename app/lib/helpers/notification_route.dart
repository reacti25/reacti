import 'all_routes.dart';

/// A resolved navigation target for a tapped push notification: the [route]
/// name and the [args] its screen expects.
class NotificationRoute {
  /// Creates a target for [route] with [args].
  const NotificationRoute(this.route, this.args);

  /// The named route to push (e.g. [Routes.inboxRoute]).
  final String route;

  /// The arguments map the route's screen reads.
  final Map<String, dynamic> args;

  @override
  bool operator ==(Object other) =>
      other is NotificationRoute &&
      other.route == route &&
      _mapEquals(other.args, args);

  @override
  int get hashCode => Object.hash(route, args.length);

  static bool _mapEquals(Map<String, dynamic> a, Map<String, dynamic> b) {
    if (a.length != b.length) return false;
    for (final e in a.entries) {
      if (b[e.key] != e.value) return false;
    }
    return true;
  }
}

/// The chat on screen now, as [chatKeyOf] spells it, or null. Set by the chat
/// screens so a push for the chat you are reading draws no banner.
/// ponytail: one slot; with chat B opened over chat A, closing B clears it,
/// so A shows banners again until reopened. A stack if that ever matters.
String? openChatKey;

/// The chat [data] (a push payload) belongs to: `single:<roomId>` or
/// `group:<roomId>`, or null for a push that is not about a chat.
String? chatKeyOf(Map<String, dynamic> data) => switch (data['type']) {
  'chat_1to1' => 'single:${data['roomId']}',
  'chat_group' => 'group:${data['roomId']}',
  _ => null,
};

/// Decodes a push notification's FCM `data` map into a [NotificationRoute],
/// or `null` when the payload can't route (unknown/missing `type`, missing ids,
/// or non-numeric ids) — callers then just open the app normally.
///
/// Kept as pure data-in/data-out so tap routing is unit-tested without Firebase
/// or a navigator. The backend fills this map in `ChatService::send` /
/// `GroupMessageService::sendMessage`; FCM delivers all values as strings.
///
/// Recognised shapes:
/// * `type=chat_1to1` + `id`, `roomId` (numeric), optional `name`, `image`
///   → [Routes.inboxRoute].
/// * `type=chat_group` + `roomId` (numeric), optional `name`, `groupImage`
///   → [Routes.groupInboxRoute].
/// * Either chat may carry `messageId`: the chat opens at that message.
/// * `type=friend_request` → the Requests tab; `type=friend_accepted` →
///   the Friends tab (as [Routes.navigationScreen] with a `tab` index).
NotificationRoute? decodeNotificationRoute(Map<String, dynamic> data) {
  final type = data['type']?.toString();

  switch (type) {
    case 'chat_1to1':
      final id = int.tryParse(data['id']?.toString() ?? '');
      final roomId = int.tryParse(data['roomId']?.toString() ?? '');
      if (id == null || roomId == null) return null;
      return NotificationRoute(Routes.inboxRoute, {
        'id': id,
        'roomId': roomId,
        'name': data['name']?.toString() ?? '',
        'image': data['image']?.toString() ?? '',
        'messageId': int.tryParse(data['messageId']?.toString() ?? ''),
      });

    case 'chat_group':
      final roomId = int.tryParse(data['roomId']?.toString() ?? '');
      if (roomId == null) return null;
      return NotificationRoute(Routes.groupInboxRoute, {
        'roomId': roomId,
        'name': data['name']?.toString() ?? '',
        'groupImage': data['groupImage']?.toString() ?? '',
        'messageId': int.tryParse(data['messageId']?.toString() ?? ''),
      });

    case 'friend_request':
      return const NotificationRoute(Routes.navigationScreen, {'tab': 2});

    case 'friend_accepted':
      return const NotificationRoute(Routes.navigationScreen, {'tab': 1});

    default:
      return null;
  }
}

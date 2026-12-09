/// What one user may see of another, from `GET /user-profile/{id}`.
///
/// Name, username, photo and bio only; the server never sends another
/// user's email or phone.
class PublicProfile {
  /// The user's id.
  final int id;

  /// First name, possibly empty.
  final String firstName;

  /// Last name, possibly empty.
  final String lastName;

  /// The @username, when set.
  final String? username;

  /// What they wrote about themselves; empty when nothing.
  final String bio;

  /// Photo URL (the server's default image when they have none).
  final String? avatar;

  /// Since when you are friends; null when Reacti does not know, or you are
  /// not friends.
  final DateTime? friendsSince;

  /// The groups you are both in.
  final List<({int id, String name})> commonGroups;

  /// Whether you muted your chat with them.
  final bool muted;

  /// Creates a [PublicProfile].
  const PublicProfile({
    required this.id,
    this.firstName = '',
    this.lastName = '',
    this.username,
    this.bio = '',
    this.avatar,
    this.friendsSince,
    this.commonGroups = const [],
    this.muted = false,
  });

  /// Parses the endpoint's `data` object. The bio has come back as a
  /// non-string before, so it is read with `toString`.
  factory PublicProfile.fromJson(Map<String, dynamic> json) => PublicProfile(
    id: json['id'] as int,
    firstName: (json['first_name'] ?? '') as String,
    lastName: (json['last_name'] ?? '') as String,
    username: json['username'] as String?,
    bio: (json['bio'] ?? '').toString().trim(),
    avatar: json['avatar'] as String?,
    friendsSince:
        DateTime.tryParse(
          '${(json['between'] as Map?)?['friends_since'] ?? ''}',
        )?.toLocal(),
    commonGroups: [
      for (final g
          in ((json['between'] as Map?)?['common_groups'] as List? ?? const []))
        if (g is Map && g['id'] is int)
          (id: g['id'] as int, name: '${g['name'] ?? ''}'),
    ],
    muted: (json['between'] as Map?)?['muted'] == true,
  );

  /// "First Last", or whichever of the two exists.
  String get displayName => '$firstName $lastName'.trim();
}

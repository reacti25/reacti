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

  /// Creates a [PublicProfile].
  const PublicProfile({
    required this.id,
    this.firstName = '',
    this.lastName = '',
    this.username,
    this.bio = '',
    this.avatar,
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
  );

  /// "First Last", or whichever of the two exists.
  String get displayName => '$firstName $lastName'.trim();
}

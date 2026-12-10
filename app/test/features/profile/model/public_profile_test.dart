// PublicProfile: what the friend profile screen reads from /user-profile/{id}.

import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/profile/model/public_profile.dart';

void main() {
  test('reads name, username, bio and photo', () {
    final p = PublicProfile.fromJson({
      'id': 7,
      'first_name': 'Dana',
      'last_name': 'Cohen',
      'username': 'dana.c',
      'bio': '  Coffee first  ',
      'avatar': 'https://x/a.jpg',
    });

    expect(p.id, 7);
    expect(p.displayName, 'Dana Cohen');
    expect(p.username, 'dana.c');
    expect(p.bio, 'Coffee first');
    expect(p.avatar, 'https://x/a.jpg');
  });

  test('missing fields are empty, not the word "null"', () {
    final p = PublicProfile.fromJson({
      'id': 7,
      'first_name': 'Dana',
      'last_name': null,
      'username': null,
      'bio': null,
      'avatar': null,
    });

    expect(p.displayName, 'Dana');
    expect(p.username, isNull);
    expect(p.bio, isEmpty);
  });

  test('a bio that arrives as a number is still shown', () {
    final p = PublicProfile.fromJson({'id': 7, 'bio': 42});
    expect(p.bio, '42');
  });
}

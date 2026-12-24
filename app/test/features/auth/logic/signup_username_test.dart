// Whether a fresh sign-up is offered the "Your @name" screen, and with which
// name. An older server has no free first pick, so the screen must be skipped.
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/auth/logic/signup_username.dart';
import 'package:reacti_app/features/auth/model/login_response.dart';

/// The sign-up code answer as the app parses it, with [data] as its `data`.
LoginResponse _answer(Map<String, dynamic> data) =>
    LoginResponse.fromJson({'success': true, 'data': data});

void main() {
  test('offers the suggested name without the @ on a new server', () {
    final answer = _answer({
      'username': '@dana.levi',
      'can_pick_username': true,
    });

    expect(usernameToOffer(answer), 'dana.levi');
  });

  test('offers nothing when the server does not send the marker', () {
    expect(usernameToOffer(_answer({'username': '@dana.levi'})), isNull);
  });

  test('offers nothing when the marker is not exactly true', () {
    final answer = _answer({'username': '@dana.levi', 'can_pick_username': 1});

    expect(usernameToOffer(answer), isNull);
  });

  test('offers nothing when there is no name or no answer at all', () {
    expect(usernameToOffer(_answer({'can_pick_username': true})), isNull);
    expect(usernameToOffer(LoginResponse()), isNull);
    expect(usernameToOffer(null), isNull);
  });
}

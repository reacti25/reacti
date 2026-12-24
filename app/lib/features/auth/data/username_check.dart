// The live "is this @name free?" question the sign-up @name screen asks while
// the user types.
import 'package:dio/dio.dart';

import '../../../networks/dio/dio.dart';
import '../../../networks/endpoints.dart';

/// Asks the server whether [name] (without the @) can be taken.
///
/// Returns null when it is free, else the server's reason, ready to show.
/// A failed request also returns null: the check is only a hint, and saving
/// the name gives the real answer.
Future<String?> usernameProblem(String name) async {
  try {
    final response = await getHttp(
      '${EndPoints.usernameAvailable()}'
      '?username=${Uri.encodeQueryComponent(name)}',
    );
    final body = response.data;
    final data = body is Map ? body['data'] : null;
    if (data is! Map || data['available'] != false) return null;
    return data['reason'] as String? ?? 'That name is taken.';
  } on DioException {
    return null;
  }
}

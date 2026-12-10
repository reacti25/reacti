// A stand-in for PublicProfileService, so a test decides what the
// friend profile screen gets back and when.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/profile/data/public_profile_service.dart';
import 'package:reacti_app/features/profile/model/public_profile.dart';

/// Answers with whatever the test puts in [reply]; records the ids asked.
class FakePublicProfileService extends PublicProfileService {
  /// The answer to the latest fetch; complete it to let the server reply,
  /// or leave it open to see the loading state.
  late Completer<PublicProfile?> reply;

  /// The ids asked for, in order.
  final asked = <int>[];

  @override
  Future<PublicProfile?> fetch(int userId) {
    asked.add(userId);
    // Made here, inside the test's fake clock, not in setUp: a completer
    // made outside it delivers on the real clock and pump never sees it.
    reply = Completer();
    return reply.future;
  }

  /// Installs a fake as [PublicProfileService.instance] for the running
  /// test (call it from `setUp` or the test) and puts the real one back after.
  static FakePublicProfileService install() {
    final original = PublicProfileService.instance;
    final fake = FakePublicProfileService();
    PublicProfileService.instance = fake;
    addTearDown(() => PublicProfileService.instance = original);
    return fake;
  }
}

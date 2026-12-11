// Which phones offer the shared clip (lib/helpers/clip_maker.dart). The clip
// itself is made by each phone's own video tools and is proven on devices by
// integration_test/watch_together_test.dart.

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/helpers/clip_maker.dart';

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('iPhone and Android can make clips, nothing else can', () {
    final able = {
      for (final platform in TargetPlatform.values)
        if ((debugDefaultTargetPlatformOverride = platform) == platform &&
            ClipMaker().available)
          platform,
    };

    expect(able, {TargetPlatform.iOS, TargetPlatform.android});
  });
}

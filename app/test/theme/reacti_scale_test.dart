// Pins the refresh's radius and type scales so a drive-by edit cannot drift
// them away from the mockups.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/theme/reacti_scale.dart';

void main() {
  test('radius scale is 6 / 12 / 18 / 24 plus a pill', () {
    expect(ReactiRadius.small, 6);
    expect(ReactiRadius.medium, 12);
    expect(ReactiRadius.large, 18);
    expect(ReactiRadius.extraLarge, 24);
    expect(ReactiRadius.pill, greaterThanOrEqualTo(100));
  });

  testWidgets('type scale sizes and weights at the design size', (
    tester,
  ) async {
    late Map<String, TextStyle> styles;
    late double unit;
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(375, 812),
        builder: (_, _) {
          styles = {
            'chatBody': ReactiType.chatBody,
            'listName': ReactiType.listName,
            'preview': ReactiType.preview,
            'meta': ReactiType.meta,
            'badge': ReactiType.badge,
            'tabLabel': ReactiType.tabLabel,
          };
          // .sp scales every size by the same factor; divide it out.
          unit = 1.sp;
          return const SizedBox();
        },
      ),
    );

    double size(String k) => styles[k]!.fontSize! / unit;
    expect(size('chatBody'), closeTo(16, 0.001));
    expect(size('listName'), closeTo(17, 0.001));
    expect(size('preview'), closeTo(15, 0.001));
    expect(size('meta'), closeTo(13, 0.001));
    expect(size('badge'), closeTo(12, 0.001));
    expect(size('tabLabel'), closeTo(11, 0.001));
    expect(styles['listName']!.fontWeight, FontWeight.w600);
    expect(styles['badge']!.fontWeight, FontWeight.w700);
    // System font on purpose: no style names a family.
    expect(styles.values.every((s) => s.fontFamily == null), isTrue);
  });
}

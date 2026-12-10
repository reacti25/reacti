// The group Media tab: the server only sends what this member may see, so
// every tile opens. A video shows a play mark, not a broken picture.

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/presentation/full_screen_image_viewer.dart';
import 'package:reacti_app/features/group_details/model/group_media_response.dart';
import 'package:reacti_app/features/group_details/presentation/group_details_screen.dart';

void main() {
  Future<void> pumpGrid(WidgetTester tester, List<Media> media) async {
    await tester.pumpWidget(
      ScreenUtilInit(
        designSize: const Size(375, 812),
        builder:
            (_, _) => MaterialApp(
              home: Scaffold(
                body: GroupImageGrid(
                  response: GroupMediaResponse(data: Data(media: media)),
                ),
              ),
            ),
      ),
    );
    await tester.pump();
  }

  testWidgets('a video tile shows a play mark', (tester) async {
    await pumpGrid(tester, [
      Media(id: 1, fileUrl: 'https://example.invalid/a.mp4', fileType: 'video'),
    ]);

    expect(find.byIcon(Icons.play_circle_fill), findsOneWidget);
  });

  testWidgets('tapping a photo opens it full screen', (tester) async {
    await pumpGrid(tester, [
      Media(id: 2, fileUrl: 'https://example.invalid/b.jpg', fileType: 'image'),
    ]);

    await tester.tap(find.byKey(const Key('group-media-0')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(FullScreenImageViewer), findsOneWidget);
  });
}

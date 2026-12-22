// Widget tests for the composer (SendMessageWidget) after the Option B
// "staged attachment moves inside the composer" fix
// (docs/PLAN-composer-attachment-ux-2026-06-12.md).
//
// They pin: the staged preview renders INSIDE the composer container (not
// floating above the input), the × control clears it, the send button toggles
// its lit/resting state, and — the regression that matters — tapping send with
// a staged attachment still feeds onSend exactly once with the file and media
// type (the optimistic-insert path the rest of the chat/patent pipeline relies
// on). `sendMessageRx` is faked so no network is touched.

import 'package:reacti_app/features/chat/data/rx_send_message/rx.dart';
import 'package:reacti_app/features/chat/presentation/widget/send_message_widget.dart';
import 'package:reacti_app/gen/colors.gen.dart';
import 'package:reacti_app/theme/app_theme.dart';
import 'package:reacti_app/networks/api_access.dart' as api_access;
import 'package:camera/camera.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rxdart/subjects.dart';

import '../../../../support/test_storage.dart';

/// Fake 1:1 sender: records nothing and returns `false` so the success branch
/// (`getAllChatRx.getAllChat()`) is skipped — the composer tests only need the
/// optimistic `onSend` to have fired, and this keeps the widget off the network.
class _StubSendMessageRx extends SendMessageRx {
  _StubSendMessageRx() : super(empty: {}, dataFetcher: BehaviorSubject<Map>());

  @override
  Future<bool> sendMessage({
    required int id,
    String? message,
    String? type,
    XFile? file,
    ProgressCallback? onSendProgress,
    int? replyToId,
    bool oneTime = false,
    int? mediaOffsetMs,
  }) async {
    for (final (sent, total) in progressReports) {
      onSendProgress?.call(sent, total);
    }
    return false;
  }

  /// The (sent, total) byte counts the fake upload reports, in order.
  List<(int, int)> progressReports = [];
}

Widget _wrap(Widget child, {ThemeData? theme}) => ScreenUtilInit(
  designSize: const Size(375, 812),
  minTextAdapt: true,
  builder:
      (context, _) => MaterialApp(theme: theme, home: Scaffold(body: child)),
);

void main() {
  late SendMessageRx originalSend;
  late TextEditingController controller;
  late ValueNotifier<XFile?> image;
  late ValueNotifier<String?> mediaType;

  setUp(() async {
    await initTestGetStorage();
    initTestSecureStorage();
    originalSend = api_access.sendMessageRx;
    api_access.sendMessageRx = _StubSendMessageRx();
    controller = TextEditingController();
    image = ValueNotifier<XFile?>(null);
    mediaType = ValueNotifier<String?>(null);
  });

  // Drive layout at a real phone surface so ScreenUtil (designSize 375×812)
  // resolves `.w/.h/.sp` 1:1 instead of over-scaling the default 800×600 test
  // window.
  void usePhoneSurface(WidgetTester tester) {
    tester.view.physicalSize = const Size(375 * 3, 812 * 3);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  tearDown(() {
    api_access.sendMessageRx = originalSend;
    controller.dispose();
    image.dispose();
    mediaType.dispose();
  });

  SendMessageWidget composer({
    Function(String, XFile?, String, int)? onSend,
    VoidCallback? onTapCamera,
  }) {
    return SendMessageWidget(
      id: 1,
      isGroup: false,
      messageController: controller,
      image: image,
      mediaType: mediaType,
      onSend: onSend,
      onTapCamera: onTapCamera,
    );
  }

  BoxDecoration sendButtonDecoration(WidgetTester tester) {
    final container = tester.widget<Container>(
      find.byKey(const Key('composer_send_button')),
    );
    return container.decoration! as BoxDecoration;
  }

  // The label was white on the white composer card in light mode.
  testWidgets('Hebrew typed into the box starts on the right', (tester) async {
    await tester.pumpWidget(_wrap(composer()));
    TextDirection? direction() =>
        tester.widget<TextField>(find.byType(TextField)).textDirection;
    expect(direction(), TextDirection.ltr);

    await tester.enterText(find.byType(TextField), 'שלום');
    await tester.pump();
    expect(direction(), TextDirection.rtl);

    await tester.enterText(find.byType(TextField), 'Hi');
    await tester.pump();
    expect(direction(), TextDirection.ltr);
  });

  testWidgets('the staged attachment label is readable in light mode', (
    tester,
  ) async {
    usePhoneSurface(tester);
    image.value = XFile('/tmp/clip.mp4');
    mediaType.value = 'video';

    await tester.pumpWidget(_wrap(composer(), theme: AppTheme.light));
    await tester.pump();

    final label = tester.widget<Text>(find.text('1 video ready to send'));
    expect(label.style!.color, ReactiColors.light.textPrimary);
  });

  testWidgets(
    'staged attachment renders inside the composer container with a remove control and label',
    (tester) async {
      usePhoneSurface(tester);
      image.value = XFile('/tmp/clip.mp4');
      mediaType.value = 'video';

      await tester.pumpWidget(_wrap(composer()));
      await tester.pump();

      final preview = find.byKey(const Key('staged_attachment_preview'));
      final container = find.byKey(const Key('composer_container'));

      expect(preview, findsOneWidget);
      // The preview lives INSIDE the composer container — the same container
      // that holds the send button — rather than floating above the input.
      expect(find.descendant(of: container, matching: preview), findsOneWidget);
      expect(
        find.descendant(
          of: container,
          matching: find.byKey(const Key('composer_send_button')),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('remove_staged_attachment')), findsOneWidget);
      expect(find.text('1 video ready to send'), findsOneWidget);
    },
  );

  testWidgets(
    'tapping the × clears the staged attachment and hides the preview',
    (tester) async {
      usePhoneSurface(tester);
      image.value = XFile('/tmp/clip.mp4');
      mediaType.value = 'video';

      await tester.pumpWidget(_wrap(composer()));
      await tester.pump();
      expect(
        find.byKey(const Key('staged_attachment_preview')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('remove_staged_attachment')));
      await tester.pump();

      expect(image.value, isNull);
      expect(mediaType.value, isNull);
      expect(find.byKey(const Key('staged_attachment_preview')), findsNothing);
    },
  );

  testWidgets('the remove × is labelled and takes taps across 48x48, while '
      'still drawn at its small size', (tester) async {
    usePhoneSurface(tester);
    final semantics = tester.ensureSemantics();
    image.value = XFile('/tmp/clip.mp4');
    mediaType.value = 'video';

    await tester.pumpWidget(_wrap(composer()));
    await tester.pump();

    final remove = find.byKey(const Key('remove_staged_attachment'));
    expect(find.bySemanticsLabel('Remove attachment'), findsOneWidget);
    expect(tester.getSize(remove), const Size(48, 48));
    // The round mark itself keeps its old size.
    final mark = find.descendant(of: remove, matching: find.byType(Container));
    expect(tester.getSize(mark).width, lessThan(30));

    // A tap near the tap area's lower edge, well off the mark, still removes.
    await tester.tapAt(tester.getBottomLeft(remove) + const Offset(4, -4));
    await tester.pump();
    expect(image.value, isNull);

    // And through a screen reader.
    image.value = XFile('/tmp/clip.mp4');
    mediaType.value = 'video';
    await tester.pump();
    tester.semantics.tap(find.semantics.byLabel('Remove attachment'));
    await tester.pump();
    expect(image.value, isNull);
    semantics.dispose();
  });

  testWidgets(
    'send button is hidden when empty and shows, lit, when text or media is '
    'staged',
    (tester) async {
      usePhoneSurface(tester);
      await tester.pumpWidget(_wrap(composer()));
      await tester.pump();
      final send = find.byKey(const Key('composer_send_button'));

      // Empty composer → nothing to send, so no button (as in WhatsApp).
      expect(send, findsNothing);

      // Typed text → the lit accent, at once.
      controller.text = 'hello';
      await tester.pump();
      expect(sendButtonDecoration(tester).color, AppColors.allPrimaryColor);

      // No text but a staged attachment → still lit.
      controller.clear();
      image.value = XFile('/tmp/clip.mp4');
      mediaType.value = 'video';
      await tester.pump();
      expect(sendButtonDecoration(tester).color, AppColors.allPrimaryColor);

      // Emptied again → gone once the fade ends.
      image.value = null;
      mediaType.value = null;
      await tester.pumpAndSettle();
      expect(send, findsNothing);
    },
  );

  testWidgets(
    'tapping send with a staged image invokes onSend once with the file and media type',
    (tester) async {
      usePhoneSurface(tester);
      final calls = <List<dynamic>>[];
      image.value = XFile('/tmp/photo.jpg');
      mediaType.value = 'image';

      await tester.pumpWidget(
        _wrap(
          composer(
            onSend:
                (text, file, media, tempId) =>
                    calls.add([text, file, media, tempId]),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byKey(const Key('composer_send_button')));
      await tester.pump();

      expect(calls, hasLength(1));
      final call = calls.single;
      expect((call[1] as XFile?)?.path, '/tmp/photo.jpg'); // file forwarded
      expect(call[2], 'image'); // mediaType forwarded
    },
  );

  testWidgets('upload progress reaches the chat once per whole percent', (
    tester,
  ) async {
    usePhoneSurface(tester);
    // The network layer reports every chunk: here 1000 reports for one upload,
    // then two with an unknown total.
    (api_access.sendMessageRx as _StubSendMessageRx).progressReports = [
      for (var sent = 1; sent <= 1000; sent++) (sent, 1000),
      (5, -1),
      (5, 0),
    ];
    final reported = <double>[];
    controller.text = 'hello';

    await tester.pumpWidget(
      _wrap(
        SendMessageWidget(
          id: 1,
          isGroup: false,
          messageController: controller,
          image: image,
          mediaType: mediaType,
          onProgress: (_, progress) => reported.add(progress),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('composer_send_button')));
    await tester.pump();

    // Each report rebuilds the whole message list, and the bubble shows whole
    // percents only: 0 to 100 is 101 values, never 1000.
    expect(reported, hasLength(101));
    expect(reported.last, 1.0);
  });

  // The bar as WhatsApp's: "+", the field, and one lime button at the end
  // that is the camera until there is something to send.
  group('refreshed composer', () {
    final cameraButton = find.byKey(const Key('composer_camera_button'));
    final sendButton = find.byKey(const Key('composer_send_button'));

    testWidgets('the lime camera sits at the end of the bar, outside the '
        'field, and opens the camera', (tester) async {
      usePhoneSurface(tester);
      var opened = 0;
      await tester.pumpWidget(_wrap(composer(onTapCamera: () => opened++)));
      await tester.pump();

      expect(cameraButton, findsOneWidget);
      expect(
        find.descendant(of: find.byType(TextFormField), matching: cameraButton),
        findsNothing,
      );
      expect(
        tester.getCenter(cameraButton).dx,
        greaterThan(tester.getCenter(find.byType(TextFormField)).dx),
      );
      expect(sendButton, findsNothing);
      await tester.tap(cameraButton);
      expect(opened, 1);
    });

    testWidgets('typing turns the camera into the send arrow', (tester) async {
      usePhoneSurface(tester);
      await tester.pumpWidget(_wrap(composer(onTapCamera: () {})));
      await tester.pump();

      controller.text = 'On my way';
      await tester.pumpAndSettle();

      expect(cameraButton, findsNothing);
      expect(sendButton, findsOneWidget);
    });

    testWidgets('no camera without a handler or with media staged', (
      tester,
    ) async {
      usePhoneSurface(tester);
      await tester.pumpWidget(_wrap(composer()));
      await tester.pump();
      expect(cameraButton, findsNothing);

      await tester.pumpWidget(_wrap(composer(onTapCamera: () {})));
      image.value = XFile('/tmp/photo.jpg');
      mediaType.value = 'image';
      await tester.pumpAndSettle();
      expect(cameraButton, findsNothing);
      expect(sendButton, findsOneWidget);
    });

    testWidgets('attach is a round "+"', (tester) async {
      usePhoneSurface(tester);
      await tester.pumpWidget(_wrap(composer()));
      await tester.pump();

      final attach = find.byKey(const Key('composer_attach_button'));
      expect(
        find.descendant(of: attach, matching: find.byIcon(Icons.add_rounded)),
        findsOneWidget,
      );
    });

    testWidgets('the field is a borderless pill, even under the app theme', (
      tester,
    ) async {
      usePhoneSurface(tester);
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(375, 812),
          minTextAdapt: true,
          builder:
              (context, _) => MaterialApp(
                theme: AppTheme.dark,
                home: Scaffold(body: composer()),
              ),
        ),
      );
      await tester.pump();

      final field = tester.widget<TextField>(find.byType(TextField));
      final border = field.decoration!.enabledBorder! as OutlineInputBorder;
      expect(border.borderSide, BorderSide.none);
      expect(field.decoration!.fillColor, ReactiColors.dark.card);
    });

    testWidgets('a lit send button shows a black arrow on lime', (
      tester,
    ) async {
      usePhoneSurface(tester);
      controller.text = 'hi';
      await tester.pumpWidget(_wrap(composer()));
      await tester.pump();

      final arrow = tester.widget<Icon>(
        find.byIcon(Icons.arrow_upward_rounded),
      );
      expect(arrow.color, ReactiColors.dark.onBrandFill);
      expect(sendButtonDecoration(tester).color, ReactiColors.dark.brandFill);
    });
  });
}

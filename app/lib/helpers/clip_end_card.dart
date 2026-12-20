import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../features/chat/logic/clip_recipe.dart';
import '../gen/assets.gen.dart';

/// The picture a shared clip ends on: the app's logo, "Made with Reacti" and
/// the address, on black.
///
/// A clip travels without its message once it is saved or passed on; this is
/// what still says where it came from. It is drawn here, once, and handed to
/// each phone's video tool as a finished PNG, so both phones show the very
/// same card and neither decides anything about its looks.
///
/// The picture is the clip's size: [ClipRecipe.width] by [height] (the
/// recipe's, which follows the media's shape). Asking again for the same
/// height returns the one already drawn.
Future<Uint8List> clipEndCard(int height) => _cards[height] ??= _paint(height);

/// Cards already drawn, by height; a handful at most (one per media shape).
final Map<int, Future<Uint8List>> _cards = {};

/// What the card says under the logo.
const String _title = 'Made with Reacti';

/// The app's lime, for the address.
const ui.Color _lime = ui.Color(0xFFDCFC53);

Future<Uint8List> _paint(int height) async {
  final size = ui.Size(ClipRecipe.width + 0.0, height + 0.0);
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder, ui.Offset.zero & size);
  canvas.drawColor(const ui.Color(0xFF000000), ui.BlendMode.src);

  // The three parts sit as one block around the picture's middle.
  const logoWidth = 176.0;
  final logo = await vg.loadPicture(SvgAssetLoader(Assets.icons.appLogo), null);
  final logoScale = logoWidth / logo.size.width;
  final logoHeight = logo.size.height * logoScale;
  final title = _line(_title, 46, const ui.Color(0xFFFFFFFF));
  final link = _line(ClipRecipe.markText, 36, _lime);
  const gapUnderLogo = 44.0;
  const gapUnderTitle = 14.0;
  final block =
      logoHeight + gapUnderLogo + title.height + gapUnderTitle + link.height;
  var top = (size.height - block) / 2;

  canvas
    ..save()
    ..translate((size.width - logoWidth) / 2, top)
    ..scale(logoScale)
    ..drawPicture(logo.picture)
    ..restore();
  top += logoHeight + gapUnderLogo;
  title.paint(canvas, ui.Offset((size.width - title.width) / 2, top));
  top += title.height + gapUnderTitle;
  link.paint(canvas, ui.Offset((size.width - link.width) / 2, top));

  final picture = recorder.endRecording();
  final image = await picture.toImage(ClipRecipe.width, height);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  logo.picture.dispose();
  picture.dispose();
  image.dispose();
  title.dispose();
  link.dispose();
  return bytes!.buffer.asUint8List();
}

/// One line of the card, measured and ready to paint.
TextPainter _line(String text, double size, ui.Color color) => TextPainter(
  text: TextSpan(
    text: text,
    style: TextStyle(
      color: color,
      fontSize: size,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.2,
    ),
  ),
  textDirection: ui.TextDirection.ltr,
)..layout();

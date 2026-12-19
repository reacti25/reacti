// The picture a shared clip ends on (lib/helpers/clip_end_card.dart): each
// phone's video tool shows it as it is, so it must be a PNG of the clip's
// own size.

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/features/chat/logic/clip_recipe.dart';
import 'package:reacti_app/helpers/clip_end_card.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the end card is a PNG as big as the clip, drawn once', () async {
    final card = await clipEndCard(704);

    // A PNG opens with its signature; width and height follow in its first
    // block, four bytes each.
    expect(card.sublist(1, 4), 'PNG'.codeUnits);
    final header = ByteData.sublistView(card, 16, 24);
    expect(header.getUint32(0), ClipRecipe.width);
    expect(header.getUint32(4), 704);
    expect(identical(await clipEndCard(704), card), isTrue);
  });

  test('a clip of another height gets a card of its own height', () async {
    final card = await clipEndCard(ClipRecipe.maxHeight);

    final header = ByteData.sublistView(card, 16, 24);
    expect(header.getUint32(4), ClipRecipe.maxHeight);
  });
}

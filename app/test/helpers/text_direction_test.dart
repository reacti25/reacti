// A message reads in the direction of its first letter, so Hebrew typed in
// the English app is laid out right-to-left.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/helpers/text_direction.dart';

void main() {
  test('Hebrew and Arabic read right-to-left', () {
    expect(directionOfText('שלום, מה נשמע?'), TextDirection.rtl);
    expect(directionOfText('مرحبا'), TextDirection.rtl);
  });

  test('English reads left-to-right', () {
    expect(directionOfText('Hello there'), TextDirection.ltr);
  });

  test('the first letter decides, past digits, emoji and punctuation', () {
    expect(directionOfText('123 😀 שלום hello'), TextDirection.rtl);
    expect(directionOfText('"OK" אמר'), TextDirection.ltr);
  });

  test('text with no letters is left-to-right', () {
    expect(directionOfText(''), TextDirection.ltr);
    expect(directionOfText('😀 42!'), TextDirection.ltr);
  });
}

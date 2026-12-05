import 'package:flutter/widgets.dart';

/// The direction a piece of typed text reads in, decided the way WhatsApp
/// and the Unicode rules do: by its first letter. Hebrew and Arabic letters
/// give right-to-left; anything else, and text with no letters at all (an
/// emoji, a number), gives left-to-right.
///
/// The app's own screens are English, so a Hebrew message would otherwise be
/// laid out as left-to-right text: its full stop lands on the wrong side and
/// a long message lines up on the left.
///
/// Example: `Text(message, textDirection: directionOfText(message))`.
TextDirection directionOfText(String text) {
  for (final rune in text.runes) {
    if (_isRtlLetter(rune)) return TextDirection.rtl;
    if (_isLtrLetter(rune)) return TextDirection.ltr;
  }
  return TextDirection.ltr;
}

/// Whether [rune] is a Hebrew or Arabic letter (including the presentation
/// forms keyboards can produce).
bool _isRtlLetter(int rune) =>
    (rune >= 0x0590 && rune <= 0x08FF) || (rune >= 0xFB1D && rune <= 0xFEFC);

/// Whether [rune] is a letter of a left-to-right script.
// ponytail: Latin, Greek and Cyrillic only; other scripts fall through to
// the left-to-right default anyway, so the answer is the same.
bool _isLtrLetter(int rune) =>
    (rune >= 0x41 && rune <= 0x5A) ||
    (rune >= 0x61 && rune <= 0x7A) ||
    (rune >= 0xC0 && rune <= 0x052F);

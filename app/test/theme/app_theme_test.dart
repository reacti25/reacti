// Unit tests for the theme hub. Dark is the refreshed neutral-grey look
// (visual refresh Phase A); light is a real light theme; the ColorScheme is
// derived from the ReactiColors tokens.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/theme/app_theme.dart';

void main() {
  /// WCAG contrast ratio between two opaque colours.
  double contrast(Color a, Color b) {
    final la = a.computeLuminance(), lb = b.computeLuminance();
    return (la > lb ? la + 0.05 : lb + 0.05) /
        (la > lb ? lb + 0.05 : la + 0.05);
  }

  // Times, hints and error lines were too pale to read in both themes.
  test('small grey text and the error red pass 4.5:1 on canvas and card', () {
    for (final c in [ReactiColors.light, ReactiColors.dark]) {
      for (final ink in [c.textSecondary, c.textTertiary, c.error]) {
        expect(contrast(ink, c.canvas), greaterThanOrEqualTo(4.5));
        expect(contrast(ink, c.card), greaterThanOrEqualTo(4.5));
      }
    }
  });

  test('dialogs, sheets and menus share one rounded shape per theme', () {
    for (final t in [AppTheme.light, AppTheme.dark]) {
      expect(t.dialogTheme.shape, isA<RoundedRectangleBorder>());
      expect(t.bottomSheetTheme.shape, isA<RoundedRectangleBorder>());
      expect(t.popupMenuTheme.shape, isA<RoundedRectangleBorder>());
    }
  });

  group('AppTheme', () {
    test('dark is a true-black canvas with white content', () {
      final dark = AppTheme.dark;
      expect(dark.brightness, Brightness.dark);
      expect(dark.scaffoldBackgroundColor, const Color(0xFF000000));
      expect(dark.colorScheme.onSurface, const Color(0xFFFFFFFF));
      expect(dark.extension<ReactiColors>()?.canvas, const Color(0xFF000000));
    });

    test('dark surfaces use the neutral grey ramp, not green-tinted greys', () {
      const dark = ReactiColors.dark;
      expect(dark.card, const Color(0xFF1C1C1E));
      expect(dark.surfaceVariant, const Color(0xFF2C2C2E));
      expect(dark.outline, const Color(0xFF3A3A3C));
      expect(dark.hairline, const Color(0xFF2C2C2E));
      expect(dark.textSecondary, const Color(0xFF8E8E93));
    });

    test('dark sent bubble is deep olive with white text', () {
      const dark = ReactiColors.dark;
      expect(dark.bubbleOut, const Color(0xFF2B3410));
      expect(dark.onBubbleOut, const Color(0xFFFFFFFF));
      expect(dark.bubbleIn, const Color(0xFF1C1C1E));
      expect(dark.onBubbleIn, const Color(0xFFFFFFFF));
    });

    test('the lime brand stays lime with black on top, in both themes', () {
      for (final c in [ReactiColors.dark, ReactiColors.light]) {
        expect(c.brandFill, const Color(0xFFDCFC53));
      }
      expect(ReactiColors.dark.brandAccent, const Color(0xFFDCFC53));
      expect(ReactiColors.dark.onBrandFill, const Color(0xFF000000));
    });

    test('light sent bubble text stays dark on the pale lime', () {
      expect(ReactiColors.light.bubbleOut, const Color(0xFFE7F59C));
      expect(ReactiColors.light.onBubbleOut, const Color(0xFF1A1A1A));
    });

    test('light uses a warm deeper canvas with white cards', () {
      final light = AppTheme.light;
      expect(light.brightness, Brightness.light);
      // Canvas is a warm, slightly-deeper neutral (not near-white); the tonal
      // step to the white cards is what creates depth.
      expect(light.scaffoldBackgroundColor, const Color(0xFFE6E3DC));
      expect(light.extension<ReactiColors>()?.card, const Color(0xFFFFFFFF));
      expect(light.colorScheme.onSurface, const Color(0xFF161513));
    });

    test('light cards carry a tinted (non-black) shadow; dark stays flat', () {
      expect(AppTheme.light.extension<ReactiColors>()?.cardShadow, isNotEmpty);
      expect(AppTheme.dark.extension<ReactiColors>()?.cardShadow, isEmpty);
    });

    test(
      'light ColorScheme.primary is the darkened brand accent, not lime',
      () {
        final light = AppTheme.light;
        // Material-drawn text/icons default to the legible accent, not lime.
        expect(light.colorScheme.primary, const Color(0xFF4F5E00));
        // The lime block lives in primaryContainer.
        expect(light.colorScheme.primaryContainer, const Color(0xFFDCFC53));
      },
    );

    test('both themes register the ReactiColors extension', () {
      expect(AppTheme.dark.extension<ReactiColors>(), isNotNull);
      expect(AppTheme.light.extension<ReactiColors>(), isNotNull);
    });

    test('ReactiColors lerp interpolates a token', () {
      final mid = ReactiColors.dark.lerp(ReactiColors.light, 0.5);
      expect(
        mid.canvas,
        Color.lerp(ReactiColors.dark.canvas, ReactiColors.light.canvas, 0.5),
      );
    });
  });
}

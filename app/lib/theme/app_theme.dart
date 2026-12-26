import 'package:reacti_app/gen/colors.gen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The app's semantic colour system and the two [ThemeData] it produces.
///
/// One source of truth for colour. [ReactiColors] holds every semantic role
/// (canvas vs card, brand fill vs brand accent, chat bubbles, text tiers,
/// hairline, avatar placeholder) with a light and a dark value; the Material
/// [ColorScheme] + component themes are derived from the same values so most
/// widgets are correct with no per-widget work.
///
/// **Dark is the primary look** (visual refresh, Phase A, 2026-12): a true
/// black canvas with neutral iOS-style greys for cards and fills, so the lime
/// brand colour is the only colour that pops. Sent bubbles are a deep olive
/// with white text rather than a lime block, which kept long threads loud.
/// Light is a sensible companion, not the priority. Widgets must read
/// `Theme.of(context)` / `context.reacti` rather than fixed [AppColors]
/// wherever a colour has to flip between modes.
final class AppTheme {
  AppTheme._();

  /// The light appearance: off-white canvas, white cards, darkened-lime accent.
  static ThemeData get light => _build(ReactiColors.light);

  /// The dark appearance: black canvas, neutral grey surfaces, lime accents.
  static ThemeData get dark => _build(ReactiColors.dark);

  /// Assembles a [ThemeData] from a [ReactiColors] token set.
  static ThemeData _build(ReactiColors c) {
    final isDark = c.brightness == Brightness.dark;

    final scheme = ColorScheme(
      brightness: c.brightness,
      // Material-drawn accents/text default to the legible brand accent
      // (darkened lime on light, lime on dark), never lime-on-white.
      primary: c.brandAccent,
      onPrimary: isDark ? const Color(0xFF1A1A1A) : const Color(0xFFFFFFFF),
      // The lime block, for filled buttons / selected states.
      primaryContainer: c.brandFill,
      onPrimaryContainer: c.onBrandFill,
      secondary: c.brandAccent,
      onSecondary: isDark ? const Color(0xFF1A1A1A) : const Color(0xFFFFFFFF),
      surface: c.card,
      onSurface: c.textPrimary,
      onSurfaceVariant: c.textSecondary,
      surfaceContainerHighest: c.surfaceVariant,
      outline: c.outline,
      outlineVariant: c.hairline,
      error: c.error,
      onError: const Color(0xFFFFFFFF),
    );

    final baseText = (isDark
            ? Typography.material2021().white
            : Typography.material2021().black)
        .apply(bodyColor: c.textPrimary, displayColor: c.textPrimary);

    return ThemeData(
      useMaterial3: false,
      brightness: c.brightness,
      primaryColor: c.brandFill,
      colorScheme: scheme,
      scaffoldBackgroundColor: c.canvas,
      canvasColor: c.canvas,
      dividerColor: c.hairline,
      shadowColor: c.shadow,
      textTheme: baseText,
      iconTheme: IconThemeData(color: c.iconPrimary),
      appBarTheme: AppBarTheme(
        backgroundColor: c.card,
        foregroundColor: c.iconPrimary,
        elevation: 0,
        // A soft hairline detaches the bar from the canvas in light; dark keeps
        // its borderless look.
        shape: isDark ? null : Border(bottom: BorderSide(color: c.hairline)),
        titleTextStyle: baseText.titleLarge?.copyWith(
          color: c.textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w600,
        ),
        systemOverlayStyle:
            isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      ),
      cardColor: c.card,
      // A soft tinted shadow lifts Material cards off the canvas in light; dark
      // has a transparent shadow, so it stays flat.
      cardTheme: CardThemeData(
        color: c.card,
        elevation: isDark ? 0 : 2,
        shadowColor: c.shadow,
        surfaceTintColor: Colors.transparent,
      ),
      bottomAppBarTheme: BottomAppBarThemeData(
        color: c.card,
        elevation: isDark ? 0 : 8,
        shadowColor: c.shadow,
        surfaceTintColor: Colors.transparent,
      ),
      // One shape family for everything that floats: sheets and dialogs
      // share a 20 radius, menus 16, so screens stop choosing their own.
      bottomSheetTheme: BottomSheetThemeData(
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        clipBehavior: Clip.antiAlias,
        backgroundColor: c.card,
        elevation: isDark ? 0 : 8,
        shadowColor: c.shadow,
        surfaceTintColor: Colors.transparent,
      ),
      dialogTheme: DialogThemeData(
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(20)),
        ),
        backgroundColor: c.card,
        elevation: isDark ? 24 : 8,
        shadowColor: c.shadow,
        titleTextStyle: baseText.titleMedium,
        contentTextStyle: baseText.bodyMedium,
      ),
      popupMenuTheme: PopupMenuThemeData(
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
        ),
        color: c.card,
        textStyle: baseText.bodyMedium,
      ),
      // The few screens that still show a stock SnackBar get the look of the
      // app's toast (ToastUtil): a dark floating capsule with white text.
      // ponytail: styled here instead of rewriting nine call sites; they sit
      // at the bottom and have no icon, move them to ToastUtil if that jars.
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: Color(0xFF2C2C2E),
        contentTextStyle: TextStyle(
          color: Colors.white,
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(18)),
        ),
      ),
      dividerTheme: DividerThemeData(color: c.hairline, space: 1),
      listTileTheme: ListTileThemeData(
        iconColor: c.iconPrimary,
        textColor: c.textPrimary,
        subtitleTextStyle: baseText.bodyMedium?.copyWith(
          color: c.textSecondary,
        ),
      ),
      textSelectionTheme: TextSelectionThemeData(cursorColor: c.brandAccent),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surfaceVariant,
        hintStyle: TextStyle(color: c.textTertiary),
        // The "@" before an @name is part of the answer, not a hint: without
        // this it takes the hint colour, too faint to read on a dark field.
        prefixStyle: baseText.titleMedium?.copyWith(color: c.textPrimary),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: c.hairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: c.brandAccent),
        ),
      ),
      // A white knob on both sides, lime track when on: the iPhone switch,
      // so a setting reads as on at a glance without a black dot on lime.
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.all(const Color(0xFFFFFFFF)),
        trackColor: WidgetStateProperty.resolveWith(
          (s) =>
              s.contains(WidgetState.selected) ? c.brandFill : c.surfaceVariant,
        ),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: c.surfaceVariant,
        selectedColor: c.brandFill,
        labelStyle: TextStyle(color: c.textPrimary),
        secondaryLabelStyle: TextStyle(color: c.onBrandFill),
        side: BorderSide(color: c.hairline),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: c.brandFill,
          foregroundColor: c.onBrandFill,
          elevation: 0,
          shape: const StadiumBorder(), // the pill CustomButton already is
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: c.brandAccent),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: c.brandAccent),
      extensions: <ThemeExtension<dynamic>>[c],
    );
  }
}

/// The semantic colour tokens, resolved per theme and read via
/// `context.reacti`. Holds the roles Material's [ColorScheme] cannot express
/// (brand fill vs accent, chat bubbles, canvas vs card, hairline, avatar
/// placeholder, text tiers).
@immutable
class ReactiColors extends ThemeExtension<ReactiColors> {
  const ReactiColors({
    required this.brightness,
    required this.canvas,
    required this.card,
    required this.surfaceVariant,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.hairline,
    required this.iconPrimary,
    required this.brandFill,
    required this.onBrandFill,
    required this.brandAccent,
    required this.bubbleIn,
    required this.onBubbleIn,
    required this.bubbleOut,
    required this.onBubbleOut,
    required this.chatBackground,
    required this.avatarPlaceholderBg,
    required this.avatarPlaceholderGlyph,
    required this.error,
    required this.outline,
    required this.shadow,
  });

  /// Which mode these tokens belong to (drives a few Material defaults).
  final Brightness brightness;

  /// Scaffold background: a cool light grey in light, true black in dark.
  final Color canvas;

  /// Rows, cards, app bar, nav bar and sheets — sit on [canvas].
  final Color card;

  /// Subtle fill for inputs, unselected chips/segments and disabled controls.
  final Color surfaceVariant;

  /// Titles, names, body copy.
  final Color textPrimary;

  /// Subtitles, timestamps, muted copy.
  final Color textSecondary;

  /// Hints and placeholders.
  final Color textTertiary;

  /// 1px dividers and borders.
  final Color hairline;

  /// Default icon colour (back, gear, kebab).
  final Color iconPrimary;

  /// Lime block for buttons / selected pills / switch-on track.
  final Color brandFill;

  /// Text/icon colour drawn on top of [brandFill].
  final Color onBrandFill;

  /// Brand colour for text/icons/active states — darkened lime on light so it
  /// stays legible on white; lime on dark.
  final Color brandAccent;

  /// Incoming chat bubble surface and its text colour.
  final Color bubbleIn;
  final Color onBubbleIn;

  /// Outgoing chat bubble surface and its text colour.
  final Color bubbleOut;
  final Color onBubbleOut;

  /// The conversation background (never pure white in light).
  final Color chatBackground;

  /// Avatar placeholder fill and glyph, so blank avatars don't vanish on white.
  final Color avatarPlaceholderBg;
  final Color avatarPlaceholderGlyph;

  /// Error / denied red.
  final Color error;

  /// Stronger border for emphasised outlines.
  final Color outline;

  /// Tinted card/sheet shadow colour (transparent in dark, which has none).
  final Color shadow;

  /// The soft, tinted elevation applied to cards, rows and sheets — empty in
  /// dark (transparent [shadow]) so dark mode keeps its flat, shadowless look.
  List<BoxShadow> get cardShadow =>
      shadow.a == 0
          ? const <BoxShadow>[]
          : [
            BoxShadow(
              color: shadow,
              offset: const Offset(0, 2),
              blurRadius: 12,
            ),
          ];

  /// Light tokens: black and white with lime sparks (option A, chosen by
  /// Achia on 2026-12-05). A cool light-grey page, white cards and incoming
  /// bubbles, a black "mine" bubble; lime stays on the seal, ticks and send.
  static const ReactiColors light = ReactiColors(
    brightness: Brightness.light,
    // A cool light grey, so the white cards and bubbles lift off it.
    canvas: Color(0xFFF2F2F4),
    card: Color(0xFFFFFFFF),
    // "Sunken": a step darker than the page, so it reads on the page and on
    // a white card alike.
    surfaceVariant: Color(0xFFE8E8EC),
    textPrimary: Color(0xFF111113),
    textSecondary: Color(0xFF5D5D63), // a true mid-grey, not pale
    // Small grey text (times, hints) must still pass 4.5:1 on the canvas.
    textTertiary: Color(0xFF66666C),
    hairline: Color(0xFFE3E3E6),
    iconPrimary: Color(0xFF1A1A1A),
    brandFill: Color(0xFFDCFC53),
    onBrandFill: Color(0xFF1A1A1A),
    brandAccent: Color(0xFF4F5E00),
    bubbleIn: Color(0xFFFFFFFF),
    onBubbleIn: Color(0xFF111113),
    // The same near-black as a dark-mode card: "mine" is black, never lime.
    bubbleOut: Color(0xFF1C1C1E),
    onBubbleOut: Color(0xFFFFFFFF),
    chatBackground: Color(0xFFF2F2F4),
    avatarPlaceholderBg: Color(0xFFE8E8EC),
    avatarPlaceholderGlyph: Color(0xFF8A8A90),
    error: Color(0xFFB83226), // 5.4:1 on the canvas, 6:1 on a white card
    outline: Color(0xFFC6C8CC),
    // A faint neutral shadow under white cards and bubbles.
    shadow: Color(0x12000000),
  );

  /// Dark tokens: a true-black canvas with the neutral grey ramp iOS and
  /// WhatsApp use (#1C1C1E / #2C2C2E / #3A3A3C), so surfaces step up evenly
  /// and nothing tints green except the brand itself.
  static const ReactiColors dark = ReactiColors(
    brightness: Brightness.dark,
    canvas: Color(0xFF000000),
    card: Color(0xFF1C1C1E),
    surfaceVariant: Color(0xFF2C2C2E),
    textPrimary: Color(0xFFFFFFFF),
    textSecondary: Color(0xFF8E8E93),
    // Lighter than iOS's tertiary grey, which fails 4.5:1 on a dark card.
    textTertiary: Color(0xFF86868B),
    hairline: Color(0xFF2C2C2E),
    iconPrimary: Color(0xFFFFFFFF),
    brandFill: Color(0xFFDCFC53),
    onBrandFill: Color(0xFF000000),
    brandAccent: Color(0xFFDCFC53),
    bubbleIn: Color(0xFF1C1C1E),
    onBubbleIn: Color(0xFFFFFFFF),
    // A deep olive keeps "mine" on-brand without a wall of lime; white text
    // on it is far above the 4.5:1 contrast floor.
    bubbleOut: Color(0xFF2B3410),
    onBubbleOut: Color(0xFFFFFFFF),
    chatBackground: Color(0xFF000000),
    avatarPlaceholderBg: Color(0xFF2C2C2E),
    avatarPlaceholderGlyph: Color(0xFF8E8E93),
    error: Color(0xFFFF453A), // the bright red dark surfaces need
    // The raised grey: one step above surfaceVariant, for emphasised edges.
    outline: Color(0xFF3A3A3C),
    shadow: Color(0x00000000), // dark stays flat: depth comes from the greys
  );

  @override
  ReactiColors copyWith({
    Brightness? brightness,
    Color? canvas,
    Color? card,
    Color? surfaceVariant,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? hairline,
    Color? iconPrimary,
    Color? brandFill,
    Color? onBrandFill,
    Color? brandAccent,
    Color? bubbleIn,
    Color? onBubbleIn,
    Color? bubbleOut,
    Color? onBubbleOut,
    Color? chatBackground,
    Color? avatarPlaceholderBg,
    Color? avatarPlaceholderGlyph,
    Color? error,
    Color? outline,
    Color? shadow,
  }) {
    return ReactiColors(
      brightness: brightness ?? this.brightness,
      canvas: canvas ?? this.canvas,
      card: card ?? this.card,
      surfaceVariant: surfaceVariant ?? this.surfaceVariant,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      hairline: hairline ?? this.hairline,
      iconPrimary: iconPrimary ?? this.iconPrimary,
      brandFill: brandFill ?? this.brandFill,
      onBrandFill: onBrandFill ?? this.onBrandFill,
      brandAccent: brandAccent ?? this.brandAccent,
      bubbleIn: bubbleIn ?? this.bubbleIn,
      onBubbleIn: onBubbleIn ?? this.onBubbleIn,
      bubbleOut: bubbleOut ?? this.bubbleOut,
      onBubbleOut: onBubbleOut ?? this.onBubbleOut,
      chatBackground: chatBackground ?? this.chatBackground,
      avatarPlaceholderBg: avatarPlaceholderBg ?? this.avatarPlaceholderBg,
      avatarPlaceholderGlyph:
          avatarPlaceholderGlyph ?? this.avatarPlaceholderGlyph,
      error: error ?? this.error,
      outline: outline ?? this.outline,
      shadow: shadow ?? this.shadow,
    );
  }

  @override
  ReactiColors lerp(ThemeExtension<ReactiColors>? other, double t) {
    if (other is! ReactiColors) return this;
    return ReactiColors(
      brightness: t < 0.5 ? brightness : other.brightness,
      canvas: Color.lerp(canvas, other.canvas, t)!,
      card: Color.lerp(card, other.card, t)!,
      surfaceVariant: Color.lerp(surfaceVariant, other.surfaceVariant, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textTertiary: Color.lerp(textTertiary, other.textTertiary, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      iconPrimary: Color.lerp(iconPrimary, other.iconPrimary, t)!,
      brandFill: Color.lerp(brandFill, other.brandFill, t)!,
      onBrandFill: Color.lerp(onBrandFill, other.onBrandFill, t)!,
      brandAccent: Color.lerp(brandAccent, other.brandAccent, t)!,
      bubbleIn: Color.lerp(bubbleIn, other.bubbleIn, t)!,
      onBubbleIn: Color.lerp(onBubbleIn, other.onBubbleIn, t)!,
      bubbleOut: Color.lerp(bubbleOut, other.bubbleOut, t)!,
      onBubbleOut: Color.lerp(onBubbleOut, other.onBubbleOut, t)!,
      chatBackground: Color.lerp(chatBackground, other.chatBackground, t)!,
      avatarPlaceholderBg:
          Color.lerp(avatarPlaceholderBg, other.avatarPlaceholderBg, t)!,
      avatarPlaceholderGlyph:
          Color.lerp(avatarPlaceholderGlyph, other.avatarPlaceholderGlyph, t)!,
      error: Color.lerp(error, other.error, t)!,
      outline: Color.lerp(outline, other.outline, t)!,
      shadow: Color.lerp(shadow, other.shadow, t)!,
    );
  }
}

/// Ergonomic access to [ReactiColors] from a [BuildContext].
extension ReactiColorsX on BuildContext {
  /// The active theme's [ReactiColors], falling back to the dark tokens (the
  /// primary look) when a theme without the extension is in scope — e.g.
  /// a bare `MaterialApp` in a widget test — so nothing throws.
  ReactiColors get reacti =>
      Theme.of(this).extension<ReactiColors>() ?? ReactiColors.dark;
}

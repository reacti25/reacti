import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../helpers/reduce_motion.dart';
import '../../../../theme/app_theme.dart';
import '../../../../theme/reacti_scale.dart';
import 'chat_bubble_layout.dart';
import 'one_time_notice.dart';

/// The opaque card a recipient sees in place of sealed media, before the tap.
///
/// **It never shows the media.** No thumbnail, no blur, no glimpse: the owner
/// decided a sealed photo stays completely sealed until it is opened. The
/// card only says how to open it: the lime seal glyph and a lime "Tap to
/// open" pill ("Tap to view once" for one-time media, with its "1" marker),
/// with the send time in the bottom corner and, in a group, the sender's
/// name in the top corner. It carries no "Sealed photo"
/// title: a sealed card is the whole point of the app and needs no caption
/// (the words stay in the screen-reader label only). It also says nothing
/// about the reaction: the owner does not want the viewer reminded of the
/// camera at the moment of opening, so the reaction stays natural (the
/// welcome screens and the walkthrough explain it beforehand).
///
/// Pure drawing. The tap that opens the media (and drives `mark-viewed` and
/// the silent reaction recording) belongs to the `InkWell` around this card
/// in `ReceiverMessageWidget`, so changing the look cannot touch the flow.
class SealedMediaCard extends StatelessWidget {
  /// Creates the sealed card.
  ///
  /// [mediaKind] is the message's media kind (`image`, `video` or
  /// `reaction`) and [oneTime] whether it opens once. [firstName] is the
  /// sender, drawn on the card only when [showName] (a group); [time] is the
  /// send time shown in the bottom corner.
  const SealedMediaCard({
    super.key,
    required this.mediaKind,
    required this.oneTime,
    this.firstName,
    this.showName = false,
    this.time,
  });

  /// The text on the lime label of ordinary sealed media.
  static const String openLabel = 'Tap to open';

  /// The text on the lime label of one-time media.
  static const String openOnceLabel = 'Tap to view once';

  /// How long the single band of light takes to cross the lime label.
  static const Duration sheenDuration = Duration(milliseconds: 1200);

  /// The media kind: `image`, `video` or `reaction`.
  final String? mediaKind;

  /// Whether this is one-time media.
  final bool oneTime;

  /// Sender's first name: spoken to screen readers, and drawn in the top
  /// corner when [showName].
  final String? firstName;

  /// Whether the card names its sender. True on the card that opens a run of
  /// messages in a group, where the name says whose they are, as WhatsApp puts the name inside a group bubble. False in
  /// a one-to-one chat, where the top bar already says who it is from. The
  /// sender's picture is never on the card: it sits beside it.
  final bool showName;

  /// Human-readable send time.
  final String? time;

  /// The always-dark surface of the card. Deliberately the same in light and
  /// dark mode: a sealed message reads as a dark envelope on either canvas,
  /// and the lime label and white text on it keep their contrast.
  static const Color _surfaceTop = Color(0xFF191B14);
  static const Color _surfaceBottom = Color(0xFF0E0F0B);

  /// The faint olive glow behind the seal glyph.
  static const Color _glow = Color(0xFF2C3512);

  /// Brand lime, fixed for the same reason as the surface: on this always-dark
  /// card the darkened light-mode accent would be unreadable.
  static final Color _lime = ReactiColors.dark.brandFill;

  /// Secondary text on the card.
  static final Color _muted = ReactiColors.dark.textSecondary;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: _semanticLabel,
      excludeSemantics: true,
      child: _PressIn(
        child: Container(
          key: const Key('sealed-media-card'),
          width: 248.w,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: chatBubbleRadius(outgoing: false),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [_surfaceTop, _surfaceBottom],
            ),
          ),
          child: Stack(
            children: [
              const Positioned.fill(child: _SealedBackdrop()),
              // The glyph and the pill, centred. The bottom gap leaves a
              // line for the time, which sits in the corner under the pill
              // like the time of any bubble.
              Padding(
                padding: EdgeInsets.fromLTRB(12.w, 14.h, 12.w, 27.h),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SealGlyph(),
                      SizedBox(height: 12.h),
                      _buildOpenLabel(context),
                    ],
                  ),
                ),
              ),
              if (showName && _name.isNotEmpty)
                PositionedDirectional(
                  top: 9.h,
                  start: 12.w,
                  // Narrow enough to stay clear of the centred glyph.
                  width: 78.w,
                  child: Text(
                    _name,
                    key: const Key('sealed-card-name'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5.sp,
                      fontWeight: FontWeight.w600,
                      color: _lime,
                    ),
                  ),
                ),
              PositionedDirectional(
                bottom: 7.h,
                end: 11.w,
                child: Text(
                  time ?? '',
                  style: TextStyle(fontSize: 11.sp, color: _muted),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// "Sealed photo" / "Sealed video" / "Sealed reaction". Spoken by screen
  /// readers only; the card shows no title.
  String get _title => switch (mediaKind) {
    'video' => 'Sealed video',
    'reaction' => 'Sealed reaction',
    _ => 'Sealed photo',
  };

  /// The sender's first name, trimmed; empty when there is none.
  String get _name => firstName?.trim() ?? '';

  /// One spoken sentence for screen readers, since the visual parts are
  /// excluded from semantics as a single button.
  String get _semanticLabel {
    final from = _name.isEmpty ? '' : ' from $_name';
    final open = oneTime ? openOnceLabel : openLabel;
    return '$_title$from. $open.';
  }

  /// The lime pill that says how to open it, as wide as its words (not the
  /// card), with the "1" marker in front for one-time media.
  Widget _buildOpenLabel(BuildContext context) {
    final radius = BorderRadius.circular(ReactiRadius.pill);
    // A band of light crosses the pill once when the card appears, to draw
    // the eye to the one thing to do here. Once, not on a loop: an endless
    // animation would also keep every "wait until the screen is still" test
    // waiting forever.
    // With Reduce Motion on it starts at its end, where nothing is drawn.
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: reduceMotionOf(context) ? 1 : 0, end: 1),
      duration: sheenDuration,
      curve: Curves.easeInOut,
      builder:
          (context, t, child) => Container(
            constraints: BoxConstraints(minHeight: 36.h),
            padding: EdgeInsets.symmetric(horizontal: 18.w, vertical: 6.h),
            decoration: BoxDecoration(color: _lime, borderRadius: radius),
            foregroundDecoration: BoxDecoration(
              borderRadius: radius,
              // The band starts off the pill's left edge (t = 0) and ends
              // off its right edge (t = 1), so at rest nothing is drawn.
              gradient: LinearGradient(
                begin: Alignment(-3 + 4 * t, 0),
                end: Alignment(-1 + 4 * t, 0),
                colors: const [
                  Color(0x00FFFFFF),
                  Color(0x73FFFFFF),
                  Color(0x00FFFFFF),
                ],
              ),
            ),
            child: child,
          ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 7.w,
        children: [
          if (oneTime) OneTimeBadge(color: Colors.black, size: 16.w),
          // Flexible: with large accessibility text the words wrap inside
          // the pill instead of running off the card.
          Flexible(
            child: Text(
              oneTime ? openOnceLabel : openLabel,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15.sp,
                fontWeight: FontWeight.w600,
                color: Colors.black,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The lime seal glyph: a fine-line smiling speech bubble (eyes, smile and
/// three sparks, like the Reacti logo) on a softly shaded lime disc that
/// glows instead of carrying a hard ring. Option A of the 2026-12-06 canvas,
/// picked by Achia: same 44 size as before, a third thinner lines.
class SealGlyph extends StatelessWidget {
  /// Creates the glyph, [size] logical pixels across before scaling.
  const SealGlyph({super.key, this.size = 44});

  /// The circle's diameter; the mark inside is a little over half of it.
  final double size;

  /// The fine-line seal, stroked black. 1.25 wide in a 24 box: thin enough
  /// to read as drawn rather than blocky, thick enough to stay sharp at the
  /// 22 size the quoted-video tile uses.
  static const String _svg =
      '<svg viewBox="0 0 24 24" fill="none" stroke="#000000" '
      'stroke-width="1.25" stroke-linecap="round" stroke-linejoin="round">'
      '<path d="M4.5 8a3.5 3.5 0 0 1 3.5-3.5h7.5A3.5 3.5 0 0 1 19 8v4.6'
      'a3.5 3.5 0 0 1-3.5 3.5h-5.2l-3.8 3.2v-3.4A3.5 3.5 0 0 1 4.5 12.6z"/>'
      '<circle cx="9.6" cy="9.2" r="0.85" fill="#000000" stroke="none"/>'
      '<circle cx="13.9" cy="9.2" r="0.85" fill="#000000" stroke="none"/>'
      '<path d="M9.4 12.1c1.3 1.15 3.4 1.15 4.7 0"/>'
      '<path d="M19.8 3.2l-.7 1.3M21.7 5.4l-1.4.4M18 2.4l-.1 1.2"/></svg>';

  /// The disc's lit and shaded edges around the brand lime.
  static const Color _limeLight = Color(0xFFEEFF9A);
  static const Color _limeShade = Color(0xFFC6E63C);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size.w,
      height: size.w,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        // Lit from the top left, so the disc reads as a raised seal.
        gradient: RadialGradient(
          center: const Alignment(-0.3, -0.4),
          colors: [_limeLight, SealedMediaCard._lime, _limeShade],
          stops: const [0, 0.55, 1],
        ),
        boxShadow: [
          BoxShadow(
            color: SealedMediaCard._lime.withValues(alpha: 0.38),
            blurRadius: size * 16 / 44,
          ),
        ],
      ),
      child: SvgPicture.string(
        _svg,
        width: (size * 26 / 44).w,
        height: (size * 26 / 44).w,
      ),
    );
  }
}

/// The card's backdrop: an olive glow behind the glyph and a faint, static
/// speckle of lime and white dots, so the card reads as "something sealed"
/// rather than an empty box. It is texture only and carries nothing of the
/// media.
class _SealedBackdrop extends StatelessWidget {
  const _SealedBackdrop();

  @override
  Widget build(BuildContext context) {
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0, -0.15),
          radius: 0.6,
          colors: [SealedMediaCard._glow, Color(0x002C3512)],
        ),
      ),
      // Its own layer: the speckle never repaints when the chat scrolls.
      child: RepaintBoundary(child: CustomPaint(painter: SpecklePainter())),
    );
  }
}

/// Paints a fixed scatter of tiny dots, the same on every paint.
///
/// A fixed seed keeps the pattern stable (no shimmer on rebuild), so it never
/// needs repainting. The dot count scales with the area, about one dot per
/// 90 square pixels, so a bigger card is not sparser.
class SpecklePainter extends CustomPainter {
  /// Creates the painter.
  const SpecklePainter();

  /// Seed for the dot positions; the same seed always paints the same dots.
  static const int _seed = 7;

  /// The four dot tints, faint lime and faint white, as in the mockup.
  static const List<Color> _tints = [
    Color(0x8CDCFC53),
    Color(0x59FFFFFF),
    Color(0x4DDCFC53),
    Color(0x33FFFFFF),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final random = Random(_seed);
    final paint = Paint();
    final count = (size.width * size.height / 90).round();
    for (var i = 0; i < count; i++) {
      paint.color = _tints[i % _tints.length];
      canvas.drawCircle(
        Offset(
          random.nextDouble() * size.width,
          random.nextDouble() * size.height,
        ),
        0.5 + random.nextDouble() * 0.4,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(SpecklePainter oldDelegate) => false;
}

/// Shrinks [child] a touch while a finger is down on it, so the sealed card
/// feels pressed like a real button.
///
/// It only listens to the raw pointer and never claims the gesture, so the
/// tap that opens the media (owned by the `InkWell` around the card) is
/// unaffected.
class _PressIn extends StatefulWidget {
  /// Creates the press-in wrapper around [child].
  const _PressIn({required this.child});

  /// The card to shrink while pressed.
  final Widget child;

  @override
  State<_PressIn> createState() => _PressInState();
}

/// Holds whether a finger is currently down on the card.
class _PressInState extends State<_PressIn> {
  bool _pressed = false;

  /// Records the finger going down ([pressed] true) or lifting.
  void _set(bool pressed) => setState(() => _pressed = pressed);

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _pressed ? 0.97 : 1,
        duration: const Duration(milliseconds: 110),
        child: widget.child,
      ),
    );
  }
}

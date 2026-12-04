import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../common_widget/avatar_circle.dart';
import '../../../../theme/app_theme.dart';
import '../../../../theme/reacti_scale.dart';
import 'chat_bubble_layout.dart';
import 'one_time_notice.dart';

/// The opaque card a recipient sees in place of sealed media, before the tap.
///
/// **It never shows the media.** No thumbnail, no blur, no glimpse: the owner
/// decided a sealed photo stays completely sealed until it is opened. The
/// card only says who sent it and how to open it: the sender's avatar and
/// name, the lime seal glyph, a lime "Tap to open" pill ("Tap to view once"
/// for one-time media, with its "1" marker), and a camera line saying who the
/// reaction will be shared with. It carries no "Sealed photo" title: a sealed
/// card is the whole point of the app and needs no caption (the words stay
/// in the screen-reader label only).
///
/// Pure drawing. The tap that opens the media (and drives `mark-viewed` and
/// the silent reaction recording) belongs to the `InkWell` around this card
/// in `ReceiverMessageWidget`, so changing the look cannot touch the flow.
class SealedMediaCard extends StatelessWidget {
  /// Creates the sealed card.
  ///
  /// [mediaKind] is the message's media kind (`image`, `video` or
  /// `reaction`), [oneTime] whether it opens once, [isGroup] whether it was
  /// sent to a group. [firstName], [lastName] and [avatar] describe the
  /// sender; [time] is the send time shown in the corner.
  const SealedMediaCard({
    super.key,
    required this.mediaKind,
    required this.oneTime,
    required this.isGroup,
    this.firstName,
    this.lastName,
    this.avatar,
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

  /// Whether it was sent to a group (the reaction goes to the group).
  final bool isGroup;

  /// Sender's first name; used in the header and the camera line.
  final String? firstName;

  /// Sender's last name, for the avatar initials.
  final String? lastName;

  /// Sender's avatar URL.
  final String? avatar;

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
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildHeader(),
                  SizedBox(height: 14.h),
                  const _SealGlyph(),
                  SizedBox(height: 14.h),
                  _buildOpenLabel(),
                  SizedBox(height: 14.h),
                  _buildReactionLine(),
                ],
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

  /// Who the viewer's reaction goes to, as the camera line says it.
  String get reactionLine {
    if (isGroup) return 'Your reaction will be shared with the group';
    final name = firstName?.trim() ?? '';
    return name.isEmpty
        ? 'Your reaction will be shared with the sender'
        : 'Your reaction will be shared with $name';
  }

  /// One spoken sentence for screen readers, since the visual parts are
  /// excluded from semantics as a single button.
  String get _semanticLabel {
    final from = (firstName?.trim() ?? '').isEmpty ? '' : ' from $firstName';
    final open = oneTime ? openOnceLabel : openLabel;
    return '$_title$from. $open. $reactionLine.';
  }

  /// Sender avatar and name on the left, send time on the right.
  Widget _buildHeader() {
    return Padding(
      padding: EdgeInsets.fromLTRB(10.w, 9.h, 10.w, 0),
      child: Row(
        children: [
          AvatarCircle(
            url: avatar,
            firstName: firstName,
            lastName: lastName,
            size: 22.w,
          ),
          SizedBox(width: 6.w),
          Expanded(
            child: Text(
              firstName ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.sp,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ),
          Text(time ?? '', style: TextStyle(fontSize: 11.sp, color: _muted)),
        ],
      ),
    );
  }

  /// The lime pill that says how to open it, as wide as its words (not the
  /// card), with the "1" marker in front for one-time media.
  Widget _buildOpenLabel() {
    final radius = BorderRadius.circular(ReactiRadius.pill);
    // A band of light crosses the pill once when the card appears, to draw
    // the eye to the one thing to do here. Once, not on a loop: an endless
    // animation would also keep every "wait until the screen is still" test
    // waiting forever.
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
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

  /// The strip along the bottom: a camera icon and who the reaction goes to.
  Widget _buildReactionLine() {
    return Container(
      width: double.infinity,
      color: Colors.black.withValues(alpha: 0.55),
      padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 9.h),
      child: Row(
        spacing: 7.w,
        children: [
          Icon(Icons.photo_camera_outlined, size: 16.sp, color: Colors.white),
          Expanded(
            child: Text(
              reactionLine,
              style: TextStyle(
                fontSize: 12.5.sp,
                fontWeight: FontWeight.w500,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The lime seal glyph: a smiling speech bubble on a lime disc with a faint
/// halo, drawn from the mockup's own SVG so no asset is added.
class _SealGlyph extends StatelessWidget {
  const _SealGlyph();

  /// The mockup's seal path, stroked black.
  static const String _svg =
      '<svg viewBox="0 0 24 24" fill="none" stroke="#000000" '
      'stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round">'
      '<path d="M4.5 7.5a3 3 0 0 1 3-3h8a3 3 0 0 1 3 3v5.5a3 3 0 0 1-3 3H10'
      'l-4 3.5v-3.7a3 3 0 0 1-1.5-2.6z"/>'
      '<path d="M9 10.5c1.6 1.8 4.4 1.8 6 0"/>'
      '<path d="M19.5 2.8l-.9 1.6M21.6 5.2l-1.7.5"/></svg>';

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 48.w,
      height: 48.w,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: SealedMediaCard._lime,
        boxShadow: [
          BoxShadow(
            color: SealedMediaCard._lime.withValues(alpha: 0.16),
            spreadRadius: 6,
          ),
        ],
      ),
      child: SvgPicture.string(_svg, width: 26.w, height: 26.w),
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

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import 'chat_bubble_layout.dart';
import 'media_meta_chip.dart';

/// A reaction in the chat, drawn as one media message: the face fills a
/// photo-shaped bubble and the time sits in its bottom corner, as WhatsApp
/// puts the time on a photo. What it answers is the quote above it, drawn
/// by the message like any reply (Achia, staging 1257: no picture inside
/// the face).
///
/// It is the same shape and corners as every other photo in the thread, so
/// the column of messages keeps one line. A tap opens it big ([onTap],
/// "Watch together" where it is offered); the small button in its top
/// corner opens the reaction alone, full screen ([onFullScreen]). Replay is
/// in the message's press-and-hold menu.
///
/// Both sides of a chat use it, so my own reaction looks like the one I get
/// back: a friend's sits on the left, mine ([outgoing]) on the right.
///
/// Pure layout. The message bubble passes in the [video] (its existing
/// player) and the callbacks; how
/// reactions are uploaded, received, watched or erased is not touched here.
class ReturnedReactionBubble extends StatelessWidget {
  /// Creates the reaction layout.
  ///
  /// [video] is the clip that fills the bubble and [meta] the small corner
  /// text (the time, or "Plays once"). [name] is the reactor's first name,
  /// for a screen reader, and put before [meta] when [nameInCorner] (a group,
  /// where the chat needs it said whose face this is). [onFullScreen] opens
  /// the reaction alone, full screen, from a small button in the top corner
  /// (null shows none). [onTap] runs on a tap anywhere else on the bubble;
  /// null lets taps reach the [video] itself (a one-time reaction's single
  /// play). [outgoing] marks my own reaction, laid out against the right
  /// edge. [trailing] is a small mark after [meta] (the sender's "watched"
  /// dot, or a spinner while it uploads).
  const ReturnedReactionBubble({
    super.key,
    required this.video,
    required this.meta,
    this.name,
    this.nameInCorner = false,
    this.onFullScreen,
    this.onTap,
    this.outgoing = false,
    this.trailing,
  });

  /// Widest the bubble gets, before `.w` scaling: a portrait photo's width
  /// in a one-to-one chat. Where the column is narrower (a cell of a
  /// group's reaction grid) the bubble fills it instead.
  static const double maxWidth = 200;

  /// Width over height: a portrait like the front camera's own picture.
  static const double aspectRatio = 3 / 4;

  /// The clip, filling the bubble.
  final Widget video;

  /// The small text in the bottom corner.
  final String meta;

  /// The reactor's first name.
  final String? name;

  /// Whether [name] is written before [meta] in the corner.
  final bool nameInCorner;

  /// Opens the reaction alone, full screen; null hides its button.
  final VoidCallback? onFullScreen;

  /// Runs on a tap on the bubble; null lets the tap reach [video].
  final VoidCallback? onTap;

  /// Whether this is my own reaction rather than one sent back to me.
  final bool outgoing;

  /// A small mark after [meta], if any.
  final Widget? trailing;

  /// What a screen reader calls it: "Your reaction", "Maya's reaction", or
  /// "Reaction" without a name.
  String get label {
    if (outgoing) return 'Your reaction';
    final n = name?.trim() ?? '';
    return n.isEmpty ? 'Reaction' : "$n's reaction";
  }

  /// The corner text: "Maya · 18:41" when [nameInCorner] and there is a
  /// name, the bare [meta] otherwise.
  String get cornerText {
    final n = nameInCorner ? name?.trim() ?? '' : '';
    return n.isEmpty ? meta : '$n · $meta';
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.min(maxWidth.w, constraints.maxWidth);
        return Semantics(
          container: true,
          label: label,
          button: onTap != null,
          onTap: onTap,
          child: ClipRRect(
            key: const Key('reaction-bubble'),
            borderRadius: chatBubbleRadius(outgoing: outgoing),
            child: SizedBox(
              width: width,
              height: width / aspectRatio,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  video,
                  // Above the player, so a tap opens the reaction big
                  // instead of pausing it in a small box.
                  if (onTap != null)
                    Positioned.fill(
                      child: GestureDetector(
                        key: const Key('reaction-open'),
                        behavior: HitTestBehavior.opaque,
                        onTap: onTap,
                      ),
                    ),
                  if (onFullScreen != null)
                    Positioned(
                      right: 2.w,
                      top: 2.w,
                      child: _FullScreenButton(onTap: onFullScreen!),
                    ),
                  Positioned(
                    right: 8.w,
                    bottom: 8.w,
                    child: MediaMetaChip(text: cornerText, trailing: trailing),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The small round button in a reaction's top corner that opens it alone,
/// full screen: white on the corner chip's see-through black, drawn small
/// but with a finger-sized tap area around it.
class _FullScreenButton extends StatelessWidget {
  const _FullScreenButton({required this.onTap});

  /// Opens the reaction full screen.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Full screen',
      // The icon's own label is left out, and the tap with it: say the tap
      // here so a screen reader can still open it.
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        key: const Key('reaction-full-screen'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.all(6.w),
          child: Container(
            padding: EdgeInsets.all(5.w),
            decoration: const BoxDecoration(
              color: MediaMetaChip.background,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.open_in_full_rounded,
              size: 15.w,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

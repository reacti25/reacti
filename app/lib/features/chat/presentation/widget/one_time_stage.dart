import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// The full-screen page one-time media opens on, pushed at the tap.
///
/// The screen answers the tap at once: this dark page fades in while the
/// server is still being asked to record the view, and [media] takes its
/// place the moment [revealed] turns true (the view is recorded). Until then
/// nothing of the media is built or drawn. There is no slide and no stop in
/// the chat on the way: both only added time before the media was seen, and
/// that time would have been filmed as part of the reaction.
///
/// The chat bubble that pushed it owns it: it flips [revealed] and removes
/// the page when the one viewing is over, or when the open failed.
Route<void> oneTimeStageRoute({
  required ValueListenable<bool> revealed,
  required WidgetBuilder media,
}) {
  return PageRouteBuilder<void>(
    transitionDuration: const Duration(milliseconds: 120),
    reverseTransitionDuration: const Duration(milliseconds: 150),
    pageBuilder:
        (context, _, _) => ValueListenableBuilder<bool>(
          valueListenable: revealed,
          builder:
              (context, shown, _) =>
                  shown ? media(context) : const _WaitingStage(),
        ),
    transitionsBuilder:
        (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
  );
}

/// The stage before the media may be shown: dark, with a way out and, if the
/// answer is slow, a spinner.
class _WaitingStage extends StatelessWidget {
  const _WaitingStage();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const Key('one-time-stage-waiting'),
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          const Center(child: LateSpinner()),
          SafeArea(
            child: Align(
              alignment: Alignment.topLeft,
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white, size: 28),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A white spinner that stays invisible for the first 400 ms.
///
/// A wait that short is not felt, and a spinner flashing through it reads as
/// a stutter; a longer one needs to say the app is working.
class LateSpinner extends StatelessWidget {
  /// Creates the spinner.
  const LateSpinner({super.key});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 600),
      // Nothing for 400 ms, then fades in over the last 200.
      curve: const Interval(2 / 3, 1),
      builder: (_, opacity, child) => Opacity(opacity: opacity, child: child),
      child: const CupertinoActivityIndicator(color: Colors.white),
    );
  }
}

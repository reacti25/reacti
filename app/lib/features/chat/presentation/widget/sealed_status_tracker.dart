import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../theme/app_theme.dart';

/// Where a sender's sealed photo or video stands, as far as the app knows.
enum SealStep {
  /// Sent, not opened yet.
  sealed,

  /// Opened by the recipient (in a group: by at least one member), no
  /// reaction back yet.
  opened,

  /// A reaction answering it is in the thread.
  reactionBack,
}

/// Picks the [SealStep] from what the message already carries.
///
/// [reacted] wins over [opened]: a reaction can only come back from someone
/// who opened the media, even when their read receipts hid the "opened"
/// signal. There is no "reaction coming" step: the app cannot know a
/// reaction is on its way until it lands.
SealStep sealStepFor({required bool opened, required bool reacted}) {
  if (reacted) return SealStep.reactionBack;
  return opened ? SealStep.opened : SealStep.sealed;
}

/// The small "Sealed, Opened, Reaction back" progress line under the sender's
/// own sealed media.
///
/// It reads as a path, not as one lamp out of three: every step the media
/// has already passed is filled in the accent colour with a tick, joined by
/// accent connectors, and the steps still ahead are hollow grey rings. So at
/// "Reaction back" all three are lit, and at "Sealed" only the first is. The
/// step the media is at right now is the bold one.
///
/// It reads the step only from data the chat already has (the opened flag
/// the read events keep live, and whether a reaction replying to the media
/// is in the thread), so it adds no new socket wiring.
class SealedStatusTracker extends StatelessWidget {
  /// Creates the tracker showing [step] as current.
  const SealedStatusTracker({super.key, required this.step});

  /// The step the media is at; it and every step before it are drawn as done.
  final SealStep step;

  /// The visible label of each step, in order.
  static const Map<SealStep, String> labels = {
    SealStep.sealed: 'Sealed',
    SealStep.opened: 'Opened',
    SealStep.reactionBack: 'Reaction back',
  };

  /// How long a dot or connector takes to fill when the step moves on while
  /// the sender is watching (the "opened" event arrives live).
  static const Duration fillDuration = Duration(milliseconds: 250);

  @override
  Widget build(BuildContext context) {
    const steps = SealStep.values;
    return Semantics(
      label: 'Status: ${labels[step]}',
      excludeSemantics: true,
      // A Wrap, not a Row: with large accessibility text the three steps
      // drop to a second line instead of overflowing the bubble.
      child: Wrap(
        key: const Key('seal-tracker'),
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 5.w,
        runSpacing: 2.h,
        children: [
          for (final s in steps) ...[
            if (s.index > 0) _connector(context, done: s.index <= step.index),
            _StepLabel(
              label: labels[s]!,
              done: s.index <= step.index,
              current: s == step,
            ),
          ],
        ],
      ),
    );
  }

  /// The short line leading into a step: accent once that step is [done].
  Widget _connector(BuildContext context, {required bool done}) =>
      AnimatedContainer(
        duration: fillDuration,
        width: 12.w,
        height: 1.5,
        // outline, not hairline: on the light chat background a hairline
        // connector all but disappears.
        color: done ? context.reacti.brandAccent : context.reacti.outline,
      );
}

/// One step of [SealedStatusTracker]: a dot and its label.
///
/// A [done] step is an accent disc with a tick and an accent label; a step
/// still ahead is a hollow grey ring with a grey label. [current] only adds
/// the bold weight, so the eye lands on where the media is now.
class _StepLabel extends StatelessWidget {
  const _StepLabel({
    required this.label,
    required this.done,
    required this.current,
  });

  /// The step's text.
  final String label;

  /// Whether the media has reached (or passed) this step.
  final bool done;

  /// Whether this is the step the media is at.
  final bool current;

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    // brandAccent is lime in dark and a dark olive in light, so a done step
    // stands out on either chat background.
    final accent = reacti.brandAccent;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4.w,
      children: [
        AnimatedContainer(
          key: current ? const Key('seal-tracker-current') : null,
          duration: SealedStatusTracker.fillDuration,
          width: 12.w,
          height: 12.w,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: done ? accent : Colors.transparent,
            border: Border.all(
              color: done ? accent : reacti.textTertiary,
              width: 1.5,
            ),
          ),
          // The tick is the canvas colour, so it reads as cut out of the
          // disc: black on lime in dark, off-white on olive in light.
          child:
              done ? Icon(Icons.check, size: 8.w, color: reacti.canvas) : null,
        ),
        Text(
          label,
          style: TextStyle(
            fontSize: 11.sp,
            fontWeight: current ? FontWeight.w600 : FontWeight.w400,
            color: done ? accent : reacti.textSecondary,
          ),
        ),
      ],
    );
  }
}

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

/// The small "Sealed · Opened · Reaction back" line under the sender's own
/// sealed media.
///
/// The current [step] gets a lime dot and full-strength label; the other
/// steps stay grey, joined by short connectors. It reads the step only from
/// data the chat already has (the opened flag the read events keep live, and
/// whether a reaction replying to the media is in the thread), so it adds no
/// new socket wiring.
class SealedStatusTracker extends StatelessWidget {
  /// Creates the tracker showing [step] as current.
  const SealedStatusTracker({super.key, required this.step});

  /// The step shown as current.
  final SealStep step;

  /// The visible label of each step, in order.
  static const Map<SealStep, String> labels = {
    SealStep.sealed: 'Sealed',
    SealStep.opened: 'Opened',
    SealStep.reactionBack: 'Reaction back',
  };

  @override
  Widget build(BuildContext context) {
    final steps = SealStep.values;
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
          for (var i = 0; i < steps.length; i++) ...[
            if (i > 0) _connector(context),
            _StepLabel(label: labels[steps[i]]!, current: steps[i] == step),
          ],
        ],
      ),
    );
  }

  /// The short line between two steps.
  Widget _connector(BuildContext context) =>
      Container(width: 10.w, height: 1.5, color: context.reacti.hairline);
}

/// One step of [SealedStatusTracker]: a dot and its label, lime when
/// [current], grey otherwise.
class _StepLabel extends StatelessWidget {
  const _StepLabel({required this.label, required this.current});

  /// The step's text.
  final String label;

  /// Whether this is the step the media is at.
  final bool current;

  @override
  Widget build(BuildContext context) {
    // brandAccent is lime in dark and a dark olive in light, so the current
    // step stands out on either chat background.
    final color =
        current ? context.reacti.brandAccent : context.reacti.textTertiary;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4.w,
      children: [
        Container(
          key: current ? const Key('seal-tracker-current') : null,
          width: 7.w,
          height: 7.w,
          decoration: BoxDecoration(shape: BoxShape.circle, color: color),
        ),
        Text(
          label,
          style: TextStyle(
            fontSize: 11.sp,
            fontWeight: current ? FontWeight.w600 : FontWeight.w400,
            color: current ? color : context.reacti.textSecondary,
          ),
        ),
      ],
    );
  }
}

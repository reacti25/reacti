import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../theme/app_theme.dart';
import '../../../../theme/reacti_scale.dart';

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

/// The step and word for a sealed photo sent to a group.
///
/// A group is not "Reaction back" when the first member answers: it stays at
/// Opened and counts ("1 of 2 reactions back") until every other member has
/// reacted, then reads "All reactions back". [others] is how many members
/// besides the sender, 0 while the group details have not loaded; then the
/// count shows alone ("1 reaction back"). [label] is null when the plain
/// step word fits.
({SealStep step, String? label}) groupSealStatus({
  required bool opened,
  required int reacted,
  required int others,
}) {
  if (reacted == 0) {
    return (step: sealStepFor(opened: opened, reacted: false), label: null);
  }
  if (others > 0 && reacted >= others) {
    return (step: SealStep.reactionBack, label: 'All reactions back');
  }
  // "1 of 2 reactions back", but "1 reaction back" when it stands alone.
  final back = others == 0 && reacted == 1 ? 'reaction back' : 'reactions back';
  return (
    step: SealStep.opened,
    label: others > 0 ? '$reacted of $others $back' : '$reacted $back',
  );
}

/// The tiny status mark under the sender's own sealed media: three short
/// bars and one word.
///
/// The bars are the path (sealed, opened, reaction back): one is filled in
/// the accent colour for every step the media has reached, the rest stay
/// grey. The single word names the step it is at now, so the whole thing is
/// about as wide as a timestamp: "Sealed" with one bar, "Opened" with two,
/// "Reaction back" with all three and the word in the accent colour.
///
/// It reads the step only from data the chat already has (the opened flag
/// the read events keep live, and whether a reaction replying to the media
/// is in the thread), so it adds no new socket wiring.
class SealedStatusTracker extends StatelessWidget {
  /// Creates the tracker showing [step] as current.
  const SealedStatusTracker({super.key, required this.step, this.label});

  /// The step the media is at; its bar and every bar before it are filled.
  final SealStep step;

  /// The word to show instead of the step's own, e.g. a group's
  /// "1 of 2 reactions back" ([groupSealStatus]).
  final String? label;

  /// The word shown for each step.
  static const Map<SealStep, String> labels = {
    SealStep.sealed: 'Sealed',
    SealStep.opened: 'Opened',
    SealStep.reactionBack: 'Reaction back',
  };

  /// How long a bar takes to fill when the step moves on while the sender is
  /// watching (the "opened" event arrives live).
  static const Duration fillDuration = Duration(milliseconds: 250);

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    // brandAccent is lime in dark and a dark olive in light, so a filled bar
    // stands out on either chat background.
    final accent = reacti.brandAccent;
    final finished = step == SealStep.reactionBack;
    return Semantics(
      label: 'Status: ${label ?? labels[step]}',
      excludeSemantics: true,
      child: Row(
        key: const Key('seal-tracker'),
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final s in SealStep.values)
            AnimatedContainer(
              key: Key('seal-tracker-bar-${s.name}'),
              duration: fillDuration,
              width: 11.w,
              height: 3,
              margin: EdgeInsetsDirectional.only(end: 3.w),
              decoration: BoxDecoration(
                color: s.index <= step.index ? accent : reacti.outline,
                borderRadius: BorderRadius.circular(ReactiRadius.pill),
              ),
            ),
          SizedBox(width: 3.w),
          // Flexible: with large accessibility text the word wraps instead
          // of pushing the bars off the bubble.
          Flexible(
            // When the step moves on while the sender is watching (it was
            // opened, the reaction came back) the new word pops in, so the
            // moment is noticed without anything larger on screen.
            child: AnimatedSwitcher(
              duration: fillDuration,
              transitionBuilder:
                  (child, animation) => FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(
                      scale: Tween<double>(
                        begin: 0.8,
                        end: 1,
                      ).animate(animation),
                      alignment: Alignment.centerLeft,
                      child: child,
                    ),
                  ),
              child: KeyedSubtree(
                key: ValueKey(label ?? step),
                child: Text(
                  label ?? labels[step]!,
                  key: const Key('seal-tracker-current'),
                  style: TextStyle(
                    fontSize: 11.sp,
                    fontWeight: finished ? FontWeight.w600 : FontWeight.w500,
                    color: finished ? accent : reacti.textSecondary,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

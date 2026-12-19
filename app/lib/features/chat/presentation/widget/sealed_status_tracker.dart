import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../theme/app_theme.dart';
import 'media_meta_chip.dart';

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

/// Where the sender's own sealed photo or video stands, written in the
/// media's bottom corner beside its time: "18:41 · Sealed", then "Opened",
/// then "Reaction back" in the brand lime.
///
/// It used to be a row of three bars and a word under the media; in the
/// corner it is part of the picture, the way WhatsApp puts the time and
/// ticks on a photo, and the chat keeps one object per message.
///
/// It reads the step only from data the chat already has (the opened flag
/// the read events keep live, and whether a reaction replying to the media
/// is in the thread), so it adds no new socket wiring.
class SealedStatusTracker extends StatelessWidget {
  /// Creates the corner mark showing [step], after [time] when given.
  const SealedStatusTracker({
    super.key,
    required this.step,
    this.label,
    this.time,
  });

  /// The step the media is at.
  final SealStep step;

  /// The word to show instead of the step's own, e.g. a group's
  /// "1 of 2 reactions back" ([groupSealStatus]).
  final String? label;

  /// The send time shown before the word; null or empty leaves it out (a
  /// captioned photo, whose caption bubble already shows the time).
  final String? time;

  /// The word shown for each step.
  static const Map<SealStep, String> labels = {
    SealStep.sealed: 'Sealed',
    SealStep.opened: 'Opened',
    SealStep.reactionBack: 'Reaction back',
  };

  /// How long the new word takes to pop in when the step moves on while the
  /// sender is watching (the "opened" event arrives live).
  static const Duration fillDuration = Duration(milliseconds: 250);

  @override
  Widget build(BuildContext context) {
    final word = label ?? labels[step]!;
    final finished = step == SealStep.reactionBack;
    final t = time?.trim() ?? '';
    return Semantics(
      label: 'Status: $word',
      excludeSemantics: true,
      child: MediaMetaChip(
        key: const Key('seal-tracker'),
        text: t.isEmpty ? '' : '$t ·',
        // When the step moves on while the sender is watching (it was
        // opened, the reaction came back) the new word pops in, so the
        // moment is noticed without anything larger on screen.
        trailing: Flexible(
          child: AnimatedSwitcher(
            duration: fillDuration,
            transitionBuilder:
                (child, animation) => FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(
                    scale: Tween<double>(begin: 0.8, end: 1).animate(animation),
                    alignment: Alignment.centerLeft,
                    child: child,
                  ),
                ),
            child: KeyedSubtree(
              key: ValueKey(word),
              child: Text(
                word,
                key: const Key('seal-tracker-current'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.sp,
                  height: 1.3,
                  fontWeight: finished ? FontWeight.w700 : FontWeight.w500,
                  // The brand lime reads on the chip's black in both modes.
                  color: finished ? context.reacti.brandFill : Colors.white,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

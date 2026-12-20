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

/// Where the sender's own sealed photo or video stands, as a quiet line
/// under it: "Sealed", then "Opened", then "Reaction back" beside a lime
/// tick, the way iMessage writes "Delivered" and "Read" under a message.
///
/// It used to share the media's corner chip with the time ("18:41 ·
/// Reaction back"). On a narrow portrait photo that chip was wider than the
/// photo and its start, the time, was cut off (Achia, staging 1255). Now the
/// corner keeps only the time, as on every other photo, and the word has the
/// whole width of the bubble under it.
///
/// It reads the step only from data the chat already has (the opened flag
/// the read events keep live, and whether a reaction replying to the media
/// is in the thread), so it adds no new socket wiring.
class SealedStatusTracker extends StatelessWidget {
  /// Creates the status line showing [step], or [label] in its place.
  const SealedStatusTracker({super.key, required this.step, this.label});

  /// The step the media is at.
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

  /// How long the new word takes to pop in when the step moves on while the
  /// sender is watching (the "opened" event arrives live).
  static const Duration fillDuration = Duration(milliseconds: 250);

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    final word = label ?? labels[step]!;
    final finished = step == SealStep.reactionBack;
    return Semantics(
      label: 'Status: $word',
      excludeSemantics: true,
      // When the step moves on while the sender is watching (it was opened,
      // the reaction came back) the new line pops in, so the moment is
      // noticed without anything larger on screen.
      child: AnimatedSwitcher(
        key: const Key('seal-tracker'),
        duration: fillDuration,
        transitionBuilder:
            (child, animation) => FadeTransition(
              opacity: animation,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.8, end: 1).animate(animation),
                alignment: Alignment.centerRight,
                child: child,
              ),
            ),
        child: Row(
          key: ValueKey(word),
          mainAxisSize: MainAxisSize.min,
          spacing: 4.w,
          children: [
            _mark(reacti),
            Flexible(
              child: Text(
                word,
                key: const Key('seal-tracker-current'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.sp,
                  height: 1.3,
                  fontWeight: finished ? FontWeight.w600 : FontWeight.w400,
                  color: finished ? reacti.textPrimary : reacti.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The small mark before the word: a grey lock while sealed, a grey eye
  /// once opened, and a lime disc with a black tick when the reaction is
  /// back. Lime is a fill here, never thin lime lines, so it reads on white.
  Widget _mark(ReactiColors reacti) {
    if (step != SealStep.reactionBack) {
      return Icon(
        step == SealStep.sealed
            ? Icons.lock_outline_rounded
            : Icons.visibility_outlined,
        size: 13.r,
        color: reacti.textSecondary,
      );
    }
    return Container(
      width: 14.r,
      height: 14.r,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: reacti.brandFill,
      ),
      child: Icon(Icons.check_rounded, size: 10.r, color: reacti.onBrandFill),
    );
  }
}

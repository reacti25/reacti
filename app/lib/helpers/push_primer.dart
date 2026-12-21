import 'package:flutter/material.dart';

import '../analytics/activation_funnel.dart';
import '../analytics/analytics_locator.dart';
import '../analytics/events.dart';
import '../constants/app_constants.dart';
import 'di.dart';
import 'navigation_service.dart';
import 'notification_services.dart';

/// Notifications are asked after the first send, when they mean something,
/// not at launch (plan phase 3, #7). [kKeyPushPrimerDue] is set on a fresh
/// install; people who had the app before were asked long ago.
///
/// "Not now" is respected: no system question at launch, one more offer
/// after a send at least [snooze] later, then never again (the
/// Notifications settings page still says how to turn them on).
class PushPrimer {
  PushPrimer._();

  /// How long "Not now" waits before the one last offer.
  static const snooze = Duration(days: 3);

  /// True while the question is on screen, so a second send cannot stack
  /// a second copy of it.
  static bool _open = false;

  /// Marks a fresh install (signed out, never decided): ask later, not now.
  /// Returns whether the launch should skip the system question.
  static bool deferOnFreshInstall() {
    if (appData.read(kKeyIsLoggedIn) != true &&
        appData.read(kKeyPushPrimerDue) == null) {
      appData.write(kKeyPushPrimerDue, true);
    }
    return appData.read(kKeyPushPrimerDue) == true ||
        appData.read(kKeyPushPrimerNotNowAt) != null;
  }

  /// After a send went through: "Want to know when their reaction is
  /// back?", then the system question if they want it.
  static Future<void> afterSend() async {
    // A cosmetic question must never break a send.
    try {
      await _offer();
    } catch (_) {}
  }

  /// Whether the question is due now: not answered, and not snoozed.
  static bool _due() {
    if (_open || appData.read(kKeyPushPrimerDue) != true) return false;
    final notNowAt = appData.read(kKeyPushPrimerNotNowAt);
    return notNowAt is! int ||
        DateTime.now().millisecondsSinceEpoch - notNowAt >=
            snooze.inMilliseconds;
  }

  static Future<void> _offer() async {
    if (!_due()) return;
    final context = NavigationService.navigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    final lastChance = appData.read(kKeyPushPrimerNotNowAt) != null;
    _open = true;
    final bool? yes;
    try {
      yes = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => const _PrimerDialog(),
      );
    } finally {
      _open = false;
    }
    _track(yes == true);
    if (yes == true || lastChance) {
      await appData.write(kKeyPushPrimerDue, false);
    } else {
      await appData.write(
        kKeyPushPrimerNotNowAt,
        DateTime.now().millisecondsSinceEpoch,
      );
    }
    if (yes == true) await NotificationService().askPushPermission();
  }

  static void _track(bool yes) {
    try {
      final elapsed = ActivationFunnel.msSinceFirstLaunch();
      analytics.track(Events.pushPrimerAnswered, {
        Props.decision: yes ? 'yes' : 'not_now',
        if (elapsed != null) Props.msSinceFirstLaunch: elapsed,
      });
    } catch (_) {}
  }
}

/// The question itself: "Not now" pops false, "Turn on" pops true.
class _PrimerDialog extends StatelessWidget {
  const _PrimerDialog();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Want to know when their reaction is back?'),
      content: const Text('Turn on notifications and Reacti tells you.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Not now'),
        ),
        TextButton(
          key: const Key('push-primer-yes'),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Turn on'),
        ),
      ],
    );
  }
}

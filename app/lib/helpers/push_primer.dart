import 'package:flutter/material.dart';

import '../constants/app_constants.dart';
import 'di.dart';
import 'navigation_service.dart';
import 'notification_services.dart';

/// Notifications are asked after the first send, when they mean something,
/// not at launch (plan phase 3, #7). [kKeyPushPrimerDue] is set on a fresh
/// install; people who had the app before were asked long ago.
class PushPrimer {
  PushPrimer._();

  /// Marks a fresh install (signed out, never decided): ask later, not now.
  /// Returns whether the launch should skip the system question.
  static bool deferOnFreshInstall() {
    if (appData.read(kKeyIsLoggedIn) != true &&
        appData.read(kKeyPushPrimerDue) == null) {
      appData.write(kKeyPushPrimerDue, true);
    }
    return appData.read(kKeyPushPrimerDue) == true;
  }

  /// After a send went through: once, "Want to know when their reaction is
  /// back?", then the system question if they want it.
  static Future<void> afterSend() async {
    // A cosmetic question must never break a send.
    try {
      await _offer();
    } catch (_) {}
  }

  static Future<void> _offer() async {
    if (appData.read(kKeyPushPrimerDue) != true) return;
    final context = NavigationService.navigatorKey.currentContext;
    if (context == null) return;
    await appData.write(kKeyPushPrimerDue, false);
    if (!context.mounted) return;
    final yes = await showDialog<bool>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: const Text('Want to know when their reaction is back?'),
            content: const Text('Turn on notifications and Reacti tells you.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Not now'),
              ),
              TextButton(
                key: const Key('push-primer-yes'),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('Turn on'),
              ),
            ],
          ),
    );
    if (yes == true) await NotificationService().askPushPermission();
  }
}

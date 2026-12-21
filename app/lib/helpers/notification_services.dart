import 'dart:convert';
import 'dart:developer';
import 'dart:io';

import 'package:reacti_app/analytics/analytics_locator.dart';
import 'package:reacti_app/analytics/events.dart';
import 'package:reacti_app/analytics/permission_analytics.dart';
import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/helpers/di.dart';
import 'package:reacti_app/helpers/navigation_service.dart';
import 'package:reacti_app/helpers/push_primer.dart';
import 'package:reacti_app/features/navigation/presentation/navigation_screen.dart';
import 'package:reacti_app/helpers/all_routes.dart';
import 'package:reacti_app/helpers/notification_route.dart';
import 'package:reacti_app/networks/api_access.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Firebase background message handler for FCM pushes received while the app
/// is terminated or backgrounded.
///
/// Annotated with `@pragma('vm:entry-point')` because it must survive tree
/// shaking — Firebase invokes it in a separate isolate. Currently it only
/// notes that a [message] arrived; its content (sender name, text) is never
/// logged.
@pragma('vm:entry-point')
Future<void> handleBackgroundMessage(RemoteMessage message) async {
  log('Background message received');
}

/// Persists a refreshed FCM [token] and re-registers it with the backend.
///
/// FCM rotates a device's token periodically (and on reinstall/restore). Without
/// this, the app only ever posted the token it had at login, so after a rotation
/// the backend kept pushing to a dead token and notifications silently stopped
/// until the next re-login. Called from the [FirebaseMessaging.onTokenRefresh]
/// stream so a rotation re-registers immediately.
///
/// No-op registration when logged out or when no device id is stored — there is
/// nothing to register the token against, and hitting the authed endpoint while
/// logged out would just 401. The token is always cached locally regardless.
Future<void> saveAndRegisterFcmToken(String token) async {
  appData.write(kKeyFCMToken, token);
  final deviceId = appData.read(kKeyDeviceID);
  final loggedIn = appData.read(kKeyIsLoggedIn) == true;
  if (deviceId != null && loggedIn) {
    await addTokenRx.addToken(deviceId: deviceId, token: token);
  }
}

/// The Android notification channel for a push of no listed kind, and the
/// one an older server names.
///
/// Shared by three places that must agree: the channel this app creates, the
/// `default_notification_channel_id` in AndroidManifest.xml (Android falls
/// back to it for a channel this phone does not have yet), and the backend's
/// `Helper::buildPushMessage`. Pinned by
/// test/helpers/android_push_config_test.dart.
const kAndroidPushChannelId = 'high_importance_channel';

/// One Android channel per push kind (the server's `data.kind`), so each can
/// be turned down on its own in the phone's settings. The id is the kind;
/// the server names the same channel.
const kAndroidKindChannels = {
  'messages': 'Messages',
  'groups': 'Group messages',
  'reactions': 'Reactions',
  'friend_requests': 'Friends',
};

/// The channel a push [data] payload belongs on.
String androidChannelOf(Map<String, dynamic> data) {
  final kind = data['kind'];
  return kAndroidKindChannels.containsKey(kind) ? kind : kAndroidPushChannelId;
}

/// Status-bar icon for Android notifications: a white silhouette, because
/// Android draws the status-bar icon from its alpha channel only.
const kAndroidPushIcon = '@drawable/ic_notification';

/// Singleton service that wires up Firebase Cloud Messaging and local
/// notifications for the app.
///
/// Centralises push-permission requests, FCM token retrieval, foreground
/// message handling, and Android notification-channel setup so the rest of
/// the app does not deal with these plugins directly.
class NotificationService {
  /// The single shared instance returned by the [NotificationService] factory.
  // 1. THIS PREVENTS DUPLICATE INSTANCES
  static final NotificationService _instance = NotificationService._internal();

  /// Returns the shared [NotificationService] singleton.
  factory NotificationService() => _instance;

  /// Private constructor enforcing the singleton pattern.
  NotificationService._internal();

  /// Firebase Cloud Messaging plugin handle.
  final _firebaseMessaging = FirebaseMessaging.instance;

  /// Local-notifications plugin used to surface FCM payloads on Android.
  final _localNotification = FlutterLocalNotificationsPlugin();

  /// Guards against re-running [initNotification] and registering duplicate
  /// message listeners.
  // 2. THIS PREVENTS DUPLICATE LISTENERS
  bool _isInitialized = false;

  /// The Android channels: one per kind, then the fallback. All heads-up.
  final _androidChannels = [
    for (final e in kAndroidKindChannels.entries)
      AndroidNotificationChannel(e.key, e.value, importance: Importance.max),
    const AndroidNotificationChannel(
      kAndroidPushChannelId,
      'Other',
      importance: Importance.max,
    ),
  ];

  /// Opens the conversation a tapped notification points at.
  ///
  /// Called for taps from foreground, background, and terminated (cold-start)
  /// states. Decodes the FCM `data` payload via [decodeNotificationRoute] and
  /// navigates to the matching chat; a `null` [message] (no notification
  /// launched the app) or an unrecognised payload just opens the app normally.
  void handleMessage(RemoteMessage? message) {
    if (message == null) return;
    trackPushOpened(message.data);
    final target = decodeNotificationRoute(
      Map<String, dynamic>.from(message.data),
    );
    if (target == null) return;
    if (target.route == Routes.navigationScreen) {
      // A friends push: back to the home tabs, on the right one.
      NavigationService.navigatorKey.currentState?.popUntil((r) => r.isFirst);
      NavigationScreen.goToTab?.call(target.args['tab'] as int);
      return;
    }
    NavigationService.openChat(target.route, target.args);
  }

  /// Initialises the local-notifications plugin and Android channel.
  ///
  /// Configures iOS/Android init settings and a tap callback that decodes the
  /// JSON payload back into a [RemoteMessage] for [handleMessage]. The
  /// channels are created on Android only.
  Future<void> initLocalNotification() async {
    // No questions here: initialising would otherwise show the iOS
    // notifications prompt at launch, before PushPrimer's moment.
    const ios = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    const android = AndroidInitializationSettings(kAndroidPushIcon);
    const settings = InitializationSettings(android: android, iOS: ios);

    await _localNotification.initialize(
      settings: settings,
      onDidReceiveNotificationResponse: (payload) {
        if (payload.payload != null) {
          final data = jsonDecode(payload.payload!);
          handleMessage(RemoteMessage(data: Map<String, dynamic>.from(data)));
        }
      },
    );

    if (Platform.isAndroid) {
      final platform =
          _localNotification
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >();
      for (final channel in _androidChannels) {
        await platform?.createNotificationChannel(channel);
      }
    }
  }

  /// Registers FCM message listeners for every app lifecycle state.
  ///
  /// Wires up initial-message, opened-app, background, and foreground
  /// handlers. For foreground messages a local notification is shown on
  /// Android only, since iOS already presents its own banner.
  Future<void> initPushNotification() async {
    // When the app is in the FOREGROUND, don't let the OS play the push sound:
    // the in-app "message received" tone (receive.wav, played from the chat's
    // realtime handler) is the single sound in that case. Otherwise a message
    // arriving while you're in the app made two sounds at once — the OS push
    // and the in-app tone. Background/terminated pushes are unaffected (these
    // options only apply in the foreground) and still play their alert sound.
    await _firebaseMessaging.setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: false,
    );

    _firebaseMessaging.getInitialMessage().then(handleMessage);
    FirebaseMessaging.onMessageOpenedApp.listen(handleMessage);
    FirebaseMessaging.onBackgroundMessage(handleBackgroundMessage);

    // Re-register the FCM token whenever it rotates, so push never silently
    // dies between logins (the token is otherwise only posted at login).
    _firebaseMessaging.onTokenRefresh.listen(saveAndRegisterFcmToken);

    FirebaseMessaging.onMessage.listen((message) {
      final notification = message.notification;
      if (notification == null) return;
      // Reading that chat already: the message is on screen.
      if (isForOpenChat(message.data)) return;

      // 3. THIS PREVENTS DUPLICATES ON iOS
      // Only show local notification on Android. iOS shows its own.
      if (Platform.isAndroid) {
        final channel = androidChannelOf(message.data);
        final chat = chatKeyOf(message.data);
        _localNotification.show(
          // As FCM draws it: tagged by chat with id 0, so a chat's newest
          // message replaces its last and opening the chat clears it.
          id: chat == null ? notification.hashCode : 0,
          title: notification.title,
          body: notification.body,
          notificationDetails: NotificationDetails(
            android: AndroidNotificationDetails(
              channel,
              kAndroidKindChannels[channel] ?? 'Other',
              tag: chat,
              icon: kAndroidPushIcon,
              // Foreground only (this handler runs when the app is open), so keep
              // it silent — the in-app receive tone is the single sound. The
              // background handler shows the OS notification with its sound.
              silent: true,
            ),
          ),
          payload: jsonEncode(message.data),
        );
      }
    });
  }

  /// The system notifications question (a no-op once decided).
  Future<void> askPushPermission() async {
    try {
      final settings = await _firebaseMessaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      // Push is the path that brings someone back, so a refusal here explains
      // a retention drop that would otherwise look like disinterest.
      trackPermissionResult(
        Permissions.notifications,
        _pushResultOf(settings.authorizationStatus),
      );
    } catch (e) {
      log("Notification permission error: $e");
    }
  }

  /// Bootstraps the entire notification stack; safe to call repeatedly.
  ///
  /// Asks for push permission, sets up the local-notification channel and the
  /// push listeners, then fetches the FCM token (waiting for the APNS token
  /// first on iOS) and persists it to [appData]. The [_isInitialized] guard
  /// makes repeat calls no-ops; each stage catches and logs its own failure.
  ///
  /// The token comes **last**, in its own try: fetching it fails for reasons
  /// outside the app (no network on first launch, Google Play services
  /// refusing, as on the CI emulator with AUTHENTICATION_FAILED). It used to
  /// come first in one shared try, so a token failure silently skipped the
  /// channel, tap-to-open, foreground display and the [onTokenRefresh]
  /// listener for the whole session, and a token that arrived later was never
  /// registered. Caught by the Android device checks (plan Step 6).
  Future<void> initNotification() async {
    // 4. STOP IF ALREADY RUNNING
    if (_isInitialized) return;

    // A fresh install is asked after its first send instead ([PushPrimer]).
    if (!PushPrimer.deferOnFreshInstall()) await askPushPermission();

    try {
      await initLocalNotification();
      await initPushNotification();
      _isInitialized = true; // Mark as done: listeners must not register twice
    } catch (e) {
      log("Notification setup error: $e");
    }

    try {
      final fcmToken = await _fetchFcmToken();
      if (fcmToken != null) appData.write(kKeyFCMToken, fcmToken);
    } catch (e) {
      // Not fatal: onTokenRefresh (registered above) delivers and registers
      // the token whenever Firebase does issue one.
      log("FCM token error: $e");
    }
  }

  /// Registers this phone's push token with the server, for the account
  /// just signed in. Called from the home screen after every sign-in.
  ///
  /// Signing out forgets the cached token, and [initNotification] runs only
  /// once per launch, so without the fetch here a sign-out and sign-in got
  /// no pushes until the app was restarted.
  Future<void> registerToken() async {
    try {
      final token = appData.read(kKeyFCMToken) ?? await _fetchFcmToken();
      if (token != null) await saveAndRegisterFcmToken(token);
    } catch (e) {
      log("FCM token error: $e");
    }
  }

  /// The device's FCM token, or null when none is available yet.
  ///
  /// iOS must have an APNS token before an FCM token can be issued. On a
  /// FRESH install that registration can take several seconds, so poll for
  /// it (up to ~15s) instead of a single 1s wait that gives up too early: the
  /// old behaviour left new installs with no APNS token, so they never got an
  /// FCM token, never registered for push, and never received a notification.
  Future<String?> _fetchFcmToken() async {
    if (!Platform.isIOS) return _firebaseMessaging.getToken();
    String? apnsToken;
    for (var attempt = 0; attempt < 15; attempt++) {
      apnsToken = await _firebaseMessaging.getAPNSToken();
      if (apnsToken != null) break;
      await Future.delayed(const Duration(seconds: 1));
    }
    return apnsToken == null ? null : _firebaseMessaging.getToken();
  }
}

/// The iPhone side of [setOpenChat] (AppDelegate.swift).
const _nativeNotifications = MethodChannel('reacti/notifications');

/// Marks [key] (as [chatKeyOf] spells it) as the chat on screen, or none.
///
/// Opening a chat also clears its notifications, so a read chat leaves
/// nothing in the tray. On iPhone the native side also holds back banners
/// for it: iOS decides a foreground banner before Dart sees the push.
Future<void> setOpenChat(String? key) async {
  openChatKey = key;
  try {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      await _nativeNotifications.invokeMethod('openChat', key);
    } else if (key != null && defaultTargetPlatform == TargetPlatform.android) {
      // FCM posts a tagged push with id 0, and so does the foreground path.
      await FlutterLocalNotificationsPlugin().cancel(id: 0, tag: key);
    }
  } catch (e) {
    // Tidying the tray must never stop a chat from opening.
    log('setOpenChat failed: $e');
  }
}

/// Whether a push [data] payload is about the chat on screen right now.
bool isForOpenChat(Map<String, dynamic> data) {
  final key = chatKeyOf(data);
  return key != null && key == openChatKey;
}

/// Reports a tapped push, with the kind the server sent (`unknown` from an
/// older server). Never the sender or the text.
void trackPushOpened(Map<String, dynamic> data) {
  try {
    analytics.track(Events.pushOpened, {
      Props.pushKind: data['kind']?.toString() ?? 'unknown',
    });
  } catch (_) {
    // Measuring must never stop the tap from opening the chat.
  }
}

/// Maps Firebase's [AuthorizationStatus] to the analytics `result` enum.
///
/// Firebase reports push permission with its own enum rather than
/// `permission_handler`'s, so the mapping lives here next to its only caller.
/// `provisional` is iOS's quiet-delivery grant and stays distinct from a full
/// `granted`: notifications arrive, but silently, which is a different outcome.
String _pushResultOf(AuthorizationStatus status) {
  switch (status) {
    case AuthorizationStatus.authorized:
      return 'granted';
    case AuthorizationStatus.provisional:
      return 'provisional';
    case AuthorizationStatus.denied:
      return 'denied';
    case AuthorizationStatus.notDetermined:
      return 'not_determined';
  }
}

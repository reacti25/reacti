import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/constants/text_font_style.dart';
import 'package:reacti_app/helpers/di.dart';
import 'package:reacti_app/helpers/feedback_service.dart';

import '../../../networks/dio/dio.dart';
import '../../../networks/endpoints.dart';

/// Loads the Notifications page switches from the server, or null.
Future<Map<String, bool>?> fetchNotificationPrefs() async {
  try {
    final data = (await getHttp(EndPoints.notificationSettings())).data['data'];
    return {for (final e in (data as Map).entries) '${e.key}': e.value == true};
  } catch (_) {
    return null;
  }
}

/// Saves [changes] (any of the switches); returns whether it saved.
Future<bool> saveNotificationPrefs(Map<String, bool> changes) async {
  try {
    final res = await putHttp(EndPoints.notificationSettings(), changes);
    return res.statusCode == 200;
  } catch (_) {
    return false;
  }
}

/// WhatsApp's Notifications page: Messages, Groups, Reaction notifications,
/// Friend requests, Show preview, In-app sounds and vibration, and Reset.
///
/// The first five live on the server (they decide which pushes it sends);
/// in-app sounds are this phone's own. Banner sounds and styles stay in the
/// phone's Settings, where iPhone and Android keep them.
class NotificationSettingsScreen extends StatefulWidget {
  /// [load] and [save] are injectable for tests.
  const NotificationSettingsScreen({super.key, this.load, this.save});

  /// Loads the switches; defaults to [fetchNotificationPrefs].
  final Future<Map<String, bool>?> Function()? load;

  /// Saves changed switches; defaults to [saveNotificationPrefs].
  final Future<bool> Function(Map<String, bool> changes)? save;

  @override
  State<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends State<NotificationSettingsScreen> {
  /// The server switches, in page order, with their labels.
  static const _rows = [
    ('messages', 'Messages', 'Show notifications for new messages'),
    ('groups', 'Groups', 'Show notifications for group messages'),
    ('reactions', 'Reaction notifications', 'When a reaction comes back'),
    ('friend_requests', 'Friend requests', 'Requests and new friends'),
    ('preview', 'Show preview', 'Show the message text in notifications'),
  ];

  Map<String, bool> _prefs = {for (final r in _rows) r.$1: true};
  bool _sounds = appData.read(kKeySoundHapticsEnabled) != false;

  @override
  void initState() {
    super.initState();
    (widget.load ?? fetchNotificationPrefs)().then((p) {
      if (p != null && mounted) setState(() => _prefs = {..._prefs, ...p});
    });
  }

  /// Saves [changes]; on failure puts the old values back and says so.
  Future<void> _set(Map<String, bool> changes) async {
    final before = Map.of(_prefs);
    setState(() => _prefs = {..._prefs, ...changes});
    final ok = await (widget.save ?? saveNotificationPrefs)(changes);
    if (ok || !mounted) return;
    setState(() => _prefs = before);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text("Couldn't save. Try again.")));
  }

  void _setSounds(bool value) {
    appData.write(kKeySoundHapticsEnabled, value);
    FeedbackService.setEnabled(value);
    setState(() => _sounds = value);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final title = TextFontStyle.headline16w400CFFFFFFPoppins.copyWith(
      color: scheme.onSurface,
    );
    final sub = TextFontStyle.headline14w400CCCCCCCPoppins.copyWith(
      color: scheme.onSurfaceVariant,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Notifications',
          style: TextFontStyle.headline16w500CF7F7F7Poppins.copyWith(
            color: scheme.onSurface,
          ),
        ),
      ),
      // Seven rows: a plain scrolling column, every row built at once.
      body: SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h),
        child: Column(
          children: [
            for (final (key, label, hint) in _rows)
              SwitchListTile(
                key: Key('notify-$key'),
                value: _prefs[key] ?? true,
                onChanged: (v) => _set({key: v}),
                title: Text(label, style: title),
                subtitle: Text(hint, style: sub),
              ),
            SwitchListTile(
              key: const Key('notify-in-app-sounds'),
              value: _sounds,
              onChanged: _setSounds,
              title: Text('In-app sounds and vibration', style: title),
              subtitle: Text('While you are in the app', style: sub),
            ),
            ListTile(
              key: const Key('notify-reset'),
              title: Text(
                'Reset notification settings',
                style: title.copyWith(color: scheme.error),
              ),
              onTap: () {
                _setSounds(true);
                _set({for (final r in _rows) r.$1: true});
              },
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/constants/text_font_style.dart';
import 'package:reacti_app/features/chat/data/presence_api.dart';
import 'package:reacti_app/helpers/di.dart';
import 'package:reacti_app/helpers/toast.dart';

/// WhatsApp's "Last seen and online" privacy page, for friends only.
///
/// - Who can see my last seen: My friends / Nobody. Reciprocal, as in
///   WhatsApp: choosing Nobody also hides everyone else's from you.
/// - Who can see when I'm online: My friends / Same as last seen.
///
/// The choice is saved on the server and mirrored locally; a failed save
/// puts the previous choice back.
class LastSeenSettingsScreen extends StatefulWidget {
  /// Creates the page. [save] is injectable for tests; it defaults to
  /// [PresenceApi.savePrivacy].
  const LastSeenSettingsScreen({super.key, this.save});

  /// Saves (last seen, online); returns whether it worked.
  final Future<bool> Function(String lastSeen, String online)? save;

  @override
  State<LastSeenSettingsScreen> createState() => _LastSeenSettingsScreenState();
}

class _LastSeenSettingsScreenState extends State<LastSeenSettingsScreen> {
  late String _lastSeen = _stored(kKeyLastSeenPrivacy);
  late String _online = _stored(kKeyOnlinePrivacy);
  bool _saving = false;

  static String _stored(String key) {
    final v = appData.read(key);
    return v is String ? v : 'friends';
  }

  /// Saves both choices, reverting on failure. Ignored while a save runs.
  Future<void> _save({String? lastSeen, String? online}) async {
    if (_saving) return;
    final lastSeenBefore = _lastSeen;
    final onlineBefore = _online;
    setState(() {
      _lastSeen = lastSeen ?? _lastSeen;
      _online = online ?? _online;
      _saving = true;
    });
    final ok = await (widget.save ?? PresenceApi.savePrivacy)(
      _lastSeen,
      _online,
    );
    if (!mounted) return;
    if (ok) {
      appData.write(kKeyLastSeenPrivacy, _lastSeen);
      appData.write(kKeyOnlinePrivacy, _online);
    } else {
      _lastSeen = lastSeenBefore;
      _online = onlineBefore;
      ToastUtil.showErrorMessage("Couldn't save. Try again.");
    }
    setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final heading = TextFontStyle.headline14w400CCCCCCCPoppins.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final label = TextFontStyle.headline16w400CFFFFFFPoppins.copyWith(
      color: scheme.onSurface,
    );

    Widget headingText(String text, double top) => Padding(
      padding: EdgeInsets.fromLTRB(16.w, top.h, 16.w, 4.h),
      child: Text(text, style: heading),
    );

    Widget choice(String key, String title, String value) => RadioListTile(
      key: Key(key),
      title: Text(title, style: label),
      value: value,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Last Seen and Online',
          style: TextFontStyle.headline16w500CF7F7F7Poppins.copyWith(
            color: scheme.onSurface,
          ),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 8.h),
        children: [
          headingText('Who can see my last seen', 8),
          RadioGroup<String>(
            groupValue: _lastSeen,
            onChanged: (v) => _save(lastSeen: v),
            child: Column(
              children: [
                choice('last-seen-friends', 'My friends', 'friends'),
                choice('last-seen-nobody', 'Nobody', 'nobody'),
              ],
            ),
          ),
          headingText("Who can see when I'm online", 16),
          RadioGroup<String>(
            groupValue: _online,
            onChanged: (v) => _save(online: v),
            child: Column(
              children: [
                choice('online-friends', 'My friends', 'friends'),
                choice('online-same', 'Same as last seen', 'same'),
              ],
            ),
          ),
          headingText(
            "If you don't share your last seen, you won't be able to see "
            "other people's last seen.",
            16,
          ),
        ],
      ),
    );
  }
}

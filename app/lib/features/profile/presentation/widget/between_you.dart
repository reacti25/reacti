import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../helpers/all_routes.dart';
import '../../../../helpers/loading_helper.dart';
import '../../../../helpers/navigation_service.dart';
import '../../../../networks/api_access.dart';
import '../../../../theme/app_theme.dart';
import '../../../chat/data/chat_settings_api.dart';
import '../../model/public_profile.dart';

/// The friend profile's part about the two of you (plan phase 4, #9):
/// Message and Mute, since when you are friends, the groups you share, and
/// Block or Report at the bottom.

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', //
  'August', 'September', 'October', 'November', 'December',
];

/// "Friends since March 2026".
String friendsSinceLabel(DateTime since) =>
    'Friends since ${_months[since.month - 1]} ${since.year}';

/// Message and Mute side by side. [fromChat] means the profile was opened
/// from your chat with them, so Message goes back instead of opening it twice.
class MessageAndMute extends StatefulWidget {
  /// Creates the row for [profile].
  const MessageAndMute({
    super.key,
    required this.profile,
    required this.fromChat,
  });

  /// The person shown.
  final PublicProfile profile;

  /// Whether the profile sits on top of your chat with them.
  final bool fromChat;

  @override
  State<MessageAndMute> createState() => _MessageAndMuteState();
}

class _MessageAndMuteState extends State<MessageAndMute> {
  late bool _muted = widget.profile.muted;

  /// Opens the chat with them, as the Friends list does.
  void _message() {
    if (widget.fromChat) return Navigator.of(context).pop();
    final p = widget.profile;
    getInboxMessageRx.getInboxMessage(id: p.id).waitingForSuccess().then((_) {
      NavigationService.navigateToWithArgs(Routes.inboxRoute, {
        'id': p.id,
        'roomId': getInboxMessageRx.roomId,
        'name': p.displayName,
        'image': p.avatar ?? '',
      });
    });
  }

  /// Saves the switch; puts it back when the save fails.
  Future<void> _setMuted(bool muted) async {
    setState(() => _muted = muted);
    final ok = await updateChatSettings(
      type: 'single',
      id: widget.profile.id,
      mute: muted ? 'always' : 'off',
    );
    if (!ok && mounted) {
      setState(() => _muted = !muted);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't save. Try again.")),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    return Row(
      children: [
        Expanded(
          child: FilledButton.icon(
            key: const Key('friend-profile-message'),
            onPressed: _message,
            // The lime block with dark ink, as every "do it" button; the
            // theme's primary is the darkened lime meant for text.
            style: FilledButton.styleFrom(
              backgroundColor: reacti.brandFill,
              foregroundColor: reacti.onBrandFill,
            ),
            icon: const Icon(Icons.chat_bubble_outline),
            label: const Text('Message'),
          ),
        ),
        SizedBox(width: 16.w),
        Text('Mute', style: TextStyle(color: reacti.textPrimary)),
        Switch(
          key: const Key('friend-profile-mute'),
          value: _muted,
          onChanged: _setMuted,
        ),
      ],
    );
  }
}

/// The groups you are both in; nothing when there are none.
class CommonGroups extends StatelessWidget {
  /// Creates the list for [groups].
  const CommonGroups({super.key, required this.groups});

  /// The shared groups, by name.
  final List<({int id, String name})> groups;

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    final n = groups.length;
    return Container(
      key: const Key('friend-profile-groups'),
      padding: EdgeInsets.all(16.r),
      decoration: BoxDecoration(
        color: reacti.card,
        borderRadius: BorderRadius.circular(14.r),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            n == 1 ? '1 group in common' : '$n groups in common',
            style: TextStyle(
              fontSize: 13.sp,
              fontWeight: FontWeight.w600,
              color: reacti.textSecondary,
            ),
          ),
          for (final g in groups)
            Padding(
              padding: EdgeInsets.only(top: 8.h),
              child: Text(
                g.name,
                style: TextStyle(fontSize: 16.sp, color: reacti.textPrimary),
              ),
            ),
        ],
      ),
    );
  }
}

/// What the person picked in the Block or Report sheet.
enum TrustChoice { block, report, reportAndBlock }

/// The one sheet for Block and Report, with WhatsApp's "Also block" tick
/// (on by default) under Report.
Future<TrustChoice?> showBlockOrReport(BuildContext context, String name) {
  var alsoBlock = true;
  return showModalBottomSheet<TrustChoice>(
    context: context,
    builder:
        (sheetContext) => SafeArea(
          child: StatefulBuilder(
            builder:
                (context, setSheet) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ListTile(
                      key: const Key('trust-report'),
                      leading: const Icon(Icons.flag_outlined),
                      title: Text('Report $name'),
                      onTap:
                          () => Navigator.of(sheetContext).pop(
                            alsoBlock
                                ? TrustChoice.reportAndBlock
                                : TrustChoice.report,
                          ),
                    ),
                    CheckboxListTile(
                      key: const Key('trust-also-block'),
                      value: alsoBlock,
                      onChanged: (v) => setSheet(() => alsoBlock = v ?? false),
                      title: const Text('Also block'),
                      controlAffinity: ListTileControlAffinity.leading,
                    ),
                    const Divider(height: 1),
                    ListTile(
                      key: const Key('trust-block'),
                      leading: const Icon(Icons.block),
                      title: Text('Block $name'),
                      onTap:
                          () =>
                              Navigator.of(sheetContext).pop(TrustChoice.block),
                    ),
                  ],
                ),
          ),
        ),
  );
}

/// Runs [choice] for [profile]: blocks first when asked, then opens the
/// report form. A block ends the friendship, so the app goes home after.
Future<void> runTrustChoice(TrustChoice choice, PublicProfile profile) async {
  if (choice != TrustChoice.block) {
    await NavigationService.navigateToWithArgs(Routes.reportUserRoute, {
      'id': profile.id,
      'name': profile.displayName,
    });
  }
  if (choice == TrustChoice.report) return;
  if (await blockUserRx.blockUser(id: profile.id)) {
    NavigationService.navigatorKey.currentState?.popUntil((r) => r.isFirst);
  }
}

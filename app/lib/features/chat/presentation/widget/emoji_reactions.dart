import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:reacti_app/theme/app_theme.dart';

import '../../../../networks/dio/dio.dart';
import '../../../../networks/endpoints.dart';

/// One person's emoji on a message (WhatsApp's reactions).
typedef MessageEmoji = ({int userId, String name, String emoji});

/// WhatsApp's six quick emoji, in its order.
const kQuickEmojis = ['👍', '❤️', '😂', '😮', '😢', '🙏'];

/// Reads the server's `emojis` list; anything malformed is skipped.
List<MessageEmoji> parseEmojis(dynamic json) => [
  for (final e in (json is List ? json : const []))
    if (e is Map && e['user_id'] is int && e['emoji'] is String)
      (
        userId: e['user_id'] as int,
        name: '${e['name'] ?? ''}',
        emoji: e['emoji'] as String,
      ),
];

/// Back to the server's shape, for the models' toJson.
List<Map<String, dynamic>> emojisToJson(List<MessageEmoji> list) => [
  for (final e in list) {'user_id': e.userId, 'name': e.name, 'emoji': e.emoji},
];

/// [list] with [userId]'s emoji set to [emoji] (null takes it off), as the
/// server will have it: one per person, a change keeps its place.
List<MessageEmoji> withEmoji(
  List<MessageEmoji> list,
  int userId,
  String name,
  String? emoji,
) {
  final i = list.indexWhere((e) => e.userId == userId);
  final out = [...list];
  if (emoji == null) {
    if (i != -1) out.removeAt(i);
  } else if (i == -1) {
    out.add((userId: userId, name: name, emoji: emoji));
  } else {
    out[i] = (userId: userId, name: out[i].name, emoji: emoji);
  }
  return out;
}

/// Saves my emoji on a message ([type] `single` or `group`); null takes it
/// off. Returns all emoji now on it, or null when it did not save.
Future<List<MessageEmoji>?> saveEmoji({
  required String type,
  required int messageId,
  required String? emoji,
}) async {
  try {
    final res = await putHttp(EndPoints.messageEmoji(), {
      'type': type,
      'message_id': messageId,
      'emoji': emoji,
    });
    if (res.statusCode != 200) return null;
    return parseEmojis(res.data['data']['emojis']);
  } catch (_) {
    return null;
  }
}

/// The quick row above the long-press menu: six emoji and "+" for any.
/// Mine is ringed; tapping it again takes it off.
class EmojiQuickRow extends StatelessWidget {
  /// [mine] is my emoji on the message now, if any.
  const EmojiQuickRow({super.key, required this.mine, required this.onPick});

  /// My emoji on the message now, if any.
  final String? mine;

  /// Called with the picked emoji, or null to take mine off.
  final ValueChanged<String?> onPick;

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    Widget cell(String label, VoidCallback onTap, {Key? key, bool on = false}) {
      return InkResponse(
        key: key,
        onTap: onTap,
        radius: 22.r,
        child: Container(
          width: 38.r,
          height: 38.r,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: on ? reacti.surfaceVariant : null,
          ),
          child: Text(label, style: TextStyle(fontSize: 24.sp)),
        ),
      );
    }

    return Material(
      key: const Key('emoji-quick-row'),
      color: Theme.of(context).colorScheme.surface,
      elevation: 8,
      borderRadius: BorderRadius.circular(28.r),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 4.h),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final e in kQuickEmojis)
              cell(
                e,
                () => onPick(e == mine ? null : e),
                key: Key('emoji-quick-$e'),
                on: e == mine,
              ),
            IconButton(
              key: const Key('emoji-quick-more'),
              tooltip: 'More emoji',
              icon: Icon(Icons.add_rounded, color: reacti.textSecondary),
              onPressed: () async {
                final any = await pickAnyEmoji(context);
                if (any != null) onPick(any == mine ? null : any);
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// "+": any emoji, typed from the phone's own emoji keyboard.
/// ponytail: the system keyboard is the picker; a grid picker is a
/// dependency to add only if people ask.
Future<String?> pickAnyEmoji(BuildContext context) {
  return showDialog<String>(
    context: context,
    builder:
        (dialogContext) => AlertDialog(
          title: const Text('Pick any emoji'),
          content: TextField(
            key: const Key('emoji-any-field'),
            autofocus: true,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 28.sp),
            onChanged: (text) {
              final first = text.characters.isEmpty ? '' : text.characters.last;
              // An emoji, not a letter or a digit.
              if (first.isNotEmpty && !RegExp(r'[A-Za-z0-9]').hasMatch(first)) {
                Navigator.of(dialogContext).pop(first);
              }
            },
          ),
        ),
  );
}

/// The chips under a bubble: each emoji once, with a count past one.
/// Tapping opens who reacted.
class EmojiChips extends StatelessWidget {
  /// Chips for [emojis]; [onTap] shows who reacted.
  const EmojiChips({super.key, required this.emojis, required this.onTap});

  /// All emoji on the message.
  final List<MessageEmoji> emojis;

  /// Opens the "who reacted" sheet.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    if (emojis.isEmpty) return const SizedBox.shrink();
    final reacti = context.reacti;
    final counts = <String, int>{};
    for (final e in emojis) {
      counts[e.emoji] = (counts[e.emoji] ?? 0) + 1;
    }
    final label = counts.keys.join();
    final total = emojis.length;
    return GestureDetector(
      key: const Key('emoji-chips'),
      onTap: onTap,
      child: Container(
        margin: EdgeInsets.symmetric(horizontal: 14.w),
        padding: EdgeInsets.symmetric(horizontal: 8.w, vertical: 2.h),
        decoration: BoxDecoration(
          color: reacti.surfaceVariant,
          borderRadius: BorderRadius.circular(12.r),
          border: Border.all(color: reacti.chatBackground, width: 2),
        ),
        child: Text(
          total > 1 ? '$label $total' : label,
          style: TextStyle(fontSize: 14.sp, color: reacti.textSecondary),
        ),
      ),
    );
  }
}

/// Who reacted, as in WhatsApp; my own row says "Tap to remove".
Future<void> showEmojiWho(
  BuildContext context, {
  required List<MessageEmoji> emojis,
  required int? myId,
  required VoidCallback onRemoveMine,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder:
        (sheetContext) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final e in emojis)
                ListTile(
                  key: Key('emoji-who-${e.userId}'),
                  title: Text(e.userId == myId ? 'You' : e.name),
                  subtitle:
                      e.userId == myId ? const Text('Tap to remove') : null,
                  trailing: Text(e.emoji, style: TextStyle(fontSize: 22.sp)),
                  onTap:
                      e.userId == myId
                          ? () {
                            Navigator.of(sheetContext).pop();
                            onRemoveMine();
                          }
                          : null,
                ),
            ],
          ),
        ),
  );
}

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:share_plus/share_plus.dart';

import '../../../analytics/analytics_locator.dart';
import '../../../analytics/events.dart';
import '../../../constants/app_constants.dart';
import '../../../helpers/clip_maker.dart';
import '../../../helpers/di.dart';
import '../../../helpers/toast.dart';
import '../../../networks/api_access.dart';
import '../../invite/data/invite_service.dart';
import '../logic/clip_recipe.dart';
import 'forward_picker_screen.dart';
import 'watch_together_screen.dart';

/// The sheet behind "Share" on "Watch together".
///
/// It first makes the clip (a ring shows how far it is, and it can be
/// cancelled), then offers where the clip goes: another Reacti chat, the
/// phone's own share list (WhatsApp, Instagram and the rest), or Photos.
///
/// A clip that goes out through the phone's list carries "Made with Reacti"
/// and the sharer's invite link, unless they switch that off; the choice is
/// remembered. Nothing is added when it stays inside Reacti or is saved.
class ClipShareSheet extends StatefulWidget {
  /// Creates the sheet for [pair], laid out and timed by [recipe].
  const ClipShareSheet({super.key, required this.pair, required this.recipe});

  /// The media and reaction the clip is made of.
  final WatchTogetherPair pair;

  /// Where each half sits in the clip and what plays when.
  final ClipRecipe recipe;

  /// Opens the sheet over "Watch together".
  static Future<void> open(
    BuildContext context, {
    required WatchTogetherPair pair,
    required ClipRecipe recipe,
  }) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => ClipShareSheet(pair: pair, recipe: recipe),
  );

  @override
  State<ClipShareSheet> createState() => _ClipShareSheetState();
}

/// Makes the clip, then runs whichever choice is tapped.
class _ClipShareSheetState extends State<ClipShareSheet> {
  /// What goes out with the clip besides the link.
  static const String _madeWith = 'Made with Reacti';

  /// The finished clip's path; null while it is being made or after it
  /// failed.
  String? _path;

  /// Whether the clip could not be made.
  bool _failed = false;

  /// How far the clip is, 0 to 1.
  final ValueNotifier<double> _progress = ValueNotifier(0);

  /// The sharer's invite link, once the server answered; the plain site
  /// address goes out until then.
  String? _inviteLink;

  /// Whether a shared clip carries the invite line.
  late bool _inviteOn = appData.read(kKeyClipInviteLink) != false;

  @override
  void initState() {
    super.initState();
    _make();
    _loadInviteLink();
  }

  @override
  void dispose() {
    // Closed while still working: stop the clip, nobody is waiting for it.
    if (_path == null && !_failed) clipMaker.cancel();
    _progress.dispose();
    super.dispose();
  }

  /// Makes the clip (or finds the kept one) and counts how it went.
  Future<void> _make() async {
    final pair = widget.pair;
    setState(() => _failed = false);
    final watch = Stopwatch()..start();
    String? failure;
    try {
      final path = await clipMaker.make(
        // "v1": a change to the recipe gets a new number, so clips kept
        // under the old look are not handed out again.
        key: 'v1-${pair.isGroup ? 'g' : 's'}${pair.reactionId}',
        mediaUrl: pair.mediaUrl,
        mediaIsVideo: pair.mediaIsVideo,
        reactionUrl: pair.reactionUrl,
        recipe: widget.recipe,
        onProgress: (fraction) {
          if (mounted) _progress.value = fraction;
        },
      );
      if (mounted) setState(() => _path = path);
    } on ClipFailure catch (error) {
      if (error.cancelled) return;
      failure = error.reason;
      if (mounted) setState(() => _failed = true);
    }
    analytics.track(Events.clipMade, {
      Props.scope: pair.isGroup ? 'group' : 'private',
      Props.mediaKind: pair.mediaIsVideo ? 'video' : 'image',
      Props.elapsedMs: watch.elapsedMilliseconds,
      Props.result: failure == null ? 'success' : 'failure',
      if (failure != null) Props.failureReason: failure,
    });
  }

  /// Fetches the sharer's own invite link, tagged as coming from a clip so
  /// installs that start from one can be counted.
  Future<void> _loadInviteLink() async {
    final code = await InviteService.instance.mintCode();
    if (code == null || !mounted) return;
    _inviteLink = '${InviteService.instance.linkFor(code)}?s=clip';
  }

  /// Counts one way the clip went out.
  void _trackShared(String target, {String? app}) {
    analytics.track(Events.clipShared, {
      Props.scope: widget.pair.isGroup ? 'group' : 'private',
      Props.shareTarget: target,
      Props.inviteLine: target == 'system' && _inviteOn,
      if (app != null && app.isNotEmpty) Props.shareApp: app,
    });
  }

  /// Opens the "choose who" screen Forward uses and sends the clip to each
  /// chosen chat as a normal video: it arrives sealed, and the friend's own
  /// reaction to it is recorded.
  Future<void> _sendInReacti() async {
    final path = _path;
    if (path == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder:
            (_) => ForwardPickerScreen.send(
              send: (recipients) => _sendTo(path, recipients),
            ),
      ),
    );
  }

  /// Sends the clip at [path] to every one of [recipients] (`{type, id}`),
  /// one after the other; true when all went out.
  ///
  /// ponytail: a retry after a partial failure sends again to the chats that
  /// already got it. Remember who got it if that ever shows up.
  Future<bool> _sendTo(
    String path,
    List<Map<String, dynamic>> recipients,
  ) async {
    var all = true;
    for (final recipient in recipients) {
      final send =
          recipient['type'] == 'group'
              ? sendGroupMessageRx.sendMessage
              : sendMessageRx.sendMessage;
      final sent = await send(
        id: recipient['id'] as int,
        file: XFile(path),
        type: 'normal',
      );
      all = all && sent;
    }
    if (all) _trackShared('reacti');
    return all;
  }

  /// Hands the clip to the phone's own share list.
  Future<void> _shareOut() async {
    final path = _path;
    if (path == null) return;
    final box = context.findRenderObject() as RenderBox?;
    final result = await Share.shareXFiles(
      [XFile(path, mimeType: 'video/mp4')],
      text:
          _inviteOn
              ? '$_madeWith\n${_inviteLink ?? 'https://reacti.io'}'
              : null,
      // The iPad anchors its share list to a place on screen.
      sharePositionOrigin:
          box == null ? null : box.localToGlobal(Offset.zero) & box.size,
    );
    if (result.status == ShareResultStatus.success) {
      _trackShared('system', app: result.raw);
    }
  }

  /// Adds the clip to the phone's Photos.
  Future<void> _save() async {
    final path = _path;
    if (path == null) return;
    if (await clipMaker.saveToPhotos(path)) {
      _trackShared('save');
      ToastUtil.showSuccessMessage('Saved to Photos');
    } else {
      ToastUtil.showErrorMessage(
        "Couldn't save. Allow Reacti to add to Photos in Settings.",
      );
    }
  }

  void _setInviteOn(bool on) {
    setState(() => _inviteOn = on);
    appData.write(kKeyClipInviteLink, on);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: 12.h),
        child:
            _path != null
                ? _buildChoices()
                : (_failed ? _buildFailed() : _buildMaking()),
      ),
    );
  }

  /// The ring while the clip is made, with a way out.
  Widget _buildMaking() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 16.h,
      children: [
        ValueListenableBuilder<double>(
          valueListenable: _progress,
          builder:
              (context, value, _) => CircularProgressIndicator(
                key: const Key('clip-share-progress'),
                // Nothing measured yet (downloading): spin, do not sit at 0.
                value: value > 0 ? value : null,
              ),
        ),
        const Text('Making your clip'),
        TextButton(
          key: const Key('clip-share-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
      ],
    );
  }

  Widget _buildFailed() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 12.h,
      children: [
        const Text("Couldn't make the clip. Try again."),
        FilledButton(
          key: const Key('clip-share-retry'),
          onPressed: _make,
          child: const Text('Try again'),
        ),
      ],
    );
  }

  /// The three places the clip can go, and the invite line's switch.
  Widget _buildChoices() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          key: const Key('clip-share-reacti'),
          leading: const Icon(Icons.send_rounded),
          title: const Text('Send in Reacti'),
          subtitle: const Text('To a friend or a group, as a new video'),
          onTap: _sendInReacti,
        ),
        ListTile(
          key: const Key('clip-share-system'),
          leading: const Icon(Icons.ios_share_rounded),
          title: const Text('Share'),
          subtitle: const Text('WhatsApp, Instagram and more'),
          onTap: _shareOut,
        ),
        ListTile(
          key: const Key('clip-share-save'),
          leading: const Icon(Icons.download_rounded),
          title: const Text('Save to Photos'),
          onTap: _save,
        ),
        const Divider(),
        SwitchListTile(
          key: const Key('clip-share-invite'),
          value: _inviteOn,
          onChanged: _setInviteOn,
          title: const Text('Add my invite link'),
          subtitle: const Text(
            'When you share, friends who join from it are connected to you',
          ),
        ),
      ],
    );
  }
}

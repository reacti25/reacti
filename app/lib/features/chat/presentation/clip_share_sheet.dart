import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:share_plus/share_plus.dart';

import '../../../analytics/analytics_locator.dart';
import '../../../analytics/events.dart';
import '../../../constants/app_constants.dart';
import '../../../helpers/clip_maker.dart';
import '../../../helpers/di.dart';
import '../../../helpers/toast.dart';
import '../../../networks/api_access.dart';
import '../../../theme/app_theme.dart';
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
/// remembered. The line is copied as well, because some apps (WhatsApp on
/// iPhone) take the video and leave the words out. Nothing is added when it
/// stays inside Reacti or is saved.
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

  /// The name the finished clip is kept under on the phone.
  ///
  /// "v3": a change to the recipe gets a new number, so clips kept under the
  /// old look are not handed out again. The last three numbers say how the
  /// reaction is cut around the face: a clip made before the phone found the
  /// face is not handed out once it has.
  String get _key {
    final pair = widget.pair;
    final cut = widget.recipe.reactionCrop;
    return 'v3-${pair.isGroup ? 'g' : 's'}${pair.reactionId}'
        '-${(cut.left * 100).round()}-${(cut.top * 100).round()}'
        '-${(cut.width * 100).round()}';
  }

  /// Makes the clip (or finds the kept one) and counts how it went.
  Future<void> _make() async {
    final pair = widget.pair;
    setState(() => _failed = false);
    final watch = Stopwatch()..start();
    String? failure;
    try {
      final path = await clipMaker.make(
        key: _key,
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
    final inviteLine =
        _inviteOn
            ? '$_madeWith\n${_inviteLink ?? InviteService.instance.siteRoot}'
            : null;
    // WhatsApp and Instagram on iPhone accept one thing from the share list:
    // given a video and words, they keep the video and drop the words. So the
    // line is copied too, ready to paste under the clip. Not waited for and
    // its failure ignored: sharing must not hang on the clipboard.
    if (inviteLine != null) {
      Clipboard.setData(ClipboardData(text: inviteLine)).ignore();
    }
    final result = await Share.shareXFiles(
      [XFile(path, mimeType: 'video/mp4')],
      text: inviteLine,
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

  /// Turns the invite line on or off and remembers the choice.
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

  /// The ring while the clip is made, with how far it is and a way out.
  Widget _buildMaking() {
    final colors = context.reacti;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ValueListenableBuilder<double>(
          valueListenable: _progress,
          builder:
              (context, value, _) => SizedBox.square(
                dimension: 76.r,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CircularProgressIndicator(
                      key: const Key('clip-share-progress'),
                      // Nothing measured yet (downloading): spin, do not
                      // sit at 0.
                      value: value > 0 ? value : null,
                      strokeWidth: 6,
                      strokeCap: StrokeCap.round,
                      backgroundColor: colors.surfaceVariant,
                    ),
                    if (value > 0)
                      Center(
                        child: Text(
                          '${(value * 100).round()}%',
                          style: TextStyle(
                            fontSize: 16.sp,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
        ),
        SizedBox(height: 16.h),
        Text('Making your clip', style: _titleStyle(colors)),
        SizedBox(height: 4.h),
        TextButton(
          key: const Key('clip-share-cancel'),
          onPressed: () => Navigator.of(context).pop(),
          style: TextButton.styleFrom(foregroundColor: colors.textSecondary),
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

  /// The three places the clip can go, side by side, and the invite line's
  /// switch.
  Widget _buildChoices() {
    final colors = context.reacti;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 16.w),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 18.h,
        children: [
          Text('Your clip is ready', style: _titleStyle(colors)),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _ShareChoice(
                  key: const Key('clip-share-reacti'),
                  icon: Icons.send_rounded,
                  label: 'Send in Reacti',
                  primary: true,
                  onTap: _sendInReacti,
                ),
              ),
              Expanded(
                child: _ShareChoice(
                  key: const Key('clip-share-system'),
                  icon: Icons.ios_share_rounded,
                  label: 'Share',
                  onTap: _shareOut,
                ),
              ),
              Expanded(
                child: _ShareChoice(
                  key: const Key('clip-share-save'),
                  icon: Icons.download_rounded,
                  label: 'Save to Photos',
                  onTap: _save,
                ),
              ),
            ],
          ),
          SwitchListTile(
            key: const Key('clip-share-invite'),
            value: _inviteOn,
            onChanged: _setInviteOn,
            dense: true,
            contentPadding: EdgeInsets.symmetric(horizontal: 8.w),
            title: Text(
              'Add my invite link',
              style: TextStyle(
                fontSize: 14.sp,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
            subtitle: Text(
              'It is copied too. Paste it if the app leaves it out.',
              style: TextStyle(fontSize: 12.sp, color: colors.textSecondary),
            ),
          ),
        ],
      ),
    );
  }

  TextStyle _titleStyle(ReactiColors colors) => TextStyle(
    fontSize: 18.sp,
    fontWeight: FontWeight.w700,
    color: colors.textPrimary,
  );
}

/// One place the clip can go: a round icon with its name under it. The
/// [primary] one is filled with the brand colour.
class _ShareChoice extends StatelessWidget {
  const _ShareChoice({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  /// The picture in the circle.
  final IconData icon;

  /// The name under the circle.
  final String label;

  /// Runs the choice.
  final VoidCallback onTap;

  /// Whether this is the choice to stand out.
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final colors = context.reacti;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16.r),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 6.h),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 8.h,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: primary ? colors.brandFill : colors.surfaceVariant,
                shape: BoxShape.circle,
              ),
              child: Padding(
                padding: EdgeInsets.all(18.r),
                child: Icon(
                  icon,
                  size: 24.sp,
                  color: primary ? colors.onBrandFill : colors.iconPrimary,
                ),
              ),
            ),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.sp,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

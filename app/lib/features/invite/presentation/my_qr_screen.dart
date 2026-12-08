import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../../../theme/app_theme.dart';
import '../data/invite_service.dart';

/// "My QR code": your personal invite link as a QR code, for adding a friend
/// who is standing next to you (plan phase 3, #6).
///
/// The QR holds the same `/i/{code}` link as "Invite friends", so scanning it
/// with the phone's camera opens Reacti's connect screen (or the invite page
/// and the store when Reacti is not installed yet). Nothing happens until the
/// person who scanned taps Connect, so a QR never adds anyone by itself.
class MyQrScreen extends StatefulWidget {
  /// Creates the screen for the signed-in person called [name].
  const MyQrScreen({super.key, required this.name, this.username});

  /// The name printed under the code, so the scanner knows whose it is.
  final String name;

  /// The @name under it; hidden when empty.
  final String? username;

  @override
  State<MyQrScreen> createState() => _MyQrScreenState();
}

/// State for [MyQrScreen]: fetches the invite link once.
class _MyQrScreenState extends State<MyQrScreen> {
  /// The invite link, or null while it loads or when it failed.
  late final Future<String?> _link = InviteService.instance.mintCode().then(
    (code) => code == null ? null : InviteService.instance.linkFor(code),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('My QR code')),
      body: SafeArea(
        child: Center(
          child: FutureBuilder<String?>(
            future: _link,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const CircularProgressIndicator();
              }
              final link = snap.data;
              if (link == null) {
                return const Text("Couldn't load your code. Try again later.");
              }
              return _code(context, link);
            },
          ),
        ),
      ),
    );
  }

  /// The QR card, the name, a line on how to use it, and Share link.
  Widget _code(BuildContext context, String link) {
    final reacti = context.reacti;
    final username = widget.username?.trim() ?? '';
    return SingleChildScrollView(
      padding: EdgeInsets.all(24.r),
      child: Column(
        children: [
          // Always dark on white, whatever the theme: phone cameras read
          // that best.
          Container(
            padding: EdgeInsets.all(16.r),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20.r),
            ),
            child: QrImageView(
              key: const Key('my_qr'),
              data: link,
              size: 220.r,
              backgroundColor: Colors.white,
            ),
          ),
          SizedBox(height: 16.h),
          Text(
            widget.name,
            style: TextStyle(
              fontSize: 20.sp,
              fontWeight: FontWeight.w700,
              color: reacti.textPrimary,
            ),
          ),
          if (username.isNotEmpty)
            Text(
              username,
              style: TextStyle(fontSize: 15.sp, color: reacti.textSecondary),
            ),
          SizedBox(height: 12.h),
          Text(
            'A friend scans this with their phone camera to add you on Reacti.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15.sp, color: reacti.textSecondary),
          ),
          SizedBox(height: 20.h),
          Builder(
            builder:
                (btn) => TextButton.icon(
                  onPressed: () {
                    final box = btn.findRenderObject() as RenderBox?;
                    Share.share(
                      link,
                      sharePositionOrigin:
                          box == null
                              ? null
                              : box.localToGlobal(Offset.zero) & box.size,
                    );
                  },
                  icon: const Icon(Icons.ios_share),
                  label: const Text('Share link'),
                ),
          ),
        ],
      ),
    );
  }
}

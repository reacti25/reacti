import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../theme/app_theme.dart';

/// Settings, Privacy, "How Reacti uses your camera" (plan phase 4, #10).
/// A permanent page, never shown on a sealed card. Honest on purpose: the
/// sender is told at once and can forward, so it promises no more than that.
/// ponytail: DRAFT wording, waiting for Achia's approval.
class CameraExplainedScreen extends StatelessWidget {
  /// Creates the page.
  const CameraExplainedScreen({super.key});

  /// Heading and text, in reading order.
  static const sections = [
    (
      'When it films',
      'When you open a sealed photo or video a friend sent you, the front '
          'camera films your face, with sound, while you look at it. That '
          'short video is your reaction. It never films at any other time.',
    ),
    (
      'Who sees your reaction',
      'The friend who sent it. In a group, everyone in the group.',
    ),
    (
      'Deleting a reaction',
      'Press and hold your reaction in the chat and tap Delete for everyone. '
          'It leaves the chat and our server.',
    ),
    (
      'What deleting cannot undo',
      'Your friend hears about your reaction right away and may already have '
          'watched it, forwarded it or saved it. Deleting cannot take that back.',
    ),
    (
      'Your choice',
      'Reacti asks for the camera and microphone before your first sealed '
          'photo. Without them, sealed photos stay closed. You can change this '
          'any time in your phone settings.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    return Scaffold(
      appBar: AppBar(title: const Text('How Reacti uses your camera')),
      body: ListView(
        padding: EdgeInsets.all(24.r),
        children: [
          for (final (heading, text) in sections) ...[
            Text(
              heading,
              style: TextStyle(
                fontSize: 16.sp,
                fontWeight: FontWeight.w700,
                color: reacti.textPrimary,
              ),
            ),
            SizedBox(height: 6.h),
            Text(
              text,
              style: TextStyle(fontSize: 15.sp, color: reacti.textSecondary),
            ),
            SizedBox(height: 20.h),
          ],
        ],
      ),
    );
  }
}

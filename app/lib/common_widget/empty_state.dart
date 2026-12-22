import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../theme/app_theme.dart';

/// The calm screen shown where a list has nothing in it yet.
///
/// A quiet grey [icon], one short [title], one friendly [message] and the
/// next step in [actions] (usually a single [EmptyState.mainAction]), all
/// centred on the plain background. A bare "No chats found" told a new
/// person nothing about what to do; this is where they decide to stay.
///
/// ```dart
/// EmptyState(
///   icon: Icons.chat_bubble_outline,
///   title: 'No chats yet',
///   message: 'Send a friend a sealed photo.',
///   actions: [EmptyState.mainAction(context, label: 'Find a friend', onPressed: go)],
/// )
/// ```
class EmptyState extends StatelessWidget {
  /// Creates the empty state; [actions] may be empty for no button.
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actions = const [],
  });

  /// The grey outline icon above the title.
  final IconData icon;

  /// One short line saying what is empty.
  final String title;

  /// One friendly line saying what happens here, or what to do.
  final String message;

  /// The way forward, under the message; one lime action at most.
  final List<Widget> actions;

  /// The screen's one lime button: lime fill, dark text, pill shape.
  ///
  /// [icon] is optional; [onPressed] null shows it disabled.
  static Widget mainAction(
    BuildContext context, {
    required String label,
    required VoidCallback? onPressed,
    IconData? icon,
    Key? key,
  }) {
    final reacti = context.reacti;
    final style = FilledButton.styleFrom(
      backgroundColor: reacti.brandFill,
      foregroundColor: reacti.onBrandFill,
      shape: const StadiumBorder(),
    );
    if (icon == null) {
      return FilledButton(
        key: key,
        style: style,
        onPressed: onPressed,
        child: Text(label),
      );
    }
    return FilledButton.icon(
      key: key,
      style: style,
      onPressed: onPressed,
      icon: Icon(icon),
      label: Text(label),
    );
  }

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 32.w),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56.r, color: reacti.textTertiary),
            SizedBox(height: 16.h),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18.sp,
                fontWeight: FontWeight.w600,
                color: reacti.textPrimary,
              ),
            ),
            SizedBox(height: 8.h),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14.sp, color: reacti.textSecondary),
            ),
            if (actions.isNotEmpty) SizedBox(height: 20.h),
            ...actions,
          ],
        ),
      ),
    );
  }
}

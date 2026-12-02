import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../../theme/app_theme.dart';
import '../../../../theme/reacti_scale.dart';

/// The top of the Chats tab: a large "Chats" title with round New group and
/// Search buttons, or the search field while searching.
///
/// Pure layout: the parent owns the search state and passes it in, so the
/// list it filters and this header never disagree.
class ChatListHeader extends StatelessWidget {
  /// Creates the header.
  const ChatListHeader({
    super.key,
    required this.searching,
    required this.searchController,
    required this.searchFocusNode,
    required this.onQueryChanged,
    required this.onToggleSearch,
    required this.onNewGroup,
  });

  /// Whether the search field replaces the title.
  final bool searching;

  /// Holds the search text; owned by the parent, which filters with it.
  final TextEditingController searchController;

  /// Focused by the parent when search opens.
  final FocusNode searchFocusNode;

  /// Called on every keystroke in the search field.
  final ValueChanged<String> onQueryChanged;

  /// Opens or closes search (the search / close button).
  final VoidCallback onToggleSearch;

  /// Opens the new-group screen (the "+" button).
  final VoidCallback onNewGroup;

  /// The large title's text.
  static const String title = 'Chats';

  @override
  Widget build(BuildContext context) {
    final reacti = context.reacti;
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16.w, 8.h, 16.w, 4.h),
        child: Row(
          children: [
            Expanded(
              child:
                  searching
                      ? _searchField(reacti)
                      : Text(
                        title,
                        style: TextStyle(
                          fontSize: 32.sp,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                          color: reacti.textPrimary,
                        ),
                      ),
            ),
            // Hidden while searching to keep the field roomy.
            if (!searching) ...[
              SizedBox(width: 10.w),
              _RoundIconButton(
                // The lab finds this button by its semantic label.
                icon: Icon(
                  Icons.add_rounded,
                  size: 24.r,
                  color: reacti.iconPrimary,
                  semanticLabel: 'New group',
                ),
                onTap: onNewGroup,
              ),
            ],
            SizedBox(width: 10.w),
            _RoundIconButton(
              icon: Icon(
                searching ? Icons.close_rounded : Icons.search_rounded,
                size: 22.r,
                color: reacti.iconPrimary,
                semanticLabel: searching ? 'Close search' : 'Search chats',
              ),
              onTap: onToggleSearch,
            ),
          ],
        ),
      ),
    );
  }

  /// The pill-shaped search field shown while [searching].
  Widget _searchField(ReactiColors reacti) {
    return TextField(
      controller: searchController,
      focusNode: searchFocusNode,
      onChanged: onQueryChanged,
      textInputAction: TextInputAction.search,
      style: TextStyle(fontSize: 16.sp, color: reacti.textPrimary),
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: reacti.card,
        hintText: 'Search chats',
        hintStyle: TextStyle(color: reacti.textTertiary),
        contentPadding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 12.h),
        // Every border state set: the theme's enabledBorder would otherwise
        // draw a second frame inside the pill.
        border: _pill(Colors.transparent),
        enabledBorder: _pill(Colors.transparent),
        focusedBorder: _pill(reacti.brandAccent),
      ),
    );
  }

  /// A stadium outline in [color].
  static OutlineInputBorder _pill(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(ReactiRadius.pill),
    borderSide: BorderSide(color: color),
  );
}

/// A 44px round button on the card grey, holding [icon].
class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({required this.icon, required this.onTap});

  /// The glyph, carrying its own semantic label.
  final Widget icon;

  /// Called on tap.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.reacti.card,
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox.square(dimension: 44.r, child: Center(child: icon)),
      ),
    );
  }
}

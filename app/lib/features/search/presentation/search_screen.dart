import 'dart:async';

import 'package:reacti_app/common_widget/custom_button.dart';
import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/features/tour/first_run_tour.dart';
import 'package:reacti_app/common_widget/avatar_circle.dart';
import 'package:reacti_app/constants/text_font_style.dart';
import 'package:reacti_app/features/search/model/all_user_response.dart';
import 'package:reacti_app/helpers/all_routes.dart';
import 'package:reacti_app/helpers/loading_helper.dart';
import 'package:reacti_app/helpers/navigation_service.dart';
import 'package:reacti_app/helpers/toast.dart';
import 'package:reacti_app/helpers/ui_helpers.dart';
import 'package:reacti_app/networks/api_access.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

/// Screen for finding other users and acting on the result.
///
/// Shows a toggleable search field in the app bar and a streamed list of
/// matching users, each with a contextual action (send request, message or
/// cancel a pending request).
class SearchScreen extends StatefulWidget {
  /// Creates the user-search screen.
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

/// State for [SearchScreen]; manages the search field and result stream.
class _SearchScreenState extends State<SearchScreen> {
  /// Whether the app bar currently shows the search input instead of a title.
  /// It opens with the input showing and the keyboard up: searching is the
  /// only thing to do here (it took a tap on a magnifier first).
  bool _isSearching = true;

  /// Controller backing the search text field.
  final TextEditingController _searchController = TextEditingController();

  /// User-ids whose friend request is mid-flight, used to disable the
  /// Send Request button between the tap and the follow-up search refetch so
  /// a quick double-tap can't fire the request twice.
  final Set<int> _sendingRequestIds = {};

  /// Wraps [child] in the walkthrough's send-request mark, on the first result.
  ///
  /// Only the top row: one tip per screen, and the button repeats down the
  /// list. Returns [child] untouched for every other row and once the tip has
  /// been shown.
  Widget _maybeMarkSendRequest({required int index, required Widget child}) {
    if (index != 0) return child;
    return TourMark(
      markKey: FirstRunTour.sendRequestKey,
      showOnceKey: kKeyTourSendRequestSeen,
      title: 'Send them a request',
      description:
          'They have to accept before you can send each other Reactis. You '
          'will see it in Requests once they do.',
      child: child,
    );
  }

  /// Runs a username-only search. Discovery is deliberately by-username: an
  /// empty query returns no one, so the screen never shows the whole directory.
  Future<bool> _runSearch(String query) =>
      searchUserRx.searchUser(search: query, mode: 'username');

  /// Opens with an empty result set (no full-directory browse) so the user is
  /// prompted to search by username.
  /// How long typing must pause before one search goes out. A request per
  /// keystroke used up the server's per-minute search limit after two names.
  static const Duration _searchPause = Duration(milliseconds: 400);

  /// The wait running since the last keystroke, if any.
  Timer? _searchDebounce;

  @override
  void initState() {
    // Nothing is typed yet, so there is nothing to ask the server.
    searchUserRx.clean();
    super.initState();
  }

  /// Disposes the search controller and resets the result stream on exit.
  @override
  void dispose() {
    _searchController.dispose();
    _searchDebounce?.cancel();
    // Reset results so a future visit to this screen starts clean.
    searchUserRx.clean();
    super.dispose();
  }

  /// Toggles the app bar between title and search-input modes.
  ///
  /// When closing search, the field is cleared and results reset to empty.
  void _toggleSearch() {
    setState(() {
      _isSearching = !_isSearching;
      if (!_isSearching) {
        _searchController.clear();
        _searchDebounce?.cancel();
        searchUserRx.clean();
      }
    });
  }

  /// Re-runs the search whenever the query [value] changes.
  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    // The server matches nothing this short, so clear the list here instead
    // of spending a request on it.
    if (value.trim().replaceFirst('@', '').length < kMinUsernameSearch) {
      searchUserRx.clean();
      return;
    }
    // ponytail: an answer still on its way for older text can land after
    // this; tag requests with a sequence number if stale results ever show.
    _searchDebounce = Timer(_searchPause, () => _runSearch(value));
  }

  /// Builds the scaffold: a toggleable search app bar and a [StreamBuilder]
  /// rendering the matching users with their contextual actions.
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title:
            _isSearching
                ? TextFormField(
                  controller: _searchController,
                  autofocus: true,
                  style: TextFontStyle.headline16w500CFFFFFFPoppins.copyWith(
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                  decoration: InputDecoration(
                    hintText: "Search by username",
                    hintStyle: TextFontStyle.headline16w400CFFFFFFPoppins
                        .copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontSize: 14.sp,
                        ),
                    border: InputBorder.none,
                  ),
                  onChanged: _onSearchChanged,
                )
                : Text(
                  "Search",
                  style: TextFontStyle.headline20w600CFFFFFFPoppins.copyWith(
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
        actions: [
          IconButton(
            tooltip: _isSearching ? 'Close search' : 'Search',
            icon: Icon(_isSearching ? Icons.close : Icons.search),
            onPressed: _toggleSearch,
          ),
          // UIHelper.horizontalSpace(16.w),
        ],
      ),
      body: StreamBuilder(
        stream: searchUserRx.getSearchStream,
        builder: (context, asyncSnapshot) {
          if (asyncSnapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          } else if (asyncSnapshot.hasData) {
            final AllUserResponse response = asyncSnapshot.data;

            if (response.data?.data?.isEmpty ?? true) {
              final typed = _searchController.text.trim();
              // The server returns nobody below the minimum by design — it is
              // what stops one letter listing the directory. Say so, or a short
              // query looks like a broken search rather than a rule.
              final String message;
              if (typed.isEmpty) {
                message = 'Search for someone by their username';
              } else if (typed.replaceFirst('@', '').length <
                  kMinUsernameSearch) {
                message =
                    'Keep typing. Usernames are searched from '
                    '$kMinUsernameSearch letters.';
              } else {
                message = 'No users found';
              }
              return Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 32.w),
                  child: Text(message, textAlign: TextAlign.center),
                ),
              );
            }

            return ListView.builder(
              itemCount: response.data?.data?.length,
              itemBuilder: (context, index) {
                final data = response.data?.data?[index];
                return Container(
                  margin: EdgeInsets.only(bottom: 8.h, left: 16.w, right: 16.w),
                  padding: EdgeInsets.all(10.sp),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AvatarCircle(
                        url: data?.avatar,
                        firstName: data?.fullName,
                        size: 70.w,
                      ),
                      UIHelper.horizontalSpace(12.w),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              data?.fullName ?? "",
                              style: TextFontStyle.headline16w500CFFFFFFPoppins
                                  .copyWith(
                                    color:
                                        Theme.of(context).colorScheme.onSurface,
                                  ),
                            ),
                            UIHelper.verticalSpace(4.h),
                            Text(
                              data?.username ?? "",
                              style: TextFontStyle.headline16w400CFFFFFFPoppins
                                  .copyWith(
                                    fontSize: 12.sp,
                                    color:
                                        Theme.of(
                                          context,
                                        ).colorScheme.onSurfaceVariant,
                                  ),
                            ),
                            // if (data?.isFriend != true)
                            UIHelper.verticalSpace(8.h),
                            if (data?.isFriend != true &&
                                data?.isRequestSent != true)
                              // Marked on the FIRST result only: finding
                              // someone is not adding them, and nothing here
                              // said a request has to be accepted before you
                              // can send anything. Someone could reasonably
                              // walk away thinking they were done.
                              _maybeMarkSendRequest(
                                index: index,
                                child: CustomButton(
                                  // Disable (greys out) while the request is in
                                  // flight so a double-tap can't send twice.
                                  onTap:
                                      _sendingRequestIds.contains(data?.id)
                                          ? null
                                          : () {
                                            setState(
                                              () => _sendingRequestIds.add(
                                                data!.id!,
                                              ),
                                            );
                                            sendRequestRx
                                                .sendRequest(id: data!.id!)
                                                .waitingForSuccess()
                                                .then((success) {
                                                  if (!mounted) return;
                                                  setState(
                                                    () => _sendingRequestIds
                                                        .remove(data.id!),
                                                  );
                                                  if (success) {
                                                    ToastUtil.showSuccessMessage(
                                                      "Friend request sent",
                                                    );
                                                    // Re-run the search so this
                                                    // row flips to "Requested"
                                                    // immediately (its state comes
                                                    // from the search response,
                                                    // not the request list).
                                                    _runSearch(
                                                      _searchController.text,
                                                    );
                                                  }
                                                });
                                          },
                                  btnName:
                                      _sendingRequestIds.contains(data?.id)
                                          ? "Sending…"
                                          : "Send Request",
                                  height: 30.h,
                                ),
                              ),

                            if (data?.isFriend == true)
                              CustomButton(
                                onTap: () {
                                  getInboxMessageRx
                                      .getInboxMessage(id: data!.id!)
                                      .waitingForSuccess()
                                      .then((success) {
                                        NavigationService.openChat(
                                          Routes.inboxRoute,
                                          {
                                            'id': data.id,
                                            'roomId': getInboxMessageRx.roomId,
                                            'name': data.fullName ?? "",
                                            'image': data.avatar ?? "",
                                          },
                                        );
                                      });
                                },
                                btnName: "Message",
                                height: 30.h,
                              ),

                            if (data?.isRequestSent == true)
                              CustomButton(
                                onTap: () {
                                  cancelRequestRx
                                      .cancelRequest(id: data!.id!)
                                      .waitingForSuccess()
                                      .then((success) {
                                        if (success) {
                                          // Re-run the search so this row's
                                          // button flips back to "Send Request"
                                          // immediately.
                                          _runSearch(_searchController.text);
                                        }
                                      });
                                },
                                // Reads as an already-sent status; the ✕ is the
                                // affordance to cancel the pending request.
                                btnName: "Requested  ✕",
                                height: 30.h,
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          } else {
            return const SizedBox.shrink();
          }
        },
      ),
    );
  }
}

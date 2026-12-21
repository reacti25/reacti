import 'package:reacti_app/common_widget/empty_state.dart';
import 'package:reacti_app/features/navigation/presentation/navigation_screen.dart';
import 'package:reacti_app/features/tour/first_run_tour.dart';
import 'package:reacti_app/common_widget/person_row.dart';
import 'package:reacti_app/common_widget/pill_button.dart';
import 'package:reacti_app/helpers/feedback_service.dart';
import 'package:reacti_app/helpers/loading_helper.dart';
import 'package:reacti_app/helpers/toast.dart';
import 'package:reacti_app/networks/api_access.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../model/get_request_response.dart';

/// A screen that lists the current user's incoming friend requests.
///
/// Subscribes to [GetRequestRx] and renders each pending request as a
/// [PersonRow] with the requester's avatar, name and username, a lime Accept
/// and a quiet grey Decline.
class RequestsScreen extends StatefulWidget {
  /// Creates the friend-requests screen.
  const RequestsScreen({super.key});

  @override
  State<RequestsScreen> createState() => _RequestsScreenState();
}

/// State for [RequestsScreen]; rebuilds reactively from the request stream.
class _RequestsScreenState extends State<RequestsScreen> {
  /// Accepts the request from user [id], then refreshes both lists so the
  /// person moves from Requests to Friends.
  void _accept(int id) {
    acceptRequestRx.acceptRequest(id: id).waitingForSuccess().then((success) {
      if (success) {
        ToastUtil.showSuccessMessage("Request accepted");
        getRequestRx.getRequest();
        getFriendListRx.getFriendList();
      }
    });
  }

  /// Declines the request from user [id], then refreshes the list so the row
  /// goes away.
  void _decline(int id) {
    declineRequestRx.declineRequest(id: id).waitingForSuccess().then((success) {
      if (success) getRequestRx.getRequest();
    });
  }

  /// Builds the request list from the latest [GetRequestRx] stream value.
  ///
  /// Shows a spinner while waiting, an empty-state message when there are no
  /// requests, and a list of [PersonRow]s with a lime Accept and a quiet
  /// Decline otherwise.
  @override
  Widget build(BuildContext context) {
    return StreamBuilder(
      stream: getRequestRx.getRequestStream,
      builder: (context, asyncSnapshot) {
        if (asyncSnapshot.connectionState == ConnectionState.waiting) {
          return Center(child: CircularProgressIndicator());
        } else if (asyncSnapshot.hasData) {
          GetRequestResponse response = asyncSnapshot.data;
          final requests = response.data?.requests ?? [];

          return Scaffold(
            body:
                requests.isEmpty
                    ? EmptyState(
                      icon: Icons.notifications_none_rounded,
                      title: 'No friend requests',
                      message: 'When someone adds you, you will see it here.',
                      actions: [
                        EmptyState.mainAction(
                          context,
                          key: const Key('requests-empty-action'),
                          label: 'Find friends',
                          onPressed:
                              () => NavigationScreen.goToTab?.call(
                                FirstRunTour.friendsTabIndex,
                              ),
                        ),
                      ],
                    )
                    : ListView.builder(
                      shrinkWrap: true,
                      physics: BouncingScrollPhysics(),
                      itemCount: requests.length,
                      itemBuilder: (context, index) {
                        final person = requests[index].person;
                        return PersonRow(
                          avatarUrl: person?.avatar,
                          name: person?.firstName ?? "",
                          handle: person?.username,
                          showDivider: index != requests.length - 1,
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              PillButton.primary(
                                label: 'Accept',
                                onPressed: () {
                                  FeedbackService.confirmed();
                                  _accept(person!.id!);
                                },
                              ),
                              SizedBox(width: 8.w),
                              PillButton.quiet(
                                label: 'Decline',
                                onPressed: () => _decline(person!.id!),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
          );
        } else {
          return SizedBox.shrink();
        }
      },
    );
  }
}

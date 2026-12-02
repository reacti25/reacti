import 'package:reacti_app/constants/text_font_style.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../../common_widget/person_row.dart';
import '../../../common_widget/pill_button.dart';
import '../../../common_widget/segmented_tab_bar.dart';
import '../../../helpers/loading_helper.dart';
import '../../../theme/app_theme.dart';
import '../../../networks/api_access.dart';
import '../../friends/model/get_request_response.dart';
import '../../friends/presentation/requests_widget.dart';

/// Screen presenting incoming and outgoing friend requests in two tabs.
///
/// A [SegmentedTabBar] switches between them. The "Friend requests" tab
/// delegates to [RequestsScreen]; the "Sent requests" tab
/// ([_SentRequestsList]) streams outgoing requests and allows cancelling them.
class RequestScreen extends StatefulWidget {
  /// Creates the requests screen.
  const RequestScreen({super.key});

  @override
  State<RequestScreen> createState() => _RequestScreenState();
}

/// State for [RequestScreen]; preloads both request lists and builds the tabs.
class _RequestScreenState extends State<RequestScreen> {
  /// Loads both the sent and received request lists when the screen opens.
  @override
  void initState() {
    getSentRequestRx.getSentRequestList();
    getRequestRx.getRequest();
    super.initState();
  }

  /// Builds the scaffold: a [DefaultTabController] with "Friend requests" and
  /// "Sent requests" tabs.
  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            "Requests",
            style: TextFontStyle.headline20w600CFFFFFFPoppins.copyWith(
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        ),
        body: Padding(
          padding: EdgeInsets.only(top: 8.h),
          child: Column(
            children: [
              // Only the control is inset: the lists run edge to edge and
              // inset their own rows.
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 16.w),
                child: SegmentedTabBar(
                  labels: const ['Friend requests', 'Sent requests'],
                ),
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    Padding(
                      padding: EdgeInsets.only(top: 8.h),
                      child: RequestsScreen(),
                    ),
                    const _SentRequestsList(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The "Sent requests" tab: requests you sent that are still pending, each a
/// [PersonRow] with a quiet Cancel that withdraws it.
class _SentRequestsList extends StatelessWidget {
  const _SentRequestsList();

  /// Withdraws the request sent to user [id], then refreshes the list.
  void _cancel(int id) {
    cancelRequestRx.cancelRequest(id: id).waitingForSuccess().then((success) {
      if (success) getSentRequestRx.getSentRequestList();
    });
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder(
      stream: getSentRequestRx.getSentRequestStream,
      builder: (context, asyncSnapshot) {
        if (asyncSnapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (!asyncSnapshot.hasData) return const SizedBox.shrink();
        final GetRequestResponse response = asyncSnapshot.data;
        final requests = response.data?.requests ?? [];
        if (requests.isEmpty) {
          return Center(
            child: Text(
              "You haven't sent any request",
              style: TextFontStyle.headline14w500CFFFFFFPoppins.copyWith(
                color: context.reacti.textSecondary,
              ),
            ),
          );
        }
        return ListView.builder(
          padding: EdgeInsets.only(top: 8.h),
          physics: const BouncingScrollPhysics(),
          itemCount: requests.length,
          itemBuilder: (context, index) {
            final person = requests[index].person;
            return PersonRow(
              avatarUrl: person?.avatar,
              name: person?.firstName ?? "",
              handle: person?.username,
              showDivider: index != requests.length - 1,
              trailing: PillButton.quiet(
                label: 'Cancel',
                onPressed: () => _cancel(person!.id!),
              ),
            );
          },
        );
      },
    );
  }
}

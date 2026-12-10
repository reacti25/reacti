import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:reacti_app/common_widget/custom_button.dart';
import 'package:reacti_app/common_widget/custom_form_field.dart';
import 'package:reacti_app/helpers/ui_helpers.dart';
import 'package:reacti_app/theme/app_theme.dart';

import '../data/report_user_api.dart';

/// Screen for reporting another user.
///
/// The reporter picks one reason, may add a few words, and sends. The screen
/// then says thanks in place, or shows why the report did not go through and
/// keeps what was entered so it can be sent again.
class ReportScreen extends StatefulWidget {
  /// Creates the report screen for the user [id], shown as [name].
  ///
  /// [api] defaults to the real [ReportUserApi]; tests pass a fake.
  const ReportScreen({
    super.key,
    required this.id,
    required this.name,
    this.api = const ReportUserApi(),
  });

  /// Id of the user being reported.
  final int id;

  /// Display name of the user being reported.
  final String name;

  /// The data source the report is sent through.
  final ReportUserApi api;

  /// The reasons offered, in the order shown. The chosen one is sent to the
  /// server as it is written here.
  static const List<String> reasons = [
    'Harassment or abuse',
    'Spam',
    'Pretending to be someone else',
    'Inappropriate or harmful content',
    'Something else',
  ];

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

/// State for [ReportScreen]: the chosen reason, the optional details and
/// where the request stands.
class _ReportScreenState extends State<ReportScreen> {
  /// Controller backing the optional "tell us more" field.
  final _details = TextEditingController();

  /// The chosen reason, or `null` until one is picked.
  String? _reason;

  /// Whether the report is on its way; the button is off meanwhile.
  bool _sending = false;

  /// Whether the server accepted the report; the screen then says thanks.
  bool _sent = false;

  /// Why the last attempt failed, or `null`.
  String? _error;

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  /// Sends the report and moves to the thanks state, or shows the failure.
  Future<void> _send() async {
    final reason = _reason;
    if (reason == null || _sending) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    final error = await widget.api.report(
      userId: widget.id,
      reason: reason,
      description: _details.text,
    );
    if (!mounted) return;
    setState(() {
      _sending = false;
      _error = error;
      _sent = error == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Report ${widget.name}')),
      body: SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 16.h),
        child: _sent ? _buildThanks(context) : _buildForm(context),
      ),
    );
  }

  /// The form: reasons, optional details, what reporting does, and Send.
  Widget _buildForm(BuildContext context) {
    final reacti = context.reacti;
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Why are you reporting ${widget.name}?', style: text.titleMedium),
        UIHelper.verticalSpace(8.h),
        RadioGroup<String>(
          groupValue: _reason,
          onChanged: (value) => setState(() => _reason = value),
          child: Column(
            children: [
              for (final reason in ReportScreen.reasons)
                RadioListTile<String>(
                  contentPadding: EdgeInsets.zero,
                  activeColor: reacti.brandAccent,
                  title: Text(reason),
                  value: reason,
                ),
            ],
          ),
        ),
        UIHelper.verticalSpace(12.h),
        Text('Tell us more (optional)', style: text.titleMedium),
        UIHelper.verticalSpace(8.h),
        CustomFormField(
          minLine: 3,
          maxline: 6,
          controller: _details,
          hintText: 'What happened?',
          textInputAction: TextInputAction.newline,
        ),
        UIHelper.verticalSpace(12.h),
        Text(
          'Reporting also removes ${widget.name} from your friends.',
          style: text.bodyMedium?.copyWith(color: reacti.textSecondary),
        ),
        UIHelper.verticalSpace(24.h),
        if (_error != null) ...[
          Text(
            _error!,
            key: const Key('report-error'),
            style: text.bodyMedium?.copyWith(color: reacti.error),
          ),
          UIHelper.verticalSpace(12.h),
        ],
        CustomButton(
          // Off until a reason is picked, and while the report is on its way.
          onTap: _reason == null || _sending ? null : _send,
          btnName: _sending ? 'Sending...' : 'Send report',
        ),
      ],
    );
  }

  /// What the screen shows once the report went through.
  Widget _buildThanks(BuildContext context) {
    final reacti = context.reacti;
    final text = Theme.of(context).textTheme;
    return Column(
      key: const Key('report-thanks'),
      children: [
        UIHelper.verticalSpace(48.h),
        Icon(
          Icons.check_circle_rounded,
          size: 56.sp,
          color: reacti.brandAccent,
        ),
        UIHelper.verticalSpace(16.h),
        Text('Thanks for telling us', style: text.titleLarge),
        UIHelper.verticalSpace(8.h),
        Text(
          "We'll look into it. ${widget.name} is no longer in your friends.",
          textAlign: TextAlign.center,
          style: text.bodyMedium?.copyWith(color: reacti.textSecondary),
        ),
        UIHelper.verticalSpace(32.h),
        CustomButton(onTap: () => Navigator.of(context).pop(), btnName: 'Done'),
      ],
    );
  }
}

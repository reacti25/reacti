import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../../../../networks/dio/dio.dart';
import '../../../../networks/endpoints.dart';

/// Whether [username] (with or without its "@") already fits the @name
/// rules' shape, so it needs no "Choose your @name" nudge. The server
/// checks everything else (taken, reserved, how often).
bool isGoodUsername(String? username) {
  final n = (username ?? '').replaceFirst('@', '');
  return n.length >= 3 &&
      n.length <= 20 &&
      RegExp(r'^[a-z][a-z0-9._]*$').hasMatch(n) &&
      !n.endsWith('.') &&
      !n.contains('..');
}

/// Saves [name] as my @name: null on success, else the reason to show.
Future<String?> saveUsername(String name) async {
  try {
    await postHttp(EndPoints.updateUsername(), {'username': name});
    return null;
  } on DioException catch (e) {
    final data = e.response?.data;
    return data is Map && data['message'] is String
        ? data['message'] as String
        : "Couldn't save. Try again.";
  } catch (_) {
    return "Couldn't save. Try again.";
  }
}

/// "Choose your @name": the rules in one line, the server's reason when it
/// says no. Returns the saved name ("@dana"), or null when closed.
Future<String?> showChooseUsername(
  BuildContext context, {
  required String current,
  Future<String?> Function(String name)? save,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _ChooseUsernameDialog(current: current, save: save),
  );
}

class _ChooseUsernameDialog extends StatefulWidget {
  const _ChooseUsernameDialog({required this.current, this.save});

  final String current;
  final Future<String?> Function(String name)? save;

  @override
  State<_ChooseUsernameDialog> createState() => _ChooseUsernameDialogState();
}

class _ChooseUsernameDialogState extends State<_ChooseUsernameDialog> {
  late final _field = TextEditingController(
    text: widget.current.replaceFirst('@', ''),
  );
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _field.text.trim().toLowerCase().replaceFirst('@', '');
    setState(() => _saving = true);
    final error = await (widget.save ?? saveUsername)(name);
    if (!mounted) return;
    if (error == null) return Navigator.of(context).pop('@$name');
    setState(() {
      _saving = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Choose your @name'),
      content: TextField(
        key: const Key('username-field'),
        controller: _field,
        autofocus: true,
        autocorrect: false,
        decoration: InputDecoration(
          prefixText: '@',
          helperText: '3 to 20: small letters, numbers, . and _',
          helperMaxLines: 2,
          errorText: _error,
          errorMaxLines: 3,
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          key: const Key('username-save'),
          onPressed: _saving ? null : _submit,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

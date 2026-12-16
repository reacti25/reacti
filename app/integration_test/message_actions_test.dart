// The long-press message menu on a device, against the throwaway test server:
// reply, edit, forward to the group, and delete for everyone, each checked on
// the other person's side of the server. Driven by the testing lab
// (.github/workflows/testing-lab.yml).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:reacti_app/features/chat/presentation/forward_picker_screen.dart';
import 'package:reacti_app/features/chat/presentation/widget/message_edit_bar.dart';
import 'package:reacti_app/main.dart' as app;
import 'package:reacti_app/networks/endpoints.dart' as endpoints;

import 'support/app_session.dart';
import 'support/chat.dart';
import 'support/e2e_api.dart';
import 'support/wait.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('reply, edit, forward and delete a message', (tester) async {
    final bravo = await E2eUser.login(endpoints.url, userBEmail);
    final alpha = await E2eUser.login(endpoints.url, userAEmail);
    final groupId = await bravo.groupId(smokeGroupName);
    Future<List<Map<String, dynamic>>> bravoSees() =>
        bravo.conversation(alpha.id);

    await bravo.sendText(alpha.id, 'please reply');
    await startLoggedIn(tester, app.main, userAEmail);
    await pumpUntilFound(tester, find.text('Smoke Bravo'));
    await tester.tap(find.text('Smoke Bravo'));

    await pickAction(tester, 'please reply', 'Reply');
    await sendInChat(tester, 'this is a reply');
    final original = (await bravoSees()).firstWhere(
      (m) => m['text'] == 'please reply',
    );
    await waitFor(
      () async => (await bravoSees()).any(
        (m) =>
            m['text'] == 'this is a reply' &&
            (m['reply_to'] as Map?)?['id'] == original['id'],
      ),
      what: 'the reply, quoting the message, to reach smoke-b',
      tester: tester,
    );

    await pickAction(tester, 'this is a reply', 'Forward');
    final group = find.descendant(
      of: find.byType(ForwardPickerScreen),
      matching: find.text(smokeGroupName),
    );
    await pumpUntilFound(tester, group);
    await tester.tap(group);
    await pumpUntilFound(tester, find.text('Send (1)'));
    await tester.tap(find.text('Send (1)'));
    await waitFor(
      () async => (await bravo.groupMessages(groupId)).any(
        (m) => m['text'] == 'this is a reply' && m['sender_id'] == alpha.id,
      ),
      what: 'the forwarded message to reach the group',
      tester: tester,
    );

    await pickAction(tester, 'this is a reply', 'Delete');
    // The delete sheet slides up: a tap mid-way misses the row.
    await pumpUntilFound(tester, find.text('Delete for everyone'));
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Delete for everyone'));
    await waitFor(
      () async =>
          !(await bravoSees()).any((m) => m['text'] == 'this is a reply'),
      what: 'the message to be deleted for smoke-b too',
      tester: tester,
    );

    await sendInChat(tester, 'tpyo here');
    await pickAction(tester, 'tpyo here', 'Edit');
    final editField = find.descendant(
      of: find.byType(MessageEditBar),
      matching: find.byType(TextField),
    );
    await pumpUntilFound(tester, editField);
    String editText() => tester.widget<TextField>(editField).controller!.text;
    // The phone's keyboard attaches while the edit bar slides up and can hand
    // the old text back over what the test typed (lab run 49116792671 sent
    // "tpyo here" as the edit), so type until the field keeps the new text.
    // The pause also lets the bar settle: a tap mid-slide misses the button.
    for (var i = 0; i < 5 && editText() != 'typo fixed'; i++) {
      await tester.enterText(editField, 'typo fixed');
      await tester.pump(const Duration(seconds: 1));
    }
    expect(editText(), 'typo fixed');
    await tester.tap(find.byIcon(Icons.check_circle));
    await waitFor(
      () async => (await bravoSees()).any((m) => m['text'] == 'typo fixed'),
      what: 'the edited text to reach smoke-b',
      tester: tester,
    );
    // An edited message keeps its menu.
    await pickAction(tester, 'typo fixed', 'Details');
    await letPopupsFinish(tester);
  });
}

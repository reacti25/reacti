// Starts the real app for a device test and logs it in, past the first-run
// screens. Call once per test file: main() registers singletons.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_storage/get_storage.dart';
import 'package:reacti_app/constants/app_constants.dart';

import 'e2e_api.dart';
import 'wait.dart';

/// Marks the first-run screens and coach marks as seen, so the test goes from
/// login straight to the chats. Each has its own unit tests; here they would
/// only catch the taps.
Future<void> skipFirstRunScreens() async {
  await GetStorage.init();
  final storage = GetStorage();
  for (final key in [
    kKeyDemoSeen,
    kKeyTourSeen,
    kKeyTourFirstChatSeen,
    kKeyTourAttachSeen,
    kKeyTourSealedSeen,
    kKeyTourSentMediaSeen,
    kKeyTourAddFriendSeen,
    kKeyTourSendRequestSeen,
    kKeyTourInviteSeen,
    kKeyTourOneTimeSeen,
    kKeyTourOneTimeReceivedSeen,
    kKeyOneTimeExplained,
    kKeyCamMicPrimerShown,
  ]) {
    await storage.write(key, true);
  }
  await storage.write(kKeyIsFirstTime, false);
  // Fresh-install questions a robot cannot answer: the paste check for a
  // copied invite (iPhone asks "Allow Paste") and the notifications offer
  // after the first send. Both have their own tests.
  await storage.write(kKeyInviteClipboardChecked, true);
  await storage.write(kKeyPushPrimerDue, false);
}

/// Logs into the app's login screen as [email], with the seeded password
/// unless [password] is given.
Future<void> logIn(
  WidgetTester tester,
  String email, {
  String password = e2ePassword,
}) async {
  await pumpUntilFound(tester, find.text('Sign In'));
  // By hint, not position: right after a screen closes (the password reset)
  // its fields are still sliding out and "the first field" can be one of
  // them, leaving Email empty (iPhone lab, 2026-12-08). Let it finish first.
  final emailField = find.widgetWithText(TextFormField, 'Email Address');
  await pumpUntilFound(tester, emailField);
  await tester.pump(const Duration(seconds: 1));
  await tester.enterText(emailField, email);
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Password'),
    password,
  );
  // The iPhone's on-screen keyboard covers the button: put it away first.
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pump(const Duration(seconds: 1));
  await tester.ensureVisible(find.text('Sign In'));
  await tester.pump(const Duration(milliseconds: 500));
  await tester.tap(find.text('Sign In'));
}

/// Starts the app with [appMain] and logs in as [email].
Future<void> startLoggedIn(
  WidgetTester tester,
  void Function() appMain,
  String email,
) async {
  await skipFirstRunScreens();
  appMain();
  await logIn(tester, email);
}

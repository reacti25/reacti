// Guards the invite Universal Link against re-opening itself.
//
// The bug this file exists for: tapping an invite link with Reacti installed
// made the app open, close and reopen until the phone was unusable. Two things
// fed it — iOS re-delivering the same link on every foreground, and
// `app_links` replaying the cold-start link on the stream as well as returning
// it from getInitialLink — so the same code arrived over and over.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reacti_app/constants/app_constants.dart';
import 'package:reacti_app/features/invite/data/invite_deep_links.dart';
import 'package:reacti_app/helpers/di.dart';

import '../../support/test_storage.dart';

void main() {
  setUp(InviteDeepLinks.resetForTest);

  group('codeFrom', () {
    test('pulls the code out of a real invite link', () {
      expect(
        InviteDeepLinks.codeFrom(Uri.parse('https://reacti.io/i/AbC123')),
        'AbC123',
      );
    });

    test('still matches once the page has stamped itself web-handled', () {
      // The landing page appends ?web=1 so the AASA exclusion can stop a
      // browser reload bouncing back into the app. A user who taps that
      // stamped link from elsewhere should still land on the connect screen,
      // so the query must not defeat the match.
      expect(
        InviteDeepLinks.codeFrom(Uri.parse('https://reacti.io/i/AbC123?web=1')),
        'AbC123',
      );
    });

    test('staging and production hosts both work', () {
      expect(
        InviteDeepLinks.codeFrom(
          Uri.parse('https://staging.reacti.io/i/xyz789'),
        ),
        'xyz789',
      );
    });

    test('a link that carries no invite code is ignored', () {
      expect(InviteDeepLinks.codeFrom(Uri.parse('https://reacti.io/')), isNull);
      expect(
        InviteDeepLinks.codeFrom(Uri.parse('https://reacti.io/about')),
        isNull,
      );
      // No code at all after /i/ — must not match an empty string.
      expect(
        InviteDeepLinks.codeFrom(Uri.parse('https://reacti.io/i/')),
        isNull,
      );
    });
  });

  group('isInviteHost', () {
    test('accepts reacti.io and its subdomains over https', () {
      for (final link in [
        'https://reacti.io/i/abc123',
        'https://staging.reacti.io/i/abc123',
        'https://REACTI.io/i/abc123',
      ]) {
        expect(InviteDeepLinks.isInviteHost(Uri.parse(link)), isTrue);
      }
    });

    test('refuses look-alike domains, other hosts and plain http', () {
      for (final link in [
        'https://evilreacti.io/i/abc123',
        'https://reacti.io.example.com/i/abc123',
        'https://example.com/reacti.io/i/abc123',
        'http://reacti.io/i/abc123',
        'reacti.io/i/abc123',
      ]) {
        expect(
          InviteDeepLinks.isInviteHost(Uri.parse(link)),
          isFalse,
          reason: link,
        );
      }
    });
  });

  group('an invite survives signing up', () {
    String? clip;
    String? referrer;
    var reads = 0;

    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      await initTestGetStorage();
      for (final k in [
        kKeyPendingInvite,
        kKeyInviteClipboardChecked,
        kKeyIsLoggedIn,
      ]) {
        await appData.remove(k);
      }
      reads = 0;
      referrer = null;
      InviteDeepLinks.readPlayReferrer = () async => referrer;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.hasStrings') {
              return {'value': clip != null};
            }
            if (call.method == 'Clipboard.getData') {
              reads++;
              return {'text': clip};
            }
            return null;
          });
    });

    test('the first open keeps an invite link the page copied', () async {
      clip = 'https://reacti.io/i/abc123';
      await InviteDeepLinks.checkInstallOnce();
      expect(appData.read(kKeyPendingInvite), 'abc123');
    });

    test("Google Play's install referrer wins over the clipboard", () async {
      referrer = 'invite=play42';
      clip = 'https://reacti.io/i/abc123';
      await InviteDeepLinks.checkInstallOnce();
      expect(appData.read(kKeyPendingInvite), 'play42');
      expect(reads, 0);
    });

    test('an ordinary Play install falls back to the clipboard', () async {
      referrer = 'utm_source=google-play&utm_medium=organic';
      clip = 'https://reacti.io/i/abc123';
      await InviteDeepLinks.checkInstallOnce();
      expect(appData.read(kKeyPendingInvite), 'abc123');
    });

    test('it looks only once', () async {
      clip = 'https://reacti.io/i/abc123';
      await InviteDeepLinks.checkInstallOnce();
      await InviteDeepLinks.checkInstallOnce();
      expect(reads, 1);
    });

    test('not when signed in, and only a reacti.io invite counts', () async {
      clip = 'https://reacti.io/i/abc123';
      await appData.write(kKeyIsLoggedIn, true);
      await InviteDeepLinks.checkInstallOnce();
      expect(reads, 0);

      await appData.remove(kKeyIsLoggedIn);
      await appData.remove(kKeyInviteClipboardChecked);
      clip = 'https://evil.example/i/abc123';
      await InviteDeepLinks.checkInstallOnce();
      expect(appData.read(kKeyPendingInvite), isNull);
    });

    test('a look-alike domain on the clipboard is not an invite', () async {
      clip = 'https://evilreacti.io/i/abc123';
      await InviteDeepLinks.checkInstallOnce();
      expect(appData.read(kKeyPendingInvite), isNull);
    });

    test('a kept invite is shown once, after signing in', () async {
      await appData.write(kKeyPendingInvite, 'abc123');
      await appData.write(kKeyIsLoggedIn, true);
      InviteDeepLinks.resumePending();
      expect(appData.read(kKeyPendingInvite), isNull);
    });
  });
}

---
name: flutter-mobile-security
description: Security rules for the Reacti Flutter app (app/). Covers what may and may not ship inside the binary (--dart-define, String.fromEnvironment, PostHog/Sentry/Pusher client keys versus server secrets), token storage in AuthTokenStore (flutter_secure_storage, not GetStorage), TLS (no overrides), logging and analytics redaction, secure_screen for one-time media, invite deep links, camera/microphone permissions and their copy, and dependency risk. Load when code touches tokens, login, networking, logging, analytics, permissions, deep links, Info.plist, AndroidManifest.xml or pubspec.yaml.
---

# Mobile security for the Reacti app

Load `clean-code-standards` first; its "Secrets hygiene" section is binding. This
skill is the app-side detail. Every finding you report gets a label: **Critical**
(fix before anything ships), **Warning** (fix soon, or record why not), **Note**.

## 1. What ships inside the app binary

Anything in Dart source, an asset, `Info.plist`, `AndroidManifest.xml`, or passed as
`--dart-define` (read with `String.fromEnvironment`) is readable by anyone who
downloads the app. Obfuscation, splitting a string, a bundled `.env` asset or a
`kReleaseMode` branch do not change that.

* **Fine to ship (public by design):** the API base URL, the Pusher app key in
  `lib/features/chat/data/realtime_config.dart` (a client broadcast key, not the
  server secret), the PostHog project key and Sentry DSN (write-only ingestion keys),
  Firebase client config in `firebase_options.dart` (identifiers, protected by key
  restrictions on Google's side), feature-flag overrides (`flag.<key>`). CI passes some
  of these from GitHub secrets only to keep them out of the repo.
* **Never in the app (Critical):** anything that grants read, write or admin access
  on a server: the Reverb/Pusher app secret, the JWT secret, Firebase service-account
  JSON, Resend or other mail keys, database credentials, store signing keys. If a
  feature seems to need one, the fix is a backend endpoint that does the privileged
  work after checking the user's token, not a cleverer way to hide the key.
* Treat values like `ANALYTICS_HASH_SALT` as recoverable from the binary; do not
  build anything that depends on them staying secret.
* Repo hygiene: nothing under `.local-secrets/`, no real `.env`, no service-account
  `*.json`. The "Secret scan" required check (gitleaks) catches some; it also flags
  innocent text shaped like `key: word` in workflows, so word those differently.
* Never ask Achia to paste a secret; private values go in with `gh secret set`.

## 2. Tokens and stored data

* The access token lives in `AuthTokenStore` (`lib/networks/auth_token_store.dart`):
  Keychain on iOS, Keystore-backed storage on Android, mirrored in memory for
  synchronous reads. Any new credential (a refresh token, a session key) goes through
  the same kind of store, never GetStorage.
* GetStorage (`appData`) is a plaintext JSON file: preferences and non-credential ids
  only.
* Logging out and a 401 both run `totalDataClean()` (`lib/networks/stream_cleaner.dart`),
  which clears the token, the stored ids, the in-memory chat pages and the Dio
  `Bearer` header. Anything new you persist about a user must be cleared there too,
  with a test.
* Tests: `initTestSecureStorage()` and `initTestGetStorage()` in
  `test/support/test_storage.dart`.
* `android:allowBackup` is not set in `app/android/app/src/main/AndroidManifest.xml`,
  so Android's default (backups allowed) applies. Changing it changes what users get
  back on a new phone: raise it with Achia as a decision, do not flip it on the side.

## 3. Network

* HTTPS only. Never install an `HttpOverrides`, set `badCertificateCallback`, or
  disable certificate checks (Critical). `test/no_tls_override_test.dart` guards it;
  the old `MyHttpOverrides` was removed and must not come back.
* The only plain-http exception is debug builds talking to the lab server on the
  phone's loopback address (`app/android/app/src/debug/res/xml/network_security_config.xml`,
  127.0.0.1 and localhost only). Never widen it or copy it into `src/main`.
* Change environments with `--dart-define=BASE_URL=...`, never by editing
  `lib/networks/endpoints.dart` (its fallback is production).
* Certificate pinning is not used today. Adding it can lock every installed app out
  when a certificate rotates (Cloudflare fronts the domain): that is a decision for
  Achia with a rotation plan, not a drive-by change.
* Authorisation is the server's job: every endpoint checks the JWT. Hiding a button
  in the app is a convenience, never the protection.

## 4. Logs, crash reports, analytics

* Never log tokens, passwords, OTPs, full request or response bodies, headers, emails
  or phone numbers. The Dio logger redacts known keys (`redactedKeys` in
  `lib/networks/dio/log.dart`); add a key there when you add a sensitive field.
* Use `log()` from `dart:developer` gated on `kDebugMode`; never commit `print()`.
* Show users fixed messages; never put `e.toString()` from a server or exception into
  the UI.
* Sentry runs with `sendDefaultPii = false` (`lib/analytics/analytics_bootstrap.dart`);
  keep it. Do not attach user content to breadcrumbs or extras.
* Analytics properties pass an allowlist (`eventAllowlist` in
  `lib/analytics/analytics_service.dart`) and user ids are hashed. New events add only
  metadata (counts, durations, outcomes), never message text, media URLs or names.

## 5. Camera, microphone and the patent flow

The app records the recipient's front camera silently when they open sealed media.
That makes camera code the most privacy-sensitive code in the repo.

* Recording starts only from the sealed-card tap path after mark-viewed succeeds
  (see the patent tests in `flutter-testing`). Never add another path that turns on
  the camera or microphone without a visible user action.
* Respect refusal: if camera or microphone permission is denied, the app degrades and
  says why (the `camera_refused` journey proves it); it never loops prompts. iOS asks
  only once, so every dead end needs an "Open Settings" route.
* Permission copy lives in `app/ios/Runner/Info.plist` (`NSCameraUsageDescription`,
  `NSMicrophoneUsageDescription`, and the rest). It is user-facing (no long dashes)
  and, for camera and microphone, it is consent and disclosure wording: Achia and the
  lawyer decide it. Propose; do not change it on your own.
* Reaction clips and media are user content: do not cache them in shared or public
  folders, and do not log their URLs.

## 6. One-time media and screenshots

`SecureScreen` (`lib/helpers/secure_screen.dart`) blocks screenshots while one-time
media is visible: `FLAG_SECURE` on Android (`MainActivity.kt`), a secure layer on iOS,
which also reports screenshot attempts. It is counted: every `hold()` needs a matching
`release()` (in `dispose`), or screenshots stay blocked app-wide. Tests swap the
`secureScreen` global and call `debugScreenshot()`.

## 7. Deep links and incoming data

* Invite links (`https://<host>/i/{code}`) are handled by `InviteDeepLinks`
  (`lib/features/invite/data/invite_deep_links.dart`) through `app_links`. Flutter's
  own deep linking stays OFF on both platforms (`test/deep_linking_config_test.dart`).
* Treat every link, push payload and realtime event as untrusted: validate the
  shape, never use it to build a URL to an arbitrary host, never act (send, accept,
  delete) without the user confirming in the UI. Look ids up through the API, which
  checks permissions.
* Each app build claims only its own invite host (CI "Check each app claims only its
  own invite host"); staging and production must not both claim both.

## 8. Dependencies and permissions

* Adding or upgrading a package downloads third-party code that runs with the app's
  camera, contacts and network access: ask Achia first (RULES.md rule 21). Before
  proposing one, check the publisher, recent maintenance, and whether something already
  in `pubspec.lock` does the job.
* Watch for look-alike names (`flutter-secure-storage` versus `flutter_secure_storage`).
* Plugins merge permissions into the Android app; CI's "Check merged permissions" job
  diffs the built APK against `app/android/permissions.allowlist`. A new permission is a
  reviewed decision, not a file to update quietly. Apply the same thinking to new
  `*UsageDescription` keys in `Info.plist`.
* Every pin or ignored advisory carries a comment saying why and when to revisit.
* Random values that protect something (ids others must not guess) use
  `Random.secure()`; plain `Random()` is fine for analytics session ids and jitter.

## Related skills

* Reviewing a whole branch diff or PR for security: `security-diff-review`.
* Android manifest, exported components, Play disclosures: `android-app-health`.
* Info.plist usage strings, privacy manifest, App Review: `ios-release-health`.

## Reacti rules that override general advice

* Report a security problem in plain words to Achia; do not "fix" it by touching
  production servers, rotating live keys, or changing store settings yourself.
* Branch, testing lab, Achia's yes before develop, staging confirmed before production.
* Security fixes that change an API shape still follow app-first release order.

Source: Adapted from VeryGoodOpenSource/vgv-ai-flutter-plugin plugin/skills/static-security (SKILL.md, references/supply-chain.md) @ bebd978 (MIT); changes: tailored to Reacti.

# Google Play policy check before a submission (Reacti)

A read-only review to run before a Play upload or a Play Console form change.
It produces a short report for Achia in plain words. It changes nothing in
Play Console: the forms and the release button are hers.

Ground rules for findings (keeps the report honest):

- **Presume compliance unless there is visible evidence.** Every
  "critical" or "important" finding cites the file and line, or the Console
  answer, that proves it. Suspicion without evidence is a "suggestion: please
  check".
- Local-only data (theme, settings on the phone) is not "collected".
- "Collected" in Play's sense means it leaves the phone. "Shared" means it
  goes to a third party that is not Reacti's service provider (PostHog,
  Sentry and Firebase process data on Reacti's behalf, so they count as
  collection, not sharing).

## 1. The reaction recording (highest risk; read first)

Reacti records the recipient's front camera, with sound, when they open a
media message, and sends that clip back. Play's User Data policy requires a
**prominent in-app disclosure and consent** for collection a user would not
reasonably expect, and Play's malware policy treats apps that record and
transmit audio or video **without adequate notice or consent** as spyware.
So the disclosure is load-bearing for the app's existence on Play.

Check, with evidence:

- [ ] The store listing says plainly that opening a photo or video records
      your reaction with the front camera and sends it to the sender
      (draft listing: `docs/android/PLAY-STORE-PAPERWORK-DRAFT.md`, which
      says to keep the "front camera captures their reaction" sentence).
- [ ] The app explains before the first camera/mic prompt:
      `app/lib/helpers/cam_mic_primer.dart` (CamMicPrimer). It must say
      **what** is recorded (front camera video with sound), **when** (when you
      open a photo or video you were sent), and **where it goes** (back to the
      sender in the chat), and it must come before the system prompt, not
      after.
- [ ] The recording only happens while the opened media is on screen and
      the app is in the foreground. Android also shows its own camera and
      microphone indicator dots (Android 12+) during capture; never try to
      hide or avoid them.
- [ ] No foreground service, no background capture, no recording after the
      app leaves the screen.
- [ ] Data safety form lists Videos (sent videos and reaction recordings)
      and Audio (reactions record sound) as collected for App functionality.
- [ ] Privacy policy (linked in Play Console) explains the camera use (Achia
      asked for this on 2026-12-09); check the published page, not the
      draft in `docs/PRIVACY-POLICY-DRAFT.md`.
- [ ] **DG1 (`NEEDS-ACHIA.md`): the consent flow was deferred for closed
      testing only.** Before opening the app to the public (Play open testing
      or production), raise DG1 with Achia. Do not design or ship consent
      wording yourself; the final copy is her lawyer's.

## 2. Permissions hygiene

Judge the built app's list (`app/android/permissions.allowlist`), not the
source manifest.

| Permission | Policy angle | Reacti today |
|---|---|---|
| `CAMERA`, `RECORD_AUDIO` | Must serve a user-visible, foreground feature; continuous or hidden capture is critical. | The reaction and the in-app camera. Disclosed by CamMicPrimer. |
| Photos and videos (`READ_MEDIA_*`, `READ_EXTERNAL_STORAGE`) | Broad media access is only for gallery-type apps; others use the Photo Picker. | None. Photo Picker; `READ_EXTERNAL_STORAGE` is removed in the manifest. Keep it so. |
| `WRITE_EXTERNAL_STORAGE` | Fine when capped at SDK 28. | `maxSdkVersion=28`, gallery save only. |
| `READ_CONTACTS` | Broad contacts access needs a core reason (social friend matching qualifies) and a disclosure before the prompt. Google is tightening this for newer target SDKs; re-check when moving targetSdk past 36. | Find Friends. Confirm the screen says phone numbers are sent to Reacti to find friends (the paperwork draft marks this CONFIRM). |
| `MANAGE_EXTERNAL_STORAGE`, `QUERY_ALL_PACKAGES`, location, SMS/call log, accessibility, exact alarms | Restricted permissions with declarations. | None. Any of these appearing in the permission diff is a stop-and-ask. |
| Foreground service types | Each type needs a Play Console declaration with a video. | None declared. |

## 3. Account and reviewer access

- [ ] **In-app account deletion** that deletes on the server, not just signs
      out: Settings, Delete account. **Web deletion page** URL entered in
      Play Console (the paperwork draft, section 3; check it is the live URL).
- [ ] **App access**: the app is behind a login, so Play reviewers need a
      working, non-expiring test account in Play Console "App access". Achia
      enters it. Never paste credentials into chat, a PR or the repo.
- [ ] Report and block exist (`/report/user/{id}`, `/block/user/{id}`),
      which reviewers of user-to-user content look for.

## 4. Data safety form against the code

Walk the table in `docs/android/PLAY-STORE-PAPERWORK-DRAFT.md` ("Data
safety") and check each row against what the code sends today:

- New analytics events or properties (`docs/analytics/event-catalog.md`)
  that add a data type.
- New SDKs in `app/pubspec.yaml` or `app/android/app/build.gradle.kts` (an
  ML Kit addition, for example, is a Data safety change and waits for Achia).
- Diagnostics: Sentry crash data and the push token count as collected.
- Encryption in transit: everything is HTTPS; never weaken TLS
  (`app/test/no_tls_override_test.dart`).
- The App Store privacy declaration should say the same things
  (`docs/analytics/app-store-privacy-declaration.md`).

## 5. Technical requirements Play enforces at upload

- Target SDK meets Play's yearly requirement (pinned at 36 in
  `build.gradle.kts`; Play required 36 for updates from 2026-08-31).
- 16 KB memory page support and the upload-key signature (CI's
  "Check the app bundle" step).
- `versionCode` higher than every earlier upload (`android-release.yml` uses
  1000 + run number).
- Release notes in `app/android/whatsnew/whatsnew-en-US`: at most 500
  characters, plain friendly words, no long dashes (see the release-notes
  guidance in the `ios-release-health` skill).

## Report format

```
Play check, <date>, <branch or build>
Ready: yes / no
Critical (blocks submission): ...
Important (fix before public launch): ...
Suggestions (please check): ...
Needs Achia: ... (Console answers, DG1, credentials)
```

Each line: what, the evidence (file:line or Console field), the fix in one
sentence.

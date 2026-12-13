---
name: ios-release-health
description: iOS release health for Reacti. A checklist before App Store submission (usage strings for camera, mic, photos and contacts in app/ios/Runner/Info.plist; privacy manifest; App Privacy answers), App Review risk for the silent reaction recording, the TestFlight flow through ios-testflight.yml (staging) and ios-release.yml (production), crash triage through Sentry and perf_digest.py, and writing release notes in plain friendly words with no long dashes. Load it before a release, after an App Review rejection, for a TestFlight crash or when drafting What's New text.
---

# iOS release health (Reacti)

What to check so an iOS build passes App Review and behaves on real phones.
This skill **prepares**; it never ships. Uploading a production build,
submitting to App Review and releasing are Achia's steps. The process rules
(branches, lab, staging first, app first) are in the `clean-code-standards`
skill and `docs/release-runbook.md`; load the skill first. The `asc` CLI is
**not installed** here; everything below works without it.

## The iOS side at a glance

| What | Where |
|---|---|
| Usage strings, background modes, encryption flag, URL schemes | `app/ios/Runner/Info.plist` |
| Entitlements (push environment, associated domains) | `app/ios/Runner/Runner{Debug,Profile,Release}.entitlements` |
| Native code: channels `reacti/call_status`, `reacti/secure_screen`; clip maker | `app/ios/Runner/AppDelegate.swift`, `app/ios/Runner/ClipMaker.swift` |
| Bundle identity and the staging switch | `app/ios/Flutter/AppIdentity.xcconfig`, `FlavorOverride.staging.xcconfig` |
| Export options (manual signing, "Reacti App Store" profile) | `app/ios/ExportOptions.plist` |
| Staging build to TestFlight (`com.reacti.app.staging`, build 1000 + run number) | `.github/workflows/ios-testflight.yml` (manual, develop only) |
| Production build to TestFlight (`com.reacti.app`, build number from `app/pubspec.yaml`) | `.github/workflows/ios-release.yml` (on a `v*` tag push, or manual) |
| Universal links host files | `backend/public/.well-known/apple-app-site-association` (+ `.staging`) |
| App Privacy answers for App Store Connect | `docs/analytics/app-store-privacy-declaration.md` |
| Release order and gates | `docs/release-runbook.md`, `PROGRESS.md` ("Next release") |
| One-time CI signing setup (partly stale, see below) | `docs/ios-release-setup.md` |

Both workflows build with Xcode 27 (runner label `xcode-27`) because Apple
refuses uploads built with an older SDK from April 2027 (ITMS-90725).

## 1. Checklist before submission

Answer each with evidence (a file line, a workflow run, or "Achia confirmed in
App Store Connect"). Anything only Achia can see goes in the "Needs Achia"
part of the report.

**Binary and build**
- [ ] The candidate ran on staging and Achia confirmed it on a **named
      staging build** (golden rule 5). CI green is not that.
- [ ] `app/pubspec.yaml` `version:` bumped (name and build number) and
      `CHANGELOG.md` updated, on the release PR, not by hand on main.
- [ ] The latest staging smoke (`post-deploy-smoke.yml`) is green.
- [ ] Release merge trap checked: main is strict about being up to date, so
      main is merged back into develop before the release PR.

**Info.plist usage strings** (Guideline 5.1.1: each must clearly and
completely say what the app does with the access; these are user-facing, so
no long dashes and no jargon)
- [ ] `NSCameraUsageDescription` mentions the video **reaction** recorded
      when you open a message, not only profile pictures. Today it says it
      "uses the camera to capture video reactions to messages".
- [ ] `NSMicrophoneUsageDescription` says sound is recorded with the
      reaction.
- [ ] `NSPhotoLibraryUsageDescription` (picking media) and
      `NSPhotoLibraryAddUsageDescription` (saving the shared clip) match
      what the code does.
- [ ] `NSContactsUsageDescription` says contacts are used to find friends.
      Consider whether it should say the numbers are sent to Reacti (the
      Android paperwork draft asks the same question).
- [ ] `NSFaceIDUsageDescription` present (App Lock).
- [ ] A new permission-using plugin brings a new key: missing keys crash on
      first use and are a rejection.

**Privacy manifest and App Privacy**
- [ ] There is **no app-level `PrivacyInfo.xcprivacy`** in
      `app/ios/Runner/`. That is fine while the Runner's own Swift code
      (`AppDelegate.swift`, `ClipMaker.swift`) uses none of Apple's
      required-reason APIs (UserDefaults, file timestamps, system boot
      time, disk space, active keyboards); plugins ship their own manifests.
      If Runner code starts using one, or Apple's upload email lists
      ITMS-91053, add a manifest to the Runner target (it needs a
      `project.pbxproj` change, not just a file).
- [ ] App Store Connect's App Privacy answers match the code
      (`docs/analytics/app-store-privacy-declaration.md`): reactions mean
      video **and audio** are collected; analytics and diagnostics are
      linked to the user and not used for tracking. A new SDK or analytics
      property means re-checking this. The 1.6.0 release was gated on
      exactly this step.
- [ ] Privacy policy URL is the live page and explains the camera.

**Other review items**
- [ ] `ITSAppUsesNonExemptEncryption` is `false` (standard HTTPS only), so
      no per-build export compliance question. (`docs/ios-release-setup.md`
      still tells you to answer it by hand; that is outdated.)
- [ ] `UIBackgroundModes` lists `fetch` and `remote-notification`. Each mode
      must be in real use (Guideline 2.5.4); if nothing uses background
      fetch any more, raise it before a reviewer does.
- [ ] Account deletion inside the app (Guideline 5.1.1(v)): Settings, Delete
      account (`/delete-profile`), which deletes on the server.
- [ ] User-generated content (Guideline 1.2): report (`/report/user/{id}`)
      and block (`/block/user/{id}`) work on the build.
- [ ] Age rating answers still match the app (sign-up minimum age 16,
      `kMinSignupAge` in `app/lib/constants/app_constants.dart`). For a live
      app the questionnaire is editable only after creating a new version.
- [ ] App Review Information has a **working demo account** and notes that
      explain the reaction flow (see section 2). Achia enters it; never put
      credentials in chat, a PR or the repo.
- [ ] Universal links: the production AASA lists only the production app
      (when both apps claimed both hosts, staging stole production links,
      PRs #426/#427). iOS caches AASA for days, so test on a fresh install.
- [ ] Push entitlement: `RunnerRelease.entitlements` says `development`,
      but the App Store export re-signs with the "Reacti App Store"
      profile, whose value is `production` (checked in the signed 1.10.0
      IPA on 2026-12-13). So prod push is fine without a flip step. That
      profile expires 2027-05-30: renew it before then or prod builds stop
      signing.

## 2. App Review risk: the silent reaction recording

The core feature records the recipient's front camera with sound when they
open a media message, and sends the clip to the sender. Relevant rules:

- **Guideline 2.5.14**: apps must ask for explicit user consent and give a
  clear visual and/or audible indication when recording user activity.
  iOS shows its own green (camera) and orange (microphone) dots during
  capture; never try to avoid or hide them.
- **Guideline 5.1.1**: purpose strings must explain the use; data collection
  needs consent.

What protects the app today, and what to tell a reviewer:
- The App Store description should say up front that opening a photo or
  video records your reaction (the Play draft in
  `docs/android/PLAY-STORE-PAPERWORK-DRAFT.md` does; check the live App
  Store text matches).
- `CamMicPrimer` (`app/lib/helpers/cam_mic_primer.dart`) explains before the
  system prompt, and sealed media does not open without camera and
  microphone, so nobody is recorded without having granted access.
- Recording happens only while the opened media is on screen, in the
  foreground.
- Review notes should walk the reviewer through it with the demo account:
  send media from account A, open it on account B, see the reaction arrive.

**DG1 (`NEEDS-ACHIA.md`)**: the explicit consent flow was deferred for a
closed, friends-only audience. It does not carry over to a public launch or
public marketing. If a release widens the audience, or a rejection cites
2.5.14 or 5.1.1, stop and raise DG1 with Achia in plain words. Do not write
consent wording yourself; the final copy is her lawyer's. A change to the
recording flow also needs the patent end-to-end test (CLAUDE.md).

After a rejection: quote Apple's message to Achia in plain words, name the
guideline, say whether it is a binary fix (needs a new build through
staging) or a metadata/answer fix (App Store Connect only, Achia's hands),
and draft the reply text for the Resolution Center if she wants one.

## 3. TestFlight flow through the repo workflows

| Step | Who | How |
|---|---|---|
| Change proven on its branch in the testing lab | Claude | `gh workflow run testing-lab.yml --ref <branch>` |
| Merge into develop | Achia says yes, then Claude merges | merge gate checks the PR boxes |
| Staging TestFlight build | Achia says yes for this batch, then Claude runs it | `gh workflow run ios-testflight.yml --ref develop` (the merge gate refuses any other ref); one build per approved batch |
| Install and confirm "Reacti Staging" build N | Achia, on her iPhone | TestFlight app |
| Promote develop to main | Achia's yes; PR into main ticks "Staging confirmed by Achia: build N" | merge gate + `protect-main` ruleset |
| Production build to TestFlight | Achia (or Claude only on her explicit word) | pushing a `v*` tag runs `ios-release.yml`; never push a tag on your own |
| Submit to App Review, release | Achia | App Store Connect |
| Production backend deploy | after the new app is live (app first) | GitHub `production` environment approval |

Wait on CI with a foreground `gh run watch <run-id>`; background waiters can
be killed when memory is short on this PC. Apple processing after upload
takes a few minutes more than the run.

## 4. Crash triage

Sentry (`sentry_flutter` 9) is the crash source; App Store Connect's
TestFlight Crashes and Feedback pages are the second. Method, the read-only
digest command and the summary format: [references/crash-triage.md](references/crash-triage.md).

## 5. Release notes

App Store "What's New", TestFlight "What to Test" and the Play notes in
`app/android/whatsnew/whatsnew-en-US`: [references/release-notes.md](references/release-notes.md).
Plain friendly words, the best change first, no long dashes.

## Optional: if the `asc` CLI is ever installed

It is not installed and is not needed. If Achia chooses to install it (ask
first, rule 21), only **read-only** commands are in scope for Claude:
`asc validate`, `asc review status`, `asc review history`,
`asc testflight crashes list`, `asc testflight feedback list`,
`asc builds info`. Never use it to upload, submit, cancel a submission,
change metadata, App Privacy, pricing or testers: those are Achia's steps in
App Store Connect.

## Reacti rules that override this skill

- **Staging first, confirmed by Achia**, before anything reaches production;
  **app first**, then the backend (docs/RULES.md rules 6 and 8).
- **No staging build without Achia's yes**, only from develop, one per batch
  (rule 3). Never a build from a branch.
- **Never** push a `v*` tag, run `ios-release.yml`, submit for review or
  release without Achia's explicit word in this conversation.
- **Never ask Achia to paste secrets**, keys or the demo password (rule 20).
- **No long dashes** in any text a user reads: Info.plist strings, release
  notes, review notes. `app/test/no_em_dashes_test.dart` scans only
  `app/lib`, so grep the rest yourself.
- **Patent flow**: changes to recording, blur/unblur, reaction upload or
  `mark-viewed` need the end-to-end test.

Source: Adapted from rorkai/app-store-connect-cli-skills skills/asc-submission-health, skills/asc-whats-new-writer, skills/asc-crash-triage, skills/asc-testflight-orchestration @ c4dde4d (MIT); changes: tailored to Reacti.

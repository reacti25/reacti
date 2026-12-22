# Changelog

All notable user-facing and operational changes to Reacti (app + backend),
newest first. Versions follow the app's `pubspec.yaml` marketing version.
Format loosely follows [Keep a Changelog](https://keepachangelog.com/).

## [1.12.0] - Prepared 2026-12-22

**Theme: calmer chats and notifications that behave.** App release for
iPhone (App Store) and Android (Play closed test). Build **1.12.0+29**, the
code of staging TestFlight build **1261**, confirmed by Achia on 2026-12-22.
It takes in 1.11.2 (prepared 2026-12-19, never released).

**Order: app first.** The app works with the server that is live today
(the server's changes are additive), so the server deploy waits for its own
go-ahead.

### Added
- Watch together: tap the face to watch the reaction alone (#663).
- Notifications stack by chat (iPhone) or collapse to one per chat
  (Android), and clear when the chat is opened. Android has one channel per
  kind: messages, groups, reactions, friends (#667).
- Notifications page: a "Notifications are off" card with Open Settings
  when the phone blocks them (#666).

### Changed
- Calmer chat: a reaction is one photo-shaped message (#659); one clock,
  WhatsApp-style chat bar, calmer settings and profile (#661); chats list,
  empty screens and fields (#665).
- A reaction shows what it answers as a quote, and opens full screen from
  its corner (#664).
- "Not now" on the notifications question waits 3 days, then asks once more.

### Fixed
- No banner for the chat you are reading (#666 Android, #667 iPhone).
- After signing out and in, pushes arrive without restarting the app (#666).
- iPhone no longer asks for notifications at first launch (#666).
- A shared clip shows the media whole (#660); the sealed status never cuts
  the time (#662); the invite line of a shared clip is copied too (#657).

### Server (waits for its own deploy)
- Dead push tokens are removed; one phone, one account; stale tokens pruned
  daily. Hidden previews name the kind ("Friend request"). Every push has
  its kind, chat thread and Android channel (#666, #667).
- Chats list: `last_message_at` and the sender's first name in groups
  (additive).

## [1.11.1] - Prepared 2026-12-16

**Theme: Watch together.** Build **1.11.1+28**. It takes the place of 1.11.0
on the App Store, which was uploaded but never sent to Apple for review: the
release waits for Watch together. Android testers had 1.11.0 first.

"Watch together" is switched on from PostHog, not in the build, once the new
privacy policy is live and the server part of 1.11.0 (which keeps the timing
of the two videos) is deployed.

### Fixed
- Watch together: a tap to pause just as the pair starts over now pauses it.
  Before, the restart undid the tap.

## [1.11.0] - Prepared 2026-12-15

**Theme: a calmer way around the app, and a more private App Lock.**
App release for iPhone (App Store) and Android (Play closed test). Build
**1.11.0+27**, the code of staging TestFlight build **1251** (2026-12-15). On
Android it has run in the testing lab's emulator only, never on a real phone.

**Order: app first.** The app works with the server that is live today, so
the server changes below wait for their own go-ahead.

**In the app but switched off:** "Watch together" with sharing a clip, and
framing reactions around the face. Staging builds have them on. They stay off
in the store builds until the privacy policy describes them; they can then be
switched on from PostHog without a new app version.

### Changed
- Back from a chat goes straight home (#640).
- With App Lock on, the app switcher no longer shows your chats (on Android:
  13 and newer), and a locked app cannot be read by a screen reader (#649).
- Clearer messages when something goes wrong, and labels for screen readers
  on buttons that had none (#649).
- One calmer line of buttons under a reaction (#642).

### Server, waits for its own deploy
- Safer names for uploaded files, a limit on wrong codes, one-time media
  cleaned up on a schedule (#644).
- Other people's email and last seen stay private; a new password signs out
  the other devices (#646).
- A group reaction arrives live only for members who may watch it (#648).
- Three database changes, all additive. No new server settings.

### Operations
- Safer GitHub workflows (#647) and 11 project skills for Claude (#645).

## [1.10.0] - Prepared 2026-12-10

**Theme: friends, notifications and the reaction moment, in a new look.**
App release for iPhone (App Store) and Android (Play closed test). Build
**1.10.0+26**. Everything in it is in staging TestFlight build **1244**
(2026-12-10); the steps before it were looked at on builds 1233 to 1243. On
Android all of it has run in the testing lab's emulator only, never on a real
phone.

**Order: server first, as with 1.9.0.** The new app calls endpoints the
production server does not have yet (online and last seen, emoji, mute, the
friend profile, @name changes). The server stays safe for the apps already
out (1.8.3 and 1.9.0): response shapes they read are unchanged (the
Backwards Compatibility check), and five new database changes only add.

> **App Privacy declaration:** to be checked by Achia before the App Store
> submission. New in this version: "online" and "last seen" (when the app was
> last open, shown to friends, can be switched off). Usage Data is already
> declared for analytics; this adds the purpose "App Functionality".

### Added
- **A new look:** calm black with lime, a light mode that reads well, a
  WhatsApp-style chat screen, a finer sealed card (#617, #618, #619, #620,
  #622).
- **Friend profile:** tap a friend to see the two of you: friends since,
  groups in common, Message, Mute, Block or report (#623, #629, #630).
- **Notifications and seen like WhatsApp:** delivered and read ticks, "Read
  by" and "Delivered to" in groups, the unread line, mark as unread, mute for
  8 hours, 1 week or always, a Notifications page, pushes that name what
  happened, pushes for friend requests, accepted requests and being added to
  a group, online, last seen and typing (#626).
- **The reaction moment:** a reaction you received plays by itself, muted, in
  a loop; a tap plays it with sound, and only that counts as watched. Emoji
  reactions on messages (#627).
- **Grow the circle:** an invite survives the install, your own @name (one
  change in 14 days), My QR code, a calmer first run (#628).
- **Sealed media opens at the tap:** the one-timer's full screen opens at
  once and stays dark until the server confirms, the camera is ready, and the
  countdown circle is gone (#632).
- **Chats open at the tap,** a chat already visited shows its messages at
  once, photos lose the slow fade (#633).

### Changed
- **Only friends can message each other.** The server refuses a send between
  people who are not friends, and a chat with someone who is no longer a
  friend becomes read-only (#624).
- A group's Media tab no longer lists sealed media the viewer has not opened
  (#624).
- A group reaction notifies only the author of the message (#626).
- The server answers a send, and a mark-viewed, before it notifies the other
  side (#632, #633).

### Removed
- The "How Reacti uses your camera" page in Settings (#631).

### Operations
- Five database changes, all additive: presence on users, chat settings and
  notification preferences, message emojis, username changes, and the mute
  time as a date-time.
- No new server settings.
- Android release bundles upload to the Play closed test by themselves when
  run from main (#616); first real use is this release.

## [1.9.0] - Prepared 2026-12-01

**Theme: one-time media.** A photo or video that can be opened once and is
then erased, in 1:1 chats and in groups. App release for iPhone (App Store)
and Android (Play closed test). Build **1.9.0+25**. The iPhone app code is
what Achia checked step by step on staging TestFlight builds 1214 to 1230
(last: 1230, 2026-12-01). On Android, one-time media has run in the testing
lab's emulator only, never on a real phone.

**Order: server first** (Achia, 2026-12-01). The new app needs the server for
one-time sends and for the update message. The server is safe for the older
apps: they get a line of text, "One-time photo. Update Reacti to open it.",
in place of a one-timer (#603).

One-time sending is behind the `one_time_media` switch, off by default. From
this version both release builds turn it on (`ios-release.yml`,
`android-release.yml`), the same way the staging build always has.

> **App Privacy declaration:** unchanged. One-time media is the same photo
> and video data, kept for a shorter time.

### Added
- **One-time media in 1:1 chats:** the "1" switch on the sending screen. It
  is erased once the sender has watched the reaction, or after 14 days if it
  is never opened (#590, #592).
- **One-time media in groups:** every member can open it once; it is erased
  after 24 hours. The sender sees "Opened by N of M" live (#602, #604).
- **Full screen:** a one-time photo opens full screen with a countdown, a
  one-time video opens full screen and closes at its end (#594, #612).
- **Screenshots:** Android blocks them on a one-timer; iPhone blocks them
  while it plays and tells the chat "Screenshot taken" (#596, #598, #600).
- A one-line trace stays where an erased one-timer was (#599).
- An explanation the first time "1" is turned on, and two walkthrough tips
  (#605, #606).
- **Update message:** the app offers to update when a newer version is out.
  The newest version per platform is set in the admin settings; left empty,
  nobody is asked (#607, #609).
- Insights site: a one-time card (#598).

### Changed
- **Sealed media opens only with camera and microphone access**, any sealed
  media, not just one-time. Without access the app explains and offers
  Settings (#595).
- The camera box while a reaction records is centred (#596).

### Fixed
- A reaction that was cut off on its way is kept and sent again (#601).
- A quoted video shows a play tile, not "no image available" (#611).
- One-time media closes as soon as its reaction is recorded (#593); pausing
  a one-time video no longer closes it (#597).

### Operational
- iPhone builds use Xcode 27 and the iOS 27 SDK (#608).
- Unopened one-timers are cleaned up hourly without a server scheduler
  (#603). The one-time migration runs where an older column was left (#591).
- Testing lab: one-time journeys on both phones (#597); the Android test
  libraries are pinned so Maven's 429 no longer fails a run (#613); the
  iPhone journeys run on a plain iPhone, and a journey whose app could not
  be started is retried once (#610).

## [1.8.3] - Prepared 2026-11-22

**Theme: delete for everyone in a group, and a web demo that explains a
blocked camera.** App release for iPhone (App Store) and Android (Play closed
test). Build **1.8.3+24**. The iPhone app code is what Achia checked on
staging TestFlight build 1213; the web demo was checked on staging on
2026-11-22. Includes everything in 1.8.2, which iPhone never got.

**Order: server first.** The group delete needs the new server, and the
server is safe for the older apps (they ignore the new `is_admin` field and
never offered the deletes the server now refuses).

> **App Privacy declaration:** unchanged.

### Added
- **Delete for everyone in a group:** a group admin can remove any message,
  a member their own (#582).

### Fixed
- **1:1 delete for everyone is sender-only on the server too.** The app
  already only offered it on your own messages (#582).
- **Web invite demo:** a refused camera now says why and offers Try again,
  instead of an empty "your reaction" box (#584); it retries with a plainer
  camera ask and shows the browser's reason (#585).

### Operational
- Android build: posthog-android pinned to 3.77.1; the testing lab keeps its
  NDKs between runs (#587). Lab social journey made steadier (#586).

## [1.8.2] - Prepared 2026-11-16

**Theme: fixes found by the testing lab, and a faster, smoother Android.**
App release for the Android closed test; the same code can go to iPhone.
Build **1.8.2+23**, checked by Achia on staging TestFlight build 1212. The
production backend already runs everything this app needs (deployed
2026-11-10), so there is no server step.

> **App Privacy declaration:** unchanged. The new measurements are timings
> only (how long start-up steps and slow frames took); no new data types.

### Changed
- **The app starts faster:** its start-up steps run side by side instead of
  one after another (#575).
- **The chat screen does less work:** typing no longer redraws the whole
  chat, a photo you just sent is loaded at screen size, and upload progress
  redraws once per percent (#576).
- The app reports how long each start-up step and each slow frame took, per
  phone model, so the next numbers show where Android is slow (#573, #575).

### Fixed
- **A selfie photo and an Android selfie video stay the way the preview
  showed them** (#568, #569). The Android video is proven on an emulator
  only; no real Android phone has checked it yet.
- **No crash screen when a request gets no reply** (offline), and the
  "no image" placeholder draws instead of failing (#545, #546).
- **Chat:** every friend and every chat is listed (#563); a message that
  arrives live no longer vanishes on a re-sync (#551); a sent photo lands on
  its own bubble (#557); several photos sent together all show at once,
  with their caption (#580); a just-sent message can be edited or opened right
  away, in groups too (#547, #572); deleting a chat the other person started
  works (#553); groups without a photo show an avatar (#549).
- **The bio is saved** (#548); signing in cannot open the demo twice (#555);
  message sounds no longer keep the screen redrawing (#543); invite links
  open once (#544).
- Smaller fixes on the Permissions screen, the username search and the
  iPhone caption box (#554, #550, #556).

### Testing
- The mandatory testing lab (emulator and iPhone simulator journeys) and the
  camera checks on real Android phones in Google's device lab (#542, #574,
  #577). The reaction recorder with sound passed on a Galaxy A16 and on a
  low-end realme (Android 11).

## [1.8.1] - Prepared 2026-10-27

**Theme: live messages on our own server, and no empty reactions.** iOS app
release only; the backend is unchanged (production has published to both
realtime servers since 2026-10-26). Build **1.8.1+22**, checked by Achia on
staging TestFlight build 1188.

> **App Privacy declaration:** unchanged. No new data types; the call check
> runs on the phone and sends nothing.

### Changed
- **Live messages come from our own server** (`ws.reacti.io`) instead of the
  old developers' server (#536). Two weeks after 1.8.1 is live, the backend
  stops publishing to the old one.

### Fixed
- **Sealed media stays closed during a call** (phone, WhatsApp, FaceTime):
  a call holds the microphone, so the reaction came out empty and the app
  showed a raw "file type" warning (#539).

## [1.8.0] - Prepared 2026-10-25

**Theme: group reactions you can see, and a leaner codebase.** iOS app
release, then the production backend deploy (app first). Build
**1.8.0+21**, checked by Achia on staging TestFlight build 1185.

> **App Privacy declaration:** unchanged. iOS now sends the screen name with
> the screen-view event Android already sent; no new data types.

### Added
- **Group threads frame each media with its reactions** as one cluster
  card (#504).

### Fixed
- **Waiting reactions appear in a group after you react yourself** (#503).
- **Analytics records which screen iOS users are on**; it logged none
  before (#529).
- Backend: sending a file in admin chat no longer errors, and a replaced
  group picture is deleted from the server (#523).

### Removed
- The unused Google/Apple sign-in endpoint and its admin page; no app
  version ever used it (#530). Plan for doing it properly:
  `docs/PLAN-social-signin-FUTURE.md`.
- API routes no app version ever called, dead code, unused packages and
  default-only config files (#515, #520, #521, #525).

### Changed (no visible difference)
- Shared pagination, routes and error handling in the app; one paginated
  list class in the backend; CI installs the exact locked packages
  (#522, #524, #526, #527, #528).

## [1.7.0] - Prepared 2026-10-19

**Theme: counting friendships right, and the Android groundwork.** iOS app
release; the backend half is already in production (backend-only release of
2026-10-15), so there is no production backend deploy to follow. Build
**1.7.0+20**, checked on staging TestFlight build 1178 (send, open, reaction
recorded and delivered, twice, no failures).

> **App Privacy declaration:** unchanged from 1.6.0. No new data types; the
> analytics fix only sends an existing event (`friend_added`) more often.

### Fixed
- **Friendships are counted for both people** (`friend_added`), not only for
  whoever tapped Accept. Before this, analytics undercounted friendships by
  about half (#455).

### Added (Android, shipping separately through Google Play)
- Release signing with the Play upload key, staging app beside production,
  invite links that open the app, Play Photo Picker with no media permission,
  camera asked just in time, high-importance push channel, front lens picked
  by direction. iOS behaviour is unchanged by these.

## [1.6.0] — Prepared 2026-09-05

**Theme: getting in, getting found, and knowing whether any of it works.**
28 commits. App-first release; the production backend deploy stays gated until
the new app is live. Build **1.6.0+19**.

> **RELEASE GATE, not engineering.** This is the first production build that
> collects analytics, so the App Store **App Privacy** declaration and the
> published privacy policy must be updated *before* the build is submitted.
> The declaration attaches to the version, so it cannot be corrected
> afterwards. Exactly what to tick is in
> `docs/analytics/app-store-privacy-declaration.md`.

### Added
- **Face ID / passcode lock** in front of the app, with a passcode fallback and
  a delay setting. It locks the app; it is not a login.
- **Three separate searches**: friends and contacts stay wide open, and only
  stranger search is restricted (username prefix, graph-ranked, capped).
- **Contacts search** on the Contacts tab.
- **Delete a conversation**, and the walkthrough replay now lands on Chat.
- **Screen-lit front-camera photos**, since the front lens has no flash.
- **Analytics**: the activation funnel with time-to-value, the walkthrough and
  demo, the invite loop end to end, coarse country, rolling retention, what the
  OS permission dialogs came back with, sign-in outcomes, session length, and
  the deliberate ways people leave. Two commands read all of it. No message
  text, media, camera footage, names, emails or precise location, and an
  off switch in Settings, About & Data, Usage Data.

### Changed
- **The walkthrough** now lands on the tab the next step is on, covers the
  Friends tab for an empty account, and shows the username search as well as
  contacts.
- **The photo editor** is laid out like WhatsApp (tools top, confirm bottom).
- **Both demos** now tell you to keep the phone at face level, like a video
  call, before the camera starts rather than after.

### Fixed
- **Unfriend and leave group** actually work, and two people can be friends
  again after unfriending.
- **Contacts sharing is reversible both ways**, with a route to Settings from
  every dead end.
- **Invite links** no longer bounce in and out of the app, and each app claims
  only its own host.
- **The app lock** only engages when the app was genuinely backgrounded.
- **The practice Reacti** shows once even if you back out of it.
- **The invite landing page** paints to the edges: a white band showed below it
  on iOS because the background was a gradient with no colour underneath.
- No long dashes anywhere in user-facing copy.

### Notes for this release
- **No API response shapes changed.** Zero controllers and zero API resources
  were touched, and no contract test needed updating, so the failure mode that
  broke production in the past (a new backend answering an old app in a shape
  it cannot read) is not present in this batch.
- One additive migration, `add_funnel_counters_to_invites`, which adds counter
  columns to the `invites` table. It runs with the backend deploy, after the
  app is live.
- iOS minimum stays at 16.0, unchanged since 1.4.0.

## [1.5.0] — Prepared 2026-08-22

**Theme: getting a new person from install to their first Reacti.** 93 commits.
App-first release; the production backend deploy stays gated until the new app
is live. Build **1.5.0+18**.

> ⚠️ **Signup now requires a date of birth and rejects under-16s.** The backend
> enforces this, so an older app build that doesn't send the field will fail to
> register — the app **must** reach the App Store before the backend deploys.
>
> ⚠️ **Existing accounts have no recorded age.** The one-time confirmation for
> them (age gate A4) is still unbuilt, parked on the lawyer question about what
> happens to a declining user's existing chats and media.

### Added
- **In-app walkthrough** replacing the onboarding carousel: a "How a Reacti
  works" card, then tips that appear on the real screens — pick someone, send a
  Reacti, sent & sealed. Replayable any time from Profile.
- **Demo Reacti** — a private practice Reacti for first-timers, replayable from
  Profile. Never sends anything.
- **Invites** — personal invite links, a landing page that plays an interactive
  demo of the app, tap-to-open via Universal Links, direct WhatsApp invites to a
  contact, and per-contact invite states.
- **Age gate** — date of birth on signup, minimum 16, enforced on both the email
  and Google sign-in paths.
- **Group react-to-unlock** — a group member reacts to unlock the media.
- Camera/microphone permission primer shown just before the first real capture,
  so the OS prompt never arrives cold.
- `signup_completed` analytics event, the anchor of the activation funnel.

### Changed
- Chat list shows what the last message actually was — typed labels, and 🫣 / 🤭
  for a reaction waiting versus already seen.
- Composer has a visible attach icon and a "Send Reacti" call to action.

### Fixed
- Google sign-in dropped the email address when creating an account.
- Invite sharing: unreliable taps, a missing iOS share-sheet anchor, and errors
  that failed silently.

## [1.4.0] — Prepared 2026-07-20

**Theme: sending media feels like WhatsApp, and notifications finally work.**
The largest batch since launch (67 commits). App-first release; the production
backend deploy stays gated until the new app is live. Build **1.4.0+17**.

> ⚠️ **Raises the iOS minimum from 13.0 to 16.0** (required by the media
> rebuild). iPhone 7 and older can no longer run the app. Accepted by Achia
> 2026-07-20.
>
> ⚠️ **Ships without the DG1 recording-consent flow**, which is absent from the
> code (reverted by `7c49910` before the first release). Achia chose to ship
> without it while the app is in **closed friends-only testing**. Scoped to
> closed testing only — see `NEEDS-ACHIA.md` before any public launch.

### Added
- Multi-select photo/video send with a shared caption, in a sheet picker that
  drags up to full screen, plus a photo editor behind the pencil.
- View-once media — photos/videos that disappear after one open (1:1 and group).
- Push notification sound; tapping a notification opens the correct chat;
  app-icon badge counting conversations with anything unseen.
- Long-press message actions: edit within 10 minutes, forward to several chats,
  delete-for-me, exact seen time.
- Camera flash toggle; the camera re-opens after discarding a shot.
- Friend discovery by username; tap a profile or chat-header photo to enlarge.
- Haptic feedback on send/receive with a Sound & Vibration setting.

### Changed
- Sent media appears instantly (optimistic send) instead of after the upload
  completes — the visible delay on slow connections is gone.
- Long 1:1 chats load older messages as you scroll.
- Exactly one sound per received message: the OS tone outside the app, the
  in-app tone inside it — never both.

### Fixed
- A rotated FCM token now re-registers itself, so push can no longer stop
  working silently until the next login.
- iOS push was completely silent — the payload carried no `aps.sound`.

## [1.3.2] — Prepared 2026-07-08

**Theme: videos that don't break, and everything a bit faster.** App-first
release; the production backend deploy stays gated until the new app is live.
Build **1.3.2+16** — supersedes `1.3.1+15` on the App Store. Backend changes are
additive (the group Unseen count reads existing per-message state), so the
currently-live app keeps working.

### Fixed
- **Videos no longer freeze or black out.** After watching several videos/
  reactions the app could, after ~a minute, freeze or black out every video at
  once. Root cause was a listener leak on the shared video players that starved
  iOS's video decoding; it's fixed and locked with a regression test.
- **Front camera no longer sticks.** Switching to the front camera in the
  in-app camera could get stuck — fixed.
- **Group "Unseen" now counts unopened media.** A group with sealed media you
  hadn't opened yet wrongly dropped out of Unseen once you opened the thread;
  it now stays Unseen until you actually open the media (matching 1:1 chats).

### Faster
- **Photos and videos are compressed before sending** — they upload faster,
  load faster, and videos play more smoothly.
- **Faster app start** — independent startup steps now run in parallel.
- **Smoother video playback** — less CPU/battery while a video plays.
- **1:1 chats load older messages on scroll** (pagination) so opening a long
  conversation is quicker.
- **Faster media delivery worldwide** — media is now served through a global
  edge cache (Cloudflare, operational/infra), so first loads are much faster for
  users far from the server. Applies to the live app too.

### Improved
- **Groups with no photo show a friendly "people" icon** — on the chat list,
  inside the group, and on the group-details screen — and group details render
  correctly in light mode.

## [1.3.1] — Prepared 2026-07-04

**Theme: a proper light mode, a WhatsApp-style media flow, and read receipts
that update live.** App-first release; the production backend deploy stays
gated until the new app is live. Build **1.3.1+15** — supersedes `1.3.0+14` on
the App Store with a new version + build number. Backend changes are additive
(new broadcasts + additive response fields), so the currently-live app keeps
working.

### Added
- **Light / Dark / System theme.** A real light mode across the app, chooseable
  in Settings (System / Light / Dark), with a one-time appearance picker on
  first run after sign-up. Dark mode is unchanged.
- **WhatsApp-style media sending.** A clean picker sheet (Gallery / Camera with
  labelled icon circles), an in-app gallery grid, a unified in-camera Photo/Video
  toggle, and a preview-and-confirm step before a photo/video is sent. Still one
  file per send.
- **Dedicated Settings screen.** Preferences moved off the profile tab into a
  grouped Settings screen (Account / Privacy / Appearance / About & Data); the
  profile page is slimmed to header + stats + entry points.
- **Full-screen media.** Tap a received image to open it full-screen with
  pinch-to-zoom.
- **Live Permissions page.** The Permissions screen now reflects real OS grant
  status and its buttons work (request, or open Settings).

### Fixed
- **Read receipts update live.** The single→double check now upgrades the moment
  the recipient sees the message (1:1 and group), instead of only after both
  people leave and re-enter. In groups the double-check appears once **all**
  members have read.
- **Reaction "watched" dot is correct and live.** The grey→green dot greens the
  moment the **original media sender** plays the reaction — in groups it no
  longer greens falsely when any other member opens the chat, and in 1:1 it now
  greens on the sender's first watch.
- **Group chat framing.** Removed the dark letterbox band above/below the group
  conversation in light mode (it now matches 1:1).
- **Light-mode legibility** across auth, OTP boxes, form fields, user search,
  edit profile, reply-to-image quotes, and the reply banner.
- Small copy/label fixes: bottom-nav "Requests", the "Blocked Users" screen
  title.

### Changed
- Removed the unused location permission (resolves Apple ITMS-90683) and a batch
  of dead code — behaviour-preserving, test-proven.

### Notes
- No breaking API-shape change; **PHP Tests + Analyze & Test green**, backend
  additive only. The patent silent-recording path is unchanged.

## [1.2.1] — Unreleased (prepared 2026-06-26)

**Theme: media feels instant + chat fixes.** App-first release; the production
backend deploy stays gated until the new app is live. (Analytics has been live
since 1.2.0 — unchanged here.) Build **1.2.1+13** — `1.2.0+12` already shipped to
the App Store, so this supersedes it with a new version + build number.

### Added
- **Media feels instant.** Received photos/videos open immediately and are
  **pre-loaded on arrival**, so opening is near-instant (load time p90 down from
  ~1.2s to well under it). Images decode at screen size, not full resolution.
- **One-tap video.** A received video plays on the single tap that opens it
  (was two taps) — and the silent reaction is now captured against the *playing*
  video, not a frozen first frame.
- **Authentic reaction timing (off by default).** The silent reaction starts
  recording when the media is actually painted on screen (vs. while loading), so
  it overlaps the real media (~100%). Behind the off-by-default
  `reaction_trigger_on_paint` flag — inert until a production flag enables it.

### Fixed
- A sent photo/message no longer **vanishes after sending** (1:1 and group) —
  it stays visible without leaving and re-entering the chat.
- **Group reactions** no longer arrive **sealed**; they show directly like 1:1.

### Notes
- No API-shape change; **Backwards-compat + Contract suites green**. The only
  patent-mechanic change (record-on-paint) is flag-gated and **off in prod**.
- Reaction upload-retry is intentionally held back (rides a later release).

## [1.2.0] — Released 2026-06-19

**Theme: production analytics goes live** — real, privacy-first product &
performance numbers, plus a meaningful opt-out.

### Added
- **Privacy-friendly analytics (live in this release).** The app and backend
  now produce pseudonymous product/usage and performance numbers — **no names,
  emails, message content, media, or location**. User ids are **hashed with a
  secret production salt** (distinct from the test environment), and data is
  stored in the **EU** region.
- **"Usage Data" opt-out** in the app that actually works end-to-end: turning it
  off stops **both** the app and the server from sending anything tied to you;
  turning it back on resumes. Default is on.
- **Performance & authenticity metrics** (metadata only): media load time, media
  exposure, screen render / time-to-interactive, frame smoothness, and the
  reaction↔media **overlap** metric that evidences a reaction was captured while
  the media was actually on screen.

### Changed
- **Reset-password code handling** was de-duplicated into a single internal
  routine — **identical behavior** (same emails, same codes), just one source of
  truth. Pinned by existing tests.
- **Code clean-up ("ponytail" pass), invisible to users:** ~890 lines of dead
  code removed across 12 small, behavior-preserving, test-proven changes.

### Removed
- Unused `flutter_slidable` dependency; dead mailables (`HelpAndSupport`,
  `ContactMail`, `SendReportMail`, the superseded `RegisterOtpMail`) + their
  orphaned views; dead helper methods, widgets, and a fully commented-out file.

### Not included (deliberately parked)
- **Silent-recording consent flow (DG1)** — stays on its own branch pending
  legal copy; not in this release.
- **Mailtrap test email** — staging-only; production keeps its own real mail
  server, unchanged.

### Notes
- **No API-shape change** — the live-app backwards-compatibility guard and the
  contract tests stay green; the patented send→record→reaction flow is
  **byte-for-byte unchanged**.
- Analytics is **default-off** unless the production build/deploy explicitly
  supplies the keys (production 1.2.0 was built with them, so analytics is live).

## [1.1.0] — 2026-06-14

First production release of the rebuilt Reacti app (consent-free), shipped
app-first ahead of the matching backend.

### Security
- Removed publicly-reachable maintenance URLs that could **wipe the database**.
- **Rate-limited** login/OTP screens (the 4-digit code was brute-forceable).
- OTP codes are **no longer returned in API responses** (closed an
  account-takeover path).
- Removed an app-wide setting that **disabled HTTPS certificate checking**.
- Login token now stored **encrypted** and **fully erased on logout**; locked
  down CORS, upload-folder permissions, admin settings routes, and made session
  cookies HTTPS-only.

### Fixed
- A failed load now shows **"Couldn't load… / Retry"** instead of a **blank
  screen** (chat list, conversation, group).
- A picked photo/video now appears **inside the message box** with a lit-up send
  button, so it's clear it isn't sent until you tap send.

### Changed
- Patent flow (silent reaction recording) hardened internally — de-duplicated,
  guarded against a crash on malformed messages, with failure logging —
  **behaves the same**, just safer.
- Added a full automated test safety net (incl. the patent-flow end-to-end
  harness), an enforced coverage floor, and the CI gates.

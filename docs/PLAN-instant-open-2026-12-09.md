# Plan: instant open, smooth screens (2026-12-09)

Asked by Achia on 2026-12-09: make every move between screens smoother and
faster, above all the moment sealed media opens, because every moment of
waiting there is a moment of the reaction that shows someone waiting. Also:
no countdown circle on a one-time photo; it just stays 5 seconds.

Branch: `feat/instant-open` (worktree `C:\Users\Achia\reacti-smooth`). One
branch until Phase 1 works end to end (rule 5). Nothing merges into develop
and no staging build is cut without Achia's yes (rule 6).

## What the research found

Numbers are from our own analytics (PostHog, last 30 to 60 days) and from
reading the code path of one tap. "p50" is the typical case, "p90" the slow
one in ten.

### Opening sealed media: where the time goes today

| Step after the tap | Production | Staging | Why |
|---|---|---|---|
| Nothing on screen while the server is asked "mark as viewed" | 547 ms p50, 999 ms p90 | 270 / 397 ms | The app waits for the answer before it does anything at all. |
| ...of which the server itself | 305 ms p50 | 88 ms | Every other call on the same server takes 10 to 45 ms. Mark-viewed sends the "seen" signal to the friend **before** it answers, and production sends it twice (old and new realtime). |
| Photo fades in | 500 ms | 500 ms | The image widget's default fade. It should not apply (the photo was downloaded ahead), but the download-ahead stores the photo under a different key than the one the screen asks for, so the screen never finds it "ready" and always fades. It is also decoded twice. |
| One-timer: slides in from the side to full screen | 500 ms (iPhone), 450 ms (Android) | same | It opens small in the chat first, then a normal page slide carries it to full screen. |
| Camera starts | about 480 ms p50, 875 ms p90 | same | The camera is switched on only after the photo is already showing. Until it runs, nothing is recorded. |

So today, for a one-time photo: about **1.1 s** from tap until the photo sits
still on the screen (1.9 s on a slow day), and the reaction starts recording
about half a second after the photo first appeared. The first, most honest
half second of the reaction is never filmed.

### Moving between ordinary screens

* Screens themselves are fast: the first frame of every screen draws in
  10 to 40 ms (p90 under 100 ms). No screen is "heavy".
* iPhone already runs at 120 Hz (the setting is on).
* What is felt is (a) the standard page slide, 500 ms on iPhone and 450 ms on
  Android, the platform defaults, and (b) content arriving after the slide:
  a chat shows a grey skeleton every first time it is opened in a session,
  until the server answers, even though the same messages were on screen a
  minute ago.
* Photos everywhere in chats fade in over 500 ms for the same reason as above.
* Sending: the server takes 1.65 s (p50) in production to answer a send,
  against 0.12 s on staging. Same cause as mark-viewed (signals and the push
  notification go out before the answer). The sender's own screen is not
  held up by it, but the friend gets the message that much later.

## Phase 1: the opening moment (this branch, started 2026-12-09)

Order of the patent flow is unchanged: tap, server confirms the view, media
shown, reaction recorded, reaction sent. What changes is that the waiting
steps run side by side instead of one after another, and the animations that
only added time are gone.

1. **No countdown circle.** The one-time photo just shows, for 5 seconds
   (the length of the reaction), and closes.
2. **A one-timer opens full screen at the tap.** The screen goes to the dark
   viewer immediately (a short fade, no slide, no stop in the chat on the
   way). The photo or video appears there the moment the server confirms.
   If the server cannot be reached the viewer closes and the media stays
   sealed, with a short message. Closing at the end is a short fade too.
3. **Everything starts at the tap, side by side:** the server call, getting
   the photo ready at screen size (same key the screen uses, so it is drawn
   in the very first frame with no fade and decoded once), and switching the
   camera on. When the photo is drawn the camera is already running, so the
   recording starts with the first look. If the open fails the camera is
   switched off again at once and nothing is recorded.
4. **Server answers mark-viewed first, tells the friend after.** The "seen"
   signal is sent right after the answer has gone out (1:1 and groups).
   Nothing else about the call changes.
5. **Measure it.** One new number on the existing `reaction_recorded` event:
   how long the camera took from "record" to actually recording. Together
   with the existing open timeline this shows before and after.

Targets (production, typical case): tap to photo on screen under 300 ms
(from about 1.1 s); camera recording within 100 ms of the photo appearing
(from about 480 ms).

Tests: the patent-flow harness (1:1 and group), the one-time tests and the
lab journeys `one_time_media` and `group_one_time` are updated to the new
order and must be green; new tests for the camera warm-up, the failed open,
and the deferred server signal.

## Phase 2: every other screen (built on `feat/smooth-screens`, on top of Phase 1)

Achia, 2026-12-09: "Whatever you think best for development". Built on its
own branch so Phase 1 can be checked and merged without waiting for it.

1. **A chat opens at once, with its messages already there.** Found while
   building: tapping a chat in the list first downloaded the *whole*
   conversation behind a loading box, and only then started to move. Now the
   chat opens on the tap and loads its own newest page. A chat that was
   already visited shows the page it was left with at once and refreshes
   quietly; a chat with unread messages (or one opened from a notification)
   shows the grey skeleton until the fresh page is in, because the "N unread"
   line has to sit on the real messages. Kept in memory only: gone when the
   app closes, emptied at sign-out. Also closes a hole: an answer for the
   chat just left can no longer land in the chat now on screen.
2. **Photos appear without the slow fade.** The download-ahead in a chat now
   prepares the very picture the bubble draws, so it is there in the first
   frame; a photo that still has to be read fades in over 0.12 s (it was
   0.5 s in and 1 s out).
3. **The server answers a send first and notifies right after.** In
   production the server took 1.7 s to answer a send (0.12 s on staging),
   nearly all of it telling the other side (two realtime sends and the
   push). The friend gets the message as before; the *sender's* message now
   shows as sent about 1.5 s sooner, and a recorded reaction finishes
   uploading that much sooner.
4. **Page slides.** Kept as planned: the iPhone slide stays (the back-swipe
   needs it); Android's 450 ms default waits for a look on a real phone.

Not built, on purpose: keeping chats on the phone's disk so they are there
right after the app starts. The memory above covers moving between chats;
a disk copy is a bigger piece (stored private messages, clean-up) and is
worth it only if the first open after launch still feels slow.

## A decision for Achia (not built)

**Show the media before the server confirms** ("optimistic open") would cut
the last 150 to 250 ms. It changes the order of the patent flow (media shown
before the view is recorded) and lets a one-timer be seen on a bad
connection without the server knowing it was opened. My advice: not now.
Phase 1 removes most of the wait without touching the order; measure it on
staging first and reopen this only if the remaining wait is still felt.

## Log

* 2026-12-09: research done, plan written, Phase 1 started on
  `feat/instant-open`.
* 2026-12-09: one more wait found while building: a small loading box was
  put over the chat during the server call and taken down again, two more
  animations around every open. Removed; the sealed card dims instead (and
  shows a spinner only if the answer takes longer than 0.4 s).
* 2026-12-09: outside reading agrees with the plan. Useful facts: 0.1 s is
  the limit for "instant" and 0.5 s is already "a real drag" for an
  animation (Nielsen Norman); Telegram opens a photo in 0.2 s; a camera
  takes 0.1 to 0.5 s to switch on and needs a moment for its exposure to
  settle, which the early switch-on also gives it; switching the camera on
  shows the phone's green camera dot, now about a quarter second earlier
  than before (at the tap, not after the server answer). On Android the
  camera's own "start recording" step still costs something after the early
  switch-on; the new `record_start_delay_ms` number will show how much.
* 2026-12-09: Phase 2 built on `feat/smooth-screens`. Measured for step 3:
  server time of a send is 1724 ms (p50) in production against 116 ms on
  staging; opening a chat from the list cost one full-conversation download
  plus a loading box before any movement.

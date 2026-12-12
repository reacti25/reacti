# Plan: watch together and share the clip (2026-12-10)

What Achia decided on 2026-12-10, turned into steps to follow. This is a new
piece of work she approved in conversation. It is not part of the staging and
testing plan from May.

Options page with the drawings: https://claude.ai/artifact/REKZ9EN2Du8u6Sd2JftPTg

## What was decided

| Question | Achia's answer |
|---|---|
| The look | **Split screen.** Tall media sits beside the face. Wide media sits above it. |
| Where the clip is made | **On the phone.** The server already keeps both files; the phone takes them and puts them together. |
| Who may share a clip | **Anyone in the chat, exactly like WhatsApp.** No asking, no notice to the other person. |
| Where it goes | The phone's own share list (WhatsApp, Instagram, everything installed), Save to Photos, and **Send in Reacti**. |
| Send in Reacti | The clip goes to another chat as a normal new media. It arrives sealed, and that friend's reaction is recorded. (Abby sends Bobby a video, Bobby reacts, Abby sends both together to Gabby.) |
| Copy link | Later, as step 3. |
| Extras accepted | The sharer's invite link in the share text (smartly designed), telling people up front, counting from day one, iPhone first then Android, make the clip once and keep it, group grid as step 4. |
| Left out on purpose | A trim or edit screen, an end card with the logo, names on the clip. |

## How every step runs

1. One branch and one pull request per step. Everything is proven in the testing lab on that branch.
2. When the lab is green, I ask Achia: merge into develop? After the merge I ask again: one staging build?
3. Achia looks at the staging build. Nothing goes to the stores or the live server before that.
4. The feature ships **switched off** (`watch_together` flag). Staging builds turn it on. It is turned on for everyone only when Achia says so.
5. Step 1 touches the reaction upload, so it gets the automatic end-to-end test and a staging check (rule 15).
6. Every server change keeps working with the app that is live in the stores today.

**Question for Achia before the first merge (rule 4):** each step that goes into develop ships with the next release, switched off. OK?

## Step 1: Watch together (both phones)

A new screen where what was sent and the face play in step. No clip is made yet.

| # | What changes | Where | Size |
|---|---|---|---|
| 1.1 | **The server keeps one number per reaction:** where the media was at the moment the recording began. A minus number means the camera started that long before the media appeared. Old reactions have no number and are treated as "started together". | `backend`: new `media_offset_ms` column on `chats` and `group_messages`, accepted by both send requests, returned in both message resources, contract tests updated | Small |
| 1.2 | **The app measures that number** when the recording really starts, and sends it with the reaction. A retried upload sends the same number. | `receiver_message_widget.dart`, `reaction_recorder/recorder.dart`, `rx_send_message/api.dart`, `rx_send_group_message`, `pending_reactions.dart` | Small, but on the recording path |
| 1.3 | **One timing rule, written once.** Given the number, the reaction's length and the media's length, it answers "at second N, what does each half show?" The screen and, later, the clip both use it, so they can never disagree. | new `app/lib/features/chat/logic/pair_timeline.dart` | Small |
| 1.4 | **The Watch together screen.** Split screen on plain black, the two halves as big as the phone allows (one layout rule, `pair_layout.dart`, shared with the clip). Around them only Close, Sound, one thin progress line for both and Share. Tap to pause; the pair starts over when it ends; a flick down closes. It uses its own two players and pauses everything in the chat while open. | new `app/lib/features/chat/presentation/watch_together_screen.dart` | Medium |
| 1.5 | **The button** on the reaction circle, beside Replay and full screen. Shown to both people, in 1:1 chats and on every unlocked face in a group. Hidden for one-time media, while a reaction is still uploading, and when the original was deleted. | `returned_reaction_bubble.dart`, `receiver_message_widget.dart`, `sender_message_widget.dart`, `group_reaction_cluster.dart` | Small |
| 1.6 | **Counts as watched.** Opening a friend's reaction here fills the "they watched it" mark, the same as a tap with sound does today. | reuses `reaction_watched_api.dart` | Small |
| 1.7 | **The switch and the count.** Flag `watch_together`, off by default. Count: "Watch together opened" (photo or video, 1:1 or group, sender or reactor, exact timing or not). | `feature_flags.dart`, analytics | Small |

**The timing rule in plain words**

- The screen plays for as long as the reaction lasts (5 to 20 seconds).
- A longer video is cut where the face stops. A shorter video holds its last picture.
- A photo stays still beside the face.
- If the camera started before the media appeared, that empty beginning is skipped.
- The reaction's sound plays. The media's own sound stays off, because the reaction's microphone already heard it. Achia listens on staging; if it sounds thin, the media's sound is mixed in quietly. One setting, easy to change.

**Tests for step 1**

- Timing rule: unit tests for longer media, shorter media, photo, minus number, no number.
- Screen and button: widget tests for which layout is picked and when the button shows.
- Server: feature and contract tests for the new number, including an old app that never sends it.
- Lab: `patent_loop` also checks that the reaction arrives with its number. A new `watch_together` journey opens the screen after a real reaction and checks both halves move. Both phones.

## Step 2: Share the clip

Split in two pull requests so Achia can try it on her iPhone early. 2a works fully on iPhone with the Share button hidden on Android. 2b brings Android.

### 2a: iPhone, the share screen, Send in Reacti

| # | What changes | Where | Size |
|---|---|---|---|
| 2.1 | **The clip recipe.** Tall 9:16 picture, 720 by 1280, the two halves placed as on screen, the Reacti mark in the lower band, timing from 1.3. Written once and handed to each phone's video tool. | new `app/lib/features/chat/logic/clip_recipe.dart` | Small |
| 2.2 | **The iPhone clip maker.** Apple's own video tools put the two files together following the recipe, with a progress ring and a cancel. | new `app/ios/Runner/ClipMaker.swift`, channel `reacti/clip_maker` next to the two channels already there | Medium to large |
| 2.3 | **Made once, kept.** The finished clip is kept on the phone under the reaction's id. Sharing the same moment again is instant. It is thrown away when the message is deleted or the phone clears the app's cache. | `clip_recipe.dart` neighbour, small | Small |
| 2.4 | **The share screen.** The Share button on Watch together opens three choices: Send in Reacti, Share (the phone's list: WhatsApp, Instagram and the rest), Save to Photos. | new sheet in `watch_together_screen.dart`; `share_plus` is already installed | Small to medium |
| 2.5 | **Send in Reacti.** Pick friends or groups on the same screen Forward uses, and the clip is sent through the normal "send a video" path. It arrives sealed and the friend's reaction is recorded. No one-time option. The server needs no change. | `forward_picker_screen.dart` gets a small hook; existing `sendMessageRx` / `sendGroupMessageRx` | Small to medium |
| 2.6 | **The smart invite line** (see below). | share screen | Small |
| 2.7 | **Save to Photos.** iPhone asks once for permission to add to Photos. | inside the same channel, no new package | Small |
| 2.8 | **Counting.** "Clip made" (how long it took, worked or failed and why) and "Clip shared" (Reacti, the phone's list and which app, or Save; invite line on or off). iPhone reports which app was picked; Android often does not. | analytics | Small |
| 2.9 | **Telling people.** One sentence in the tour and one in the privacy policy: the people in a chat can share what was sent and recorded there. | `features/tour`, `docs/legal` draft | Small, wording by Achia |

### 2b: Android

| # | What changes | Where | Size |
|---|---|---|---|
| 2.10 | **The Android clip maker**, following the same recipe with Google's own video library (Media3). | new `ClipMaker.kt`, `MainActivity.kt`, `build.gradle.kts` | Medium to large |
| 2.11 | **Save to Photos on Android**, and the Share button appears on Android. | same channel, `permissions.allowlist` for old Android versions | Small |

**The smart invite line (extra 1)**

- When a clip goes out through the phone's list, the text under it is "Made with Reacti" plus the sharer's own invite link, nothing else. The friend who installs from it is already the sharer's friend, because invites survive install.
- A switch on the share screen, "Add my invite link", on by default. The app remembers the choice.
- Some apps drop the text and keep only the video (Instagram does). So the clip itself always shows **reacti.io** in its band, which anyone can type.
- The link carries a small tag saying it came from a clip, so the insights site can count installs that started from a shared clip.
- Nothing is added when the clip is sent inside Reacti or saved to Photos.

**Added on 2026-12-12 (picked by Achia from the ideas list)**

- **Drag the progress line.** A finger on the line moves both halves to that moment: a tap jumps there, a drag looks for it. The pair waits while the finger is down and carries on after.
- **The face stays in frame.** The phone's own face finder (iPhone: Apple's Vision; Android: its built-in finder) looks at three moments of the reaction once, and the reaction's half is cut around the face instead of around the middle, on screen and in the clip. No face found means the middle, as before. Nothing leaves the phone.
- **The end card.** The clip ends on a still picture for a second and a half: the logo, "Made with Reacti" and reacti.io. Drawn once in Dart (`clip_end_card.dart`) and handed to both phones' video tools, so it looks the same on both.

**Tests for step 2**

- Recipe: unit tests for tall, wide and photo media.
- Lab, both phones: a new `clip_share` journey makes a clip from a real reaction, checks the file plays and lasts as long as the reaction, then sends it to the test group and checks a normal sealed media arrived.
- A clip that cannot be made (a video format the phone cannot read) shows "Couldn't make the clip. Try again." and is counted.
- On staging, by Achia: send to WhatsApp, an Instagram story, an Instagram reel, Save to Photos, Send in Reacti to a third person, and a listen for echo.

## Later steps (not planned in detail yet)

| Step | What | Note |
|---|---|---|
| 3 | **Copy link.** The clip is uploaded and gets a web page with a "Get Reacti" button. The link dies when the clip is deleted. | The only part that needs real server work. |
| 4 | **Group grid.** One media with every unlocked face reacting at once, as one clip. | Probably the most shareable format. |
| Maybe | One tap Instagram story button | Needs a free Meta developer sign-up by Achia. Decide from the counts in 2.8. |
| Maybe | "Your reactions" grid on a friend's profile | Opens Watch together. |

## Risks and how they are handled

| Risk | Handling |
|---|---|
| Putting two videos together fails on some phones (the other app that does this had to fix exactly that) | One fixed recipe, a lab journey on both phones, a clear retry message, and every failure counted with its reason. |
| The recording flow breaks | Step 1 only adds one number to the upload. The patent loop test covers it, and Achia checks it on staging. |
| Echo in the sound | Reaction sound only by default, decided by ear on staging. |
| Slow on older phones | The clip is small (720 wide, at most 20 seconds). "Clip made" measures real times. |
| A reaction to a clip, then a clip of that | It works by itself, because a clip is a normal video. Each round the inner halves get smaller. Accepted. |
| Achia's own forwarding work | Forward keeps working as it does. Its "choose who" screen gets one small hook; if her work touches the same file, the two are joined at merge time. |

## Decisions (answered by Achia, 2026-12-10)

1. **Rule 4:** each merged step ships with the next release, switched off. **OK.**
2. **Names:** "Watch together" and "Share". **OK.**
3. **The invite line:** "Made with Reacti" and the link, nothing else.
4. **Android:** adding Google's Media3 video library is **OK**.
5. **The "choose who" screen:** my call. One screen for both: the Forward picker gets a small hook so Send in Reacti can use it too. People see one familiar screen, and there is one piece of code to keep right. If Achia's forwarding work touches the same file, the two are joined at merge time.
6. **Turning it on for everyone:** only after the privacy policy is live. The policy is rewritten as one page in simple English as pre-work on this branch: `docs/legal/PRIVACY-POLICY-SIMPLE.md`. It goes to the staging admin first, then production with Achia's yes.

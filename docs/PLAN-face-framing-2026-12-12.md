# Plan: the cameraman (face framing for every reaction)

Asked for by Achia on 2026-12-12, to be built overnight up to a staging build.

## The problem, in one paragraph

A reaction is recorded quietly while someone looks at a message. They see no
picture of themselves, so they hold the phone the way people read: low,
tilted, far away. The face ends up high in the picture, off to one side or
small. The reaction circle then shows the middle of the picture: a neck, a
chin, a ceiling. The face was caught, and we throw it away.

## What the research found (2026-12-12)

Three questions: what can Apple and Android do at the moment of recording,
what can they do with a recorded video, and what does our own code allow.

| Idea | What the phone offers | Verdict |
|------|----------------------|---------|
| Light the face, not the ceiling | iPhone does it by itself for every app (face-driven exposure, iOS 15.4+). Android leaves it to each phone maker. | Nothing to build on iPhone. Android needs our own camera code: later. |
| A wider lens | Only iPhone 17, Air and 17 Pro have a wide front camera. Some Android phones allow zooming out below 1x on the front camera; nobody publishes which. | Only helps a few phones and cannot be tried without one in hand: later. |
| The phone frames the face while recording (Apple Center Stage, Android auto-framing) | Center Stage: iPhone 17 family only, and Apple does not say it is saved into a recorded file. Android auto-framing: Android 14+, on unnamed phones, not reachable through the camera plugin we use. | Not tonight. Needs a real iPhone 17 and a change of camera code. |
| Find the face in the recorded video and frame it afterwards | iPhone: Apple Vision, finds faces at any angle, partly hidden, with or without a mask. Android: the built-in finder only knows a face that looks straight at the camera; Google's ML Kit is far better, works without the internet and adds about 7 MB to the Android app (Achia's decision, not in this build). | **This is the plan.** It works on every phone, for every reaction ever sent, and needs no change to the recording. |

So the plan does not touch the recording at all. The patent flow (open,
record, upload) stays exactly as it is.

## What gets built: a cameraman for every reaction

Think of a cameraman who watches the whole reaction once and then decides
how to film it:

1. **He watches the whole reaction**, twice a second, not three moments as
   today. So he knows where the face is from the first second to the last.
2. **He centres the face** in the circle.
3. **He moves in when the face is small** (a phone lying far away), up to
   twice as close (closer than that and the picture turns to mush). He never
   moves in on a face that already fills the circle.
4. **He follows when the face moves**, slowly and smoothly. Because he has
   seen the whole reaction first, he starts moving a moment before the face
   does, like a good cameraman. When the face stays put (most reactions), the
   picture does not move at all.
5. **He ignores a mistake**: a "face" seen in one moment only (a poster, a
   pattern) does not pull the picture.
6. **No face found: nothing changes.** The middle shows, as today.

Where it shows:

* the reaction circle in a chat, for a reaction I received and for my own
  (also inside group clusters, which use the same circles);
* Watch together (replaces the simple face point built today);
* the shared clip (framed on the face and moved in, but still: a still frame
  for the whole clip, not a moving one);
* **not** full screen: full screen shows the whole picture, on purpose.

How it runs:

* All on the phone. Nothing about faces is sent anywhere.
* The reaction is looked at once, in the background, when its circle first
  comes on screen. The answer is kept on the phone, so the next time the
  framing is there at once.
* One reaction at a time, the one that came on screen last first, so a chat
  full of reactions does not heat the phone and the one in view is served
  first.
* **Never for one-time media and never for a sealed message.** Their files
  are not ours to read ahead of the person opening them; they keep the plain
  middle.
* Until the answer is ready the circle shows the middle, then glides to the
  face.

Switch: a new switch `face_framing`, on in the lab and on staging, off in
store builds until Achia has confirmed it on staging. With the switch off the
app is exactly as it is today.

## How it is built (for the builder)

Native code only finds faces; all judgement lives in one piece of Dart, so
both phones behave the same and it can be tested without a phone.

* **Native `trackFace(url or path)`** on the existing `reacti/clip_maker`
  channel, replacing `findFace`. Returns the clip length, how many moments
  were looked at, and for each moment with a face: time, and the face box
  (fractions of the upright picture, from the top-left corner). The biggest
  face of each moment wins. A moment every 0.5 s, at least 6, at most 48.
  * iPhone: `AVAssetImageGenerator` + `VNDetectFaceRectanglesRequest`
    (revision 3 is the default on iOS 15+).
  * Android: its built-in `android.media.FaceDetector` on frames from
    `MediaMetadataRetriever` (ML Kit waits for Achia's yes, see the second
    review); a remote reaction is saved to the cache folder first and
    deleted after.
* **Dart `FaceFraming`** (`lib/features/chat/logic/face_framing.dart`), pure:
  built from the samples, answers `cropAt(time, targetAspect)` and
  `still(targetAspect)`. Rules: too few sightings (under 3 or under 15% of
  the moments) means no framing; a single-moment outlier is dropped (median
  of three); one zoom for the whole clip, from the larger faces seen (the
  face takes about 42% of the frame's height, zoom capped at 2x and never
  below the plain fill); the centre path is smoothed both ways in time (so
  it leads rather than lags); a path that stays within 4% of the picture is
  replaced by one still point; the frame never leaves the picture.
* **Dart `FaceFramings`** (`lib/helpers/face_framings.dart`): one at a time,
  remembers answers in memory and in a small `GetStorage` box of its own
  (newest 300 reactions), keyed by the reaction's address without its query.
* **Widget `FaceFramedVideo`**: draws a video cut to `cropAt(position)`,
  gliding between answers. Used by the two reaction circles (inside the
  existing Flick player, controls untouched) and by Watch together (replaces
  `_CoverVideo`).
* **Shared clip**: `ClipRecipe` takes the still frame from `FaceFraming`
  instead of a face point; the clip key carries the frame so an old clip is
  not reused.

## How it is proven

* **Unit tests** for `FaceFraming`: still face, moving face, small face,
  one false sighting, no face, a face at the very edge, short clip.
* **Widget tests**: the circle shows the middle with the switch off, and the
  face frame with it on; Watch together follows the framing; the patent-flow
  tests stay green untouched.
* **Local drawings** of the circle with a low face, a small face and a moving
  face, before and after, looked at by eye.
* **The lab, on both phones, with a real face**: a short test video of a real
  face (a public-domain portrait) gliding from the top-left to the
  bottom-right of the picture is added to the lab. The lab asks each phone's
  own face finder to track it and checks that the face is found in most
  moments and that its path goes the right way. This is the first proof of
  face finding on a real face on both systems, before any human looks.
* **Then Achia, on the staging build**, on real reactions.

## Found in the first review (2026-12-12, by the builder)

* One-time media and sealed messages must be left alone (added above): a
  one-time file may be readable only once, and a sealed one not at all.
* Zoom cap lowered from 2.2x to 2x: reactions are recorded small (480 lines),
  and beyond 2x a face is more blur than face.
* The face is centred, not placed above the middle: Apple's box is the face
  without the hair, so its centre already sits a little under the middle of
  the head.
* The iPhone simulator is known to refuse Vision on its graphics chip; the
  lab build asks for the processor instead (simulator only).
* With the switch off the circles keep today's code path untouched, rather
  than running the new widget with "no framing".
* **For the privacy policy (Achia, with the lawyer):** the app now looks for
  where a face is in a reaction, on the phone, to frame it. It does not work
  out who the face belongs to and no face data leaves the phone. That
  belongs in the policy text before this is switched on for everyone.

## Found in the second review (a fresh reviewer who had not seen the work)

Changed because of it:

* **The patent flow comes first.** Looking for faces never runs while the
  camera is warming up or recording a reaction; it waits until the camera is
  free. (One read-only line was added to the recorder so this can be asked;
  the recording itself is untouched.)
* **Google's ML Kit is NOT in this build.** It would add about 7 MB to the
  Android app and a question on the Play Store's data form, and it would
  ship with the next Android release even while switched off. That is
  Achia's decision, so Android keeps its own built-in face finder for now
  (it follows the face through the whole reaction like the iPhone, but only
  knows a face that looks at the camera). ML Kit is the next step for
  Android once Achia says yes.
* **Exact moments.** Both phones are asked for the picture at the exact
  moment, not "the nearest stored picture" (often a whole second away),
  which would have made a moving face jump.
* **Two people** watching together are framed together (iPhone).
* **A face that shows only for a while** is centred but not moved in on, so
  the picture never closes in on an empty spot.
* **The shared clip**, which cannot move its frame, uses a frame wide enough
  to hold the face wherever it goes.
* **A video that starts over** (the circle loops) jumps back with its frame
  in one go, no glide across the picture.
* **A second guard for one-time media** inside the finder itself, by the
  address every one-time file carries.
* **A failed look is never remembered as "no face"**; it is tried again the
  next time the reaction is on screen. At most 8 reactions wait in line.
* **Watch together keeps its face framing** whenever Watch together is on;
  only the chat circles depend on the new switch.
* The reaction is downloaded once more on its first view (to be looked at),
  on iPhone as on Android. For Achia to know: a little more mobile data,
  once per reaction per phone.
* The lab's face video is stored lying on its side with a "turn me" note,
  as a real Android recording is, so the lab also proves the phones read it
  the right way up.

Checked by the reviewer and found right: reading a reaction's file a second
time has no effect on the server; sealed messages never show a circle;
my own one-time reaction is a tile, not a circle; the controls, the "watched"
mark and the one-time cover sit outside the video and are not affected.

Found on the way, not part of this work (for Achia): the server names an
uploaded file by a short random name only. Two uploads could in theory get
the same name, and the newer file would replace the older one. Rare at our
size, but worth its own small fix.

## What is deliberately not in tonight's build

* **Anything at the moment of recording.** The research says each option
  either already happens (iPhone lights the face by itself), or works on a
  few phones only and cannot be tried without the phone in hand (wide front
  lens, Center Stage on iPhone 17, Android auto-framing). Next step, with a
  real phone: try recording a larger picture so there is more to frame from.
* **Telling the person their face is not in the picture** (a gentle hint
  after a reaction with no face, or a count of how often it happens). This
  changes what users see, or sends a number off the phone: Achia's decision.
* **Turning a sideways face upright**, a moving frame inside the shared
  clip, sending the framing along with the reaction so the receiver's phone
  need not look for the face. All possible later; none needed for the first
  version.

## Order of work

1. `FaceFraming` + its tests (pure Dart).
2. Native `trackFace` on iPhone and Android, the Dart helper and its store.
3. `FaceFramedVideo`; wire the two circles, Watch together and the clip
   behind the `face_framing` switch.
4. The lab clip with a real face and the lab check.
5. Local checks, drawings, ponytail pass, PR, lab green on both phones.
6. Merge into develop and one staging iPhone build (Achia's instruction of
   2026-12-12: "dont stop till we have a staging build with it").

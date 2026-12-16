---
name: flutter-accessibility
description: Make Reacti app screens (app/lib) usable with VoiceOver and TalkBack, large text, reduced motion and enough contrast in both the light and the dark theme. Covers Semantics labels, tap targets (48dp Android, 44pt iOS), drag alternatives, text scaling with flutter_screenutil, ReactiColors contrast (lime is a fill, never text on white), reduceMotionOf, and flutter_test guideline checks. Load when building or reviewing any widget, icon button, GestureDetector, colour, animation or form in app/lib, or when asked for an accessibility audit.
---

# Accessibility for the Reacti app

Load `clean-code-standards` first. Platforms are iOS and Android only; ignore web and
desktop guidance. No formal conformance level has been set for Reacti: use WCAG 2.2
AA as the working bar for new and changed UI, and treat a full audit or a formal
target as Achia's call. The criteria that matter on mobile are in
[references/wcag-mobile.md](references/wcag-mobile.md).

## The patent trigger is a tap target too

The sealed card (`lib/features/chat/presentation/widget/sealed_media_card.dart`) is
the only entry point to the silent reaction recording. With a screen reader, a
double tap on it opens the media AND starts the recording, exactly like a finger tap.

* Do not add, remove or change what activates it (custom semantics actions, a second
  "open" control, an auto-open) without the patent tests in `flutter-testing` passing.
* Its label already tells a screen reader what it is ("Sealed video from Maya. Tap to
  open."). Any wording about the camera or recording is consent copy, which is a
  product and legal decision: record it in `NEEDS-ACHIA.md` and ask, do not write it.

## Core rules

**Semantics (what a screen reader says)**

* Icon-only buttons: `IconButton(tooltip: 'Send', ...)`; the tooltip becomes the label.
* A tappable `GestureDetector` (the app has dozens) has no role or label. When you
  touch one that acts as a button, use `InkWell` or a button widget, or wrap it in
  `Semantics(button: true, label: '...')`. The sealed card is the precedent:
  `Semantics(button: true, label: _semanticLabel, excludeSemantics: true, child: ...)`.
* `excludeSemantics: true` / `ExcludeSemantics` removes everything inside. Use it only
  when the whole subtree is one action with one label (like the sealed card), never
  around content that holds its own buttons.
* `MergeSemantics` groups a static label and value (name plus "online"); keep
  interactive children outside it.
* Images: `semanticLabel` on meaningful ones (avatars: the person's name);
  `excludeFromSemantics: true` on decorative ones.
* Screen titles: `Semantics(header: true, ...)` when a custom header replaces an AppBar
  (the chat-list header is custom).
* Labels are user-facing text: no long dashes (`test/no_em_dashes_test.dart`).

**Tap targets**

* At least 48x48 dp on Android and 44x44 pt on iOS. Material buttons give 48 by
  default; custom chips, pills, ticks and small icons often do not.
* Sizes scale with `flutter_screenutil` (`.w`, `.r`), so a target that is fine on a
  big phone can shrink below the minimum on a small one. Check at a 320 to 375 wide
  screen, and use `BoxConstraints(minWidth: 48, minHeight: 48)` instead of a fixed
  small `SizedBox` around the hit area.

**Gestures need a non-gesture way too**

* Swipe-to-reply (`SwipeTo` in `receiver_message_widget.dart` and
  `sender_message_widget.dart`) has an alternative: "Reply" in the long-press menu.
  Keep both when you change either.
* Watch together's progress line accepts a tap as well as a drag; keep that.
* A new swipe, drag or long-press-only action needs a visible or menu alternative.
  Under TalkBack an `InkWell` with only `onLongPress` cannot be activated by double
  tap; give it `onTap` or a semantics action.

**Text scaling**

* The app passes the phone's text size through unchanged (`MediaQuery(data:
  MediaQuery.of(context), ...)` in `lib/main.dart`). Do not add
  `withClampedTextScaling` or a fixed `textScaler` to "fix" a layout: that takes
  large text away from people who need it. Fix the layout.
* Never put `Text` in a fixed-height box (`SizedBox(height: 40.h)`); use
  `ConstrainedBox(constraints: BoxConstraints(minHeight: ...))`, let rows wrap, and set
  `maxLines` plus `overflow` only where truncation is acceptable (names, previews).
* Test at 2.0 (Android's maximum) and spot-check higher for iOS (Larger Accessibility
  Sizes go to about 3x).

**Contrast and colour (both themes)**

* Achia uses LIGHT mode; test light first, then dark.
* Use `context.reacti` tokens (`lib/theme/app_theme.dart`), not raw colours:
  `brandFill` is the lime block for filled buttons, selected pills and switch tracks,
  with `onBrandFill` for text on it; `brandAccent` is the colour for brand text and
  icons (darkened lime on light, lime on dark). **Lime is a fill, never text on white.**
* Normal text needs 4.5:1 against its background, large text (about 18pt, or 14pt
  bold) and icons or control outlines need 3:1.
* Colour is never the only signal: a status dot (grey versus green "watched"), a
  selected pill or an error state also needs text, an icon change or a semantics label.

**Motion**

* Use `reduceMotionOf(context)` (`lib/helpers/reduce_motion.dart`), which combines
  Android's "Remove animations" and iOS "Reduce Motion". Skip decorative animation
  (zooms, shimmer across "Tap to open") when it is true; keep functional transitions
  short or swap them for a fade.
* Nothing may flash more than three times a second.

**Status changes and forms**

* Something that changes on its own (send failed, reaction sent, someone typing)
  should be announced: `Semantics(liveRegion: true, child: ...)`, or the
  `SemanticsService` announcement call the pinned Flutter offers (the analyzer flags
  deprecated ones). Check on both platforms; iOS and Android handle live regions
  differently.
* Login, signup and password fields: a visible label, `keyboardType`, and
  `autofillHints` (`AutofillHints.email`, `.password`, `.newPassword`,
  `.oneTimeCode` for the OTP). Never block paste.

## Tests that lock a fix in

Use `pumpInApp` from `test/support/widget_harness.dart`. Set a phone-sized view
first: the default test surface is 800x600 and `flutter_screenutil` scales `.w`
sizes to it, which makes tap targets look about twice their real size.

```dart
testWidgets('the send button is labelled and big enough', (tester) async {
  tester.view.physicalSize = const Size(1125, 2436); // 375x812 at 3x
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final handle = tester.ensureSemantics();

  await pumpInApp(tester, const MyComposer(), theme: AppTheme.light);

  expect(find.bySemanticsLabel('Send'), findsOneWidget);
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
  handle.dispose();
});

testWidgets('the row still fits at double text size', (tester) async {
  tester.platformDispatcher.textScaleFactorTestValue = 2;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await pumpInApp(tester, const MyRow());
  expect(tester.takeException(), isNull); // no RenderFlex overflow
});
```

Run the contrast check in both `AppTheme.light` and `AppTheme.dark`. The existing
example is `test/features/chat/presentation/widget/sealed_media_card_test.dart`
("still tells a screen reader it is a sealed video"). Remember `pumpInApp` wraps the
child in a scroll view, which can hide vertical overflow (see `flutter-debugging`).

## Reviewing or auditing

Write each finding as: file and line, the WCAG criterion ID with its name
("2.5.8 Target Size (Minimum)"), severity (CRITICAL blocks a screen-reader or
switch user completely; MAJOR is a serious barrier; MINOR is friction), and the fix
as before and after Dart. Put anything you cannot judge from code (real contrast over
a photo, reading order on a device) under "needs a device check" rather than guessing.
Fix only what is in scope for the branch; list the rest. Real VoiceOver or TalkBack
checks happen on a staging build, and only if Achia wants to do them; describe what
to try in plain words.

## Reacti rules that override this skill

* Patent trigger behaviour is fixed unless the patent tests prove the change.
* Consent or camera wording is Achia's (and the lawyer's), never invented.
* No new packages for accessibility (no auditing libraries) without Achia's yes.
* Branch, lab green, then ask before merging into develop.

Source: Adapted from VeryGoodOpenSource/vgv-ai-flutter-plugin plugin/skills/accessibility @ bebd978 (MIT); changes: tailored to Reacti.

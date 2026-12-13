# WCAG 2.2 criteria that apply to the Reacti app (iOS and Android)

Level AA includes Level A. Web-only and desktop-only criteria are left out. Cite a
criterion as ID plus name, for example "1.4.3 Contrast (Minimum)".

## Level A

| ID | Criterion | Flutter check in Reacti |
|---|---|---|
| 1.1.1 | Non-text Content | `semanticLabel` on meaningful images and avatars, `tooltip` on icon buttons, `excludeFromSemantics: true` on decoration |
| 1.3.1 | Info and Relationships | real roles (`button: true`, `header: true`); `MergeSemantics` only around static label and value pairs |
| 1.3.2 | Meaningful Sequence | screen-reader order matches what you see; check `Stack` overlays in chat bubbles |
| 1.3.3 | Sensory Characteristics | instructions do not rely only on shape, position or colour ("tap the green dot") |
| 1.4.1 | Use of Color | status (watched, selected, error) also shown with text, icon or label |
| 2.1.1 | Keyboard | every action reachable by switch access and screen reader; no bare `GestureDetector` as a button |
| 2.3.1 | Three Flashes or Below Threshold | nothing flashes more than 3 times a second (sheen, camera flash effect) |
| 2.4.3 | Focus Order | focus moves in a sensible order through dialogs and sheets |
| 2.5.3 | Label in Name | the spoken label contains the visible text ("Tap to open" is in the sealed card's label) |
| 3.3.1 | Error Identification | form errors in text, not only a red border |
| 3.3.2 | Labels or Instructions | every field has a visible label or hint |
| 4.1.2 | Name, Role, Value | `Semantics(label:, button:, selected:, checked:, enabled:)` on custom controls |
| 4.1.3 | Status Messages | async changes announced (`liveRegion`, announcement API) |

## Level AA

| ID | Criterion | Flutter check in Reacti |
|---|---|---|
| 1.3.4 | Orientation | do not lock orientation without a reason (camera and viewer screens may have one: note it) |
| 1.3.5 | Identify Input Purpose | `keyboardType` and `autofillHints` on email, password, name, OTP fields |
| 1.4.3 | Contrast (Minimum) | 4.5:1 normal text, 3:1 large text; check `AppTheme.light` and `AppTheme.dark` |
| 1.4.4 | Resize Text | usable at 2x text (Android max); spot-check iOS larger sizes; no clamping |
| 1.4.11 | Non-text Contrast | icons, control borders, focus rings 3:1 against their background |
| 2.4.6 | Headings and Labels | labels describe the purpose ("Send reaction", not "Button") |
| 2.4.11 | Focus Not Obscured (Minimum) | the keyboard, composer bar, snackbars or sheets never fully cover the focused field |
| 2.5.7 | Dragging Movements | every drag or swipe has a single-tap alternative |
| 2.5.8 | Target Size (Minimum) | WCAG floor is 24x24; Reacti uses the platform minimums 48x48 dp (Android) and 44x44 pt (iOS) |
| 3.2.3 | Consistent Navigation | navigation in the same place on every screen |
| 3.2.4 | Consistent Identification | the same action has the same icon and label everywhere |
| 3.3.3 | Error Suggestion | say how to fix an error when possible |
| 3.3.4 | Error Prevention (Legal, Financial, Data) | destructive actions (delete for everyone, delete account) are confirmable |
| 3.3.8 | Accessible Authentication (Minimum) | paste allowed in password and OTP fields; password managers work; App Lock keeps its passcode fallback |

## Flutter test guidelines (package:flutter_test)

* `androidTapTargetGuideline`: 48x48 dp.
* `iOSTapTargetGuideline`: 44x44 pt.
* `labeledTapTargetGuideline`: every tappable node has a label.
* `textContrastGuideline`: visible text meets 4.5:1 (3:1 for large text).

Use with `await expectLater(tester, meetsGuideline(<guideline>));` after
`tester.ensureSemantics()`, at a phone-sized view (see SKILL.md).

## Platform notes

* TalkBack (Android): double tap activates `onTap`; an element with only a long press
  needs `onTap` or a custom semantics action. Font scale goes to 2x.
* VoiceOver (iOS): text sizes go to about 3x with Larger Accessibility Sizes. Test
  live regions on both platforms; they do not behave the same.
* Both: "Remove animations" (Android) and "Reduce Motion" (iOS) are read together by
  `reduceMotionOf(context)` in `lib/helpers/reduce_motion.dart`.

Source: Adapted from VeryGoodOpenSource/vgv-ai-flutter-plugin plugin/skills/accessibility/references (wcag-criteria.md, widget-mapping.md, platforms/ios.md, platforms/android.md) @ bebd978 (MIT); changes: tailored to Reacti.

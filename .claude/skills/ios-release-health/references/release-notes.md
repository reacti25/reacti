# Writing Reacti release notes

For the App Store "What's New", TestFlight "What to Test", and the Play
notes in `app/android/whatsnew/whatsnew-en-US`. Claude drafts; Achia
approves and pastes into App Store Connect (the Play file is uploaded by
`android-release.yml` from main).

## Where the input comes from

1. `PROGRESS.md`, the "Next release" section (plain language): the
   curated list. Start here.
2. `CHANGELOG.md` and the merged PRs since the last tag:
   `git log $(git describe --tags --abbrev=0)..origin/main --oneline --no-merges`
   (read-only). Drop CI, tests, refactors, dependency bumps, docs.
3. Achia's own words, if she described the release.

Only include changes that are actually in the build being released. A
feature switched off by a flag (for example one still "off" in production)
is not in the notes.

## Shape

- **First line is the hook.** Only the first few lines show before "more"
  on the App Store (about 170 characters). Put the single change people will
  feel most there, as a full sentence.
- Then a few short lines, one change each. Group into New / Better / Fixed
  only if the list is long; skip empty groups.
- Length: App Store What's New up to 4,000 characters, but aim for 300 to
  800. **Play notes: at most 500 characters per language.** TestFlight What
  to Test: say exactly what to try and on which screen.
- Promotional text (App Store, 170 characters, changeable without a new
  build) is optional; draft it only if Achia asks.

## Voice

Reacti's existing notes are the model (`app/android/whatsnew/whatsnew-en-US`):

```
A new look, in dark and in light.
Chats and sealed photos and videos open at the tap.
Reactions you receive play by themselves, muted. Tap for sound.
```

- Plain, friendly, short words. Talk to the person ("you", "your
  friends"). Say what they can now do or what got better, not how it was
  built.
- Specific beats vague: "Photos open at the tap" not "performance
  improvements".
- A fix is described by what the person noticed: "Videos no longer freeze
  after a few seconds."
- Use the app's own words: reaction, sealed photo, one-time media, friends,
  group. No internal names (no PR numbers, flags, "Phase 2", class names).

## Never

- **No long dashes** (em dash or en dash) anywhere. Rewrite the sentence
  with a full stop, a comma or a colon instead of swapping in another dash.
  `app/test/no_em_dashes_test.dart` does not scan release notes, so check:
  `grep -nP "[\x{2013}\x{2014}]" app/android/whatsnew/*` should print nothing
  (and the same for any text you hand Achia).
- "Bug fixes and improvements" as the whole note.
- Version numbers as a heading, competitor names, mentions of the other
  platform ("now like Android"), self-praise, keyword stuffing (these notes
  are not indexed for search).
- Promises about features that are switched off or not yet confirmed on
  staging.
- Anything that downplays the reaction recording. If a release changes how
  reactions are recorded or shown, say so clearly; honesty here protects the
  app in review.

## Languages

The app and store listing are English today (the Play folder has only
`whatsnew-en-US`). If more languages are added, translate meaning, not
words, keep the same facts, and check each version against its limit.

## Hand-off to Achia

Give her: the final text, the character count (and the 500 limit for
Play), and where it goes (App Store Connect, this version, What's New; or
the Play file in a PR). She pastes and submits; Claude does not.

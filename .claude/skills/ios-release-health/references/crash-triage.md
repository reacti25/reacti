# Crash triage for Reacti (iOS first, works for Android too)

Read-only work: fetch, group, explain. A fix is a normal change (branch,
test, lab, staging, Achia confirms).

## Sources, in order of trust

1. **Sentry** (`sentry_flutter` 9, EU region, organisation `reacti`). Both
   platforms, staging and production in one project, separated by the
   `analytics_env` tag. Dart stack traces are readable (release builds are
   not obfuscated). Native iOS frames may be unsymbolicated: no workflow
   uploads dSYMs to Sentry today.
2. **App Store Connect, TestFlight, Crashes and Feedback** (web). Testers'
   crash reports and screenshots per build. Achia can open it; Claude only
   sees what she shares (or the optional `asc` CLI, read-only, if she ever
   installs it).
3. **PostHog** product events, for the "what was the person doing" side:
   screen views and funnel steps around the crash time.

## Pull the digest (read-only)

`scripts/analytics/perf_digest.py` prints performance plus, when a Sentry
token is present, the top errors with a `CRASH` or `kept running` verdict:

```sh
export POSTHOG_READONLY_KEY=...   # read-only PostHog key, never committed
export SENTRY_READ_TOKEN=...      # read-only Sentry token; locally kept under .local-secrets/
python scripts/analytics/perf_digest.py --env production --days 7
python scripts/analytics/perf_digest.py --env staging --days 7
```

Load the tokens from the local secret files into the environment yourself;
never print them, never paste them into chat, and never ask Achia to paste
them (rule 20). If a token is missing, say which one and stop.

**Read the verdict column, not Sentry's crash-free figure.** Sentry SDK 9
counts an unhandled Dart error as a crashed session even though the app
keeps running (moving to SDK 10 is a separate decision; it needs iOS on Swift
Package Manager and Android API 26, see `docs/PLAN-android-quality-2026-11-12.md`).

## Group and rank

For each build in question (staging builds are 1000 + run number; production
builds use the pubspec build number):

1. **Total**: events and people in the window.
2. **Top signatures**: group by error type and top in-app frame, rank by
   people affected, then events.
3. **Real crash or kept running**: a real crash ends the session; a handled
   or unhandled Dart error that left the app running is a bug, but not a
   crash.
4. **Builds affected**: first build seen, still present in the latest?
5. **Device and OS split**: one odd device can dominate (in 2026-11 a single
   emulator-like device held most of Android's slow frames). Say so instead
   of quoting an average.
6. **Timeline**: when it started; does it line up with a release or a
   backend deploy? A crash that starts right after a backend deploy, on the
   old app, points at an API-shape change (the black chat screen incident
   in `clean-code-standards` Part 2: app first, contract tests).

## Locate it

- Map the top in-app frame to a file under `app/lib/` and find the test that
  should have caught it (`app/test/` mirrors `lib/`).
- Native iOS frames: `AppDelegate.swift` (call status, secure screen),
  `ClipMaker.swift` (shared clip), or a plugin. A plugin crash usually means
  an upgrade, not a patch.
- Anything in the reaction recorder, blur/unblur or upload path is
  north-star territory: reproduce in the patent harness
  (`app/test/features/chat/widget/patent_flow_interactive_test.dart`) and the
  lab's `patent_loop_test`.

## Summary for Achia (plain words, short)

```
Crashes, <app> <build or version>, last <N> days
Real crashes: <n> people (<n> events). Errors that kept the app running: <n>.
1. <what the person saw, in plain words>: <n> people, builds <a..b>, mostly <device/OS>.
   Cause: <one sentence>. Fix: <one sentence>, needs a new build: yes/no.
2. ...
Nothing urgent / Urgent: <why>.
```

No stack traces in the message to Achia unless she asks; keep them for the
PR.

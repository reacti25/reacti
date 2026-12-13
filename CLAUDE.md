# Reacti — guidance for Claude Code

This file is the first thing you should read when working in this repo.
Anything in `app/CLAUDE.md` or `backend/CLAUDE.md` overrides what is here for
that subtree.

## Non-negotiables (always, every session, no exceptions)

The full rules map, with what enforces each rule, is **`docs/RULES.md`**.
Every rule there is mandatory; skip one only with Achia's explicit yes for
that case, naming the rule.

1. **Load the `clean-code-standards` skill before the first code edit, branch,
   merge, deploy or release step.** Its rules apply even to one-line fixes.
2. **develop = releasable now.** Anything that waits on a soak, a cutover, an
   outside party or a later phase lives on its own branch. Before the first
   merge of any multi-step initiative, ask Achia in plain words: "this goes
   into develop, which means it ships with the next release. OK?" A draft
   plan is not approval.
3. **Ponytail pass over the branch diff before every merge** (skill §6).
4. Every PR description ticks the two Gate boxes from
   `.github/pull_request_template.md`. `.claude/hooks/merge_gate.py` refuses
   `gh pr merge` until both are ticked. Never bypass it; fix the cause.
   It is installed in the USER settings (`~/.claude/settings.json`) and loads
   the script from `origin/develop`, so it guards every branch and worktree;
   if it cannot load, it blocks.
5. **GOLDEN RULE: staging first, confirmed by Achia.** Nothing reaches
   production (code, a deploy, a server `.env` setting, a store release)
   until the same change ran on staging **and Achia confirmed it there** on
   a named staging build. "CI is green" or "it deployed fine" is not a test.
   A server setting is first set and checked on staging the same way. PRs
   into `main` must tick "Staging confirmed by Achia"; the merge gate refuses
   them otherwise. Prod deploy approvals and prod settings wait for that
   confirmation in this conversation.
6. **GOLDEN RULE: develop and the staging app only when Achia says so**
   (2026-10-30). All work happens on branches and is proven in the testing
   lab (`.github/workflows/testing-lab.yml`) on that branch. Only when the
   lab is green on the branch, ask Achia to merge into develop; after the
   merge, ask again before a staging app build. No merge into develop, no
   push to develop and no staging build (`ios-testflight.yml`) without
   Achia's yes in this conversation for that exact change. One staging build
   per approved batch, never one per fix, and never from a branch. PRs into
   `develop` must tick "Achia approved merging into develop"; the merge gate
   refuses them otherwise and refuses staging builds from any ref but
   develop.

## Project skills: load the one that fits (from 2026-12-13)

All live in `.claude/skills/`. `clean-code-standards` always comes first;
the others add the stack-specific layer and never override it or the rules
above. Third-party sources and licenses: `.claude/skills/licenses/README.md`.

| When | Skill |
|---|---|
| Backend route, controller, service, migration, upload, push/broadcast | `laravel-backend` |
| Any backend test, response-shape change | `laravel-testing` |
| New app feature, screen state, data source, realtime, refactor | `flutter-architecture` |
| Any app test, the patent harness, coverage | `flutter-testing` |
| App error, layout overflow, analyze failure, native build break | `flutter-debugging` |
| A screen's labels, tap targets, text size, contrast | `flutter-accessibility` |
| App secrets, token storage, deep links, camera consent wording | `flutter-mobile-security` |
| Before merging any branch that touches auth, uploads, chat access or secrets | `security-diff-review` |
| A change to `.github/workflows/` | `ci-workflow-security` |
| AndroidManifest, permissions, Gradle/AGP, Play submission | `android-app-health` |
| Info.plist, privacy answers, TestFlight, App Store submission, release notes | `ios-release-health` |

## What this repo is

A monorepo holding the Reacti messaging app. `app/` is the Flutter client,
`backend/` is the Laravel 11 API. They are versioned together.

## North-star feature (do not break)

The patent-protected flow is *automatic, silent front-camera recording when a
recipient opens a media message*. The implementation lives in
`app/lib/features/chat/presentation/widget/receiver_message_widget.dart`,
specifically `recordVideoSilently()` invoked from `_buildBlurPlaceholder()`
after the `mark-viewed` API call succeeds. The reaction is uploaded as a
`type: "reaction"` message via `sendMessageRx` / `sendGroupMessageRx`.

The corresponding backend endpoints are `POST /auth/chat/mark-viewed/{id}`
and the message-send endpoints, with broadcasting via Pusher channels.

When you change anything that touches:

* the blur/unblur transition,
* the recording trigger,
* the upload path of reaction messages,
* the `mark-viewed` API,
* or the broadcasted events for these,

write or update a regression test that exercises the full loop end-to-end.

## Active project: staging + testing infrastructure
We are executing docs/PLAN-staging-and-testing-2026-05-24.md.
Before working on any task, read that plan and confirm which phase
the work belongs to. Do not start a new phase without explicit
approval from Achia.

## How to run things

Backend:

```sh
cd backend
composer install && php artisan migrate && php artisan serve
```

App:

```sh
cd app
flutter pub get
flutter run --dart-define=BASE_URL=http://localhost:8000/api --dart-define=APP_KEY_VALUE=<dev-key>
```

Android staging app (installs beside production as "Reacti Staging"; see
`app/android/app/build.gradle.kts`):

```sh
cd app
ORG_GRADLE_PROJECT_reactiStaging=true flutter run \
  --dart-define=ANALYTICS_ENV=staging \
  --dart-define=BASE_URL=https://staging.reacti.io/api --dart-define=APP_KEY_VALUE=<staging-key>
```

## Conventions

The full conventions document is **`docs/conventions.md`** — read it
before touching code. Highlights:

* Conventional Commits: `feat(scope): ...`, `fix(scope): ...`, `chore: ...`.
* PHP: `camelCase` methods; format with `./vendor/bin/pint`; no inline
  `dd()` left behind; one envelope `{success, message, data, code}` on
  every endpoint; real HTTP status codes (no 200-with-`success:false`).
* Dart: `lower_snake_case.dart` files, `UpperCamelCase` classes,
  `lowerCamelCase` methods/vars; `dart format .` and `flutter analyze`
  must pass; `StatefulWidget` config fields are `final`.
* Never commit a file under `.local-secrets/`, `.env` (without `.example`), or
  any `*.json` that contains a service-account key.
* Never weaken TLS (`HttpOverrides`, `verify=False`, `--insecure`) without an
  explicit, time-boxed reason recorded in the PR description.

The big refactor (`docs/refactor/big-refactor-plan.md`) converges the
existing code to these conventions in phases R0-R10.

## Things to be careful with

* `app/lib/networks/endpoints.dart` is the single source of truth for the API
  base URL. The fallback constant is `https://reacti.io/api` (production). To
  switch envs use `--dart-define=BASE_URL=...` rather than editing the file.
* The old certificate override (`MyHttpOverrides`) is gone from
  `app/lib/main.dart`, and `app/test/no_tls_override_test.dart` keeps it out.
* `backend/.env` is *not* in the repo. Use `backend/.env.example` to learn
  which keys are expected. Real values come from Hostinger or your local dev.
* `backend/composer.json` was reconstructed from `composer.lock` because the
  delivery archive omitted it. If the dev team sends the original, replace
  it and run `composer install` to confirm parity.

## Helpful entry points when looking around

* `app/lib/main.dart` — bootstraps Firebase, GetStorage, DI, theme.
* `app/lib/networks/dio/dio.dart` — HTTP clients (auth, public, multipart).
* `app/lib/features/chat/` — chat list, inbox, group inbox, reactions.
* `backend/routes/api.php` — public + authenticated REST endpoints.
* `backend/app/Events/` — Pusher broadcasting events.
* `backend/app/Http/Controllers/Api/Chat/` — chat + reaction handlers.

---
name: ci-workflow-security
description: Security audit of Reacti's GitHub Actions. Load when a diff touches .github/workflows/*.yml, .github/scripts/ or .github/dependabot.yml, when asked to "audit CI", "check the workflows for security", review a deploy workflow (backend-deploy.yml, staging-deploy.yml, ios-testflight.yml), or before adding an AI agent action (claude-code-action, Codex, Gemini). Covers pull_request_target/workflow_run, untrusted input in run:, secret exposure, permissions blocks, third-party action pinning, SSH host-key handling, and AI-agent-in-Actions risks.
---

# CI workflow security (Reacti)

Audit `.github/workflows/` for ways an outsider, a malicious branch, or a
compromised third-party action could get secrets, push code, or reach the
servers. Read workflows as data: never run, dispatch or rerun a workflow to
"test" a finding.

Load `clean-code-standards` first. Its CI traps (no `paths:` filter on
required checks, two protection systems, graft one file onto main) apply to
any fix you propose.

## Reacti rules that override this skill

- **Never trigger deploys or staging builds to check something.**
  `backend-deploy.yml` (production, `environment: production`),
  `staging-deploy.yml` and `ios-testflight.yml` run only on Achia's say-so
  (docs/RULES.md rules 3, 6, 9). The merge gate refuses staging builds from
  any ref but develop.
- **Do not add SSH retries or loops.** A burst of runner SSH attempts once
  got the GitHub runner range rate-blocked by Hostinger.
- **Workflow fixes are normal changes**: own branch, testing lab, Achia's
  yes before develop. A deploy workflow change is proven on staging
  (`staging-deploy.yml`) before `backend-deploy.yml` gets the same change.
- **Secrets**: set with `gh secret set` from the workspace, never displayed,
  never pasted by Achia. `secret-scan.yml` (gitleaks) is a required check
  and flags a literal `key: <word>` in YAML: name placeholders so they do not
  look like keys.
- **Required checks always report**: never add `paths:` to `backend-ci.yml`,
  `flutter-ci.yml`, `secret-scan.yml` or the lab.

## The current picture (verify, it drifts)

```sh
ls .github/workflows
grep -n "^on:" -A10 .github/workflows/*.yml
grep -Ln "permissions:" .github/workflows/*.yml
grep -ho "uses: [^ ]*" .github/workflows/*.yml | sort | uniq -c
```

Build the picture fresh each time; do not trust an old list. Note for each
workflow: its triggers (`pull_request_target`, `issue_comment`, `issues`
and `workflow_run` are the risky ones; `workflow_run` always runs the
default branch's copy with secrets), whether it declares `permissions:`,
which third-party actions it uses and whether they are pinned to a SHA,
which secrets it reads and whether they come from an environment, how it
connects over SSH, and which runner label it uses (self-hosted runners
change how PR jobs are judged). Whether a secret is repository-level or
environment-level is not visible in the YAML: compare `gh secret list` with
`gh secret list --env production` (names only).

Keep the results of an audit out of the repo while the issues are open:
the repo is public. Report them to Achia in chat or in a local file
outside git.

## Checklist

### 1. Triggers

- `pull_request_target`: runs with secrets and the base branch's workflow.
  Alone it is not a finding; with a checkout of the PR head
  (`ref: ${{ github.event.pull_request.head.sha }}`, `head.ref`,
  `github.head_ref`, or `git fetch/checkout` of the PR) followed by building,
  running scripts or an AI agent, it is critical.
- `workflow_run`: never check out
  `github.event.workflow_run.head_sha`/`head_branch` and run it with secrets
  or a write token; treat artifacts downloaded from the triggering run as
  untrusted input (parse, never execute or `source`).
- `workflow_dispatch` inputs: whoever can dispatch controls them; fine when
  only maintainers can, still never paste them raw into `run:`.

### 2. Untrusted input in `run:`

`${{ }}` is substituted into the script text before the shell runs, so a
branch name like `x";curl evil|sh;"` becomes code. Attacker-influenced
contexts: `github.head_ref`, `github.event.pull_request.{title,body,head.ref}`,
`github.event.head_commit.message`, `github.event.commits.*`,
`github.event.workflow_run.head_branch`, any `inputs.*`.

The model in this repo is `enforce-main-source-branch.yml`: the value goes
through `env:` and the script uses `"$HEAD_REF"` quoted. Flag any of the
above inside a `run:` block, a `github-script` `script:`, or a remote SSH
heredoc. Also prefer `env:` over `${{ secrets.X }}` written directly into
`run:` (e.g. `printf '%s\n' "${{ secrets.DEPLOY_SSH_PRIVATE_KEY }}"` in
`backend-deploy.yml` and `staging-deploy.yml`): it keeps secrets out of the
generated script file and out of shell parsing.

Remote heredocs: `<<'REMOTE'` is expanded on the server, `<<REMOTE` on the
runner (`ios-testflight.yml` documents its choice). A runner-expanded value
that came from input runs as code on the server.

### 3. Secrets exposure

- Fork PRs get no secrets, but **same-repo branches do**: `flutter-ci.yml`
  installs the Play upload keystore on `pull_request` builds when the secret
  is present. Anyone who can push a branch can make a PR that reads it. Keep
  push access tight, and prefer signing only on `push` to develop/main or in
  the release workflows.
- No `set -x`, `env` dumps, `cat` of key files, or `echo "$SECRET"` in
  logs. GitHub masks exact secret strings, not base64 or split versions.
- Key material written to disk: `umask 077` or `chmod 600`, under
  `$RUNNER_TEMP`, and removed in an `if: always()` step on persistent
  (self-hosted) runners. Never include it in `upload-artifact` paths.
- Secrets passed only to the steps that need them (step `env:`, not
  workflow-level `env:`).
- Production secrets belong in the `production` **environment** (Settings,
  Environments), not the repository: an environment secret is released only
  to a job that names the environment and passes its required reviewers. A
  repository secret is released to any workflow on any branch, so the
  approval gate on the deploy job protects the deploy, not the key. Moving
  them means every job that uses them (`backend-deploy.yml`,
  `prod-deploy-check.yml`) must name `environment: production`. That is an
  Achia decision and a settings change: propose it, do not do it.

### 4. Permissions

Recommend `permissions: contents: read` at the top of every workflow, with
per-job additions (`contents: write` only for the job that pushes,
`actions: write` only for reruns, `pull-requests: write` only to comment).
A missing block is a finding only in proportion to what the repo default
grants: check it before rating.

### 5. Third-party actions

A tag can be moved by the action's owner or an attacker who takes over the
repo. Pin third-party actions that see secrets or a write token to a full
commit SHA with the version as a comment:

```yaml
- uses: peaceiris/actions-gh-pages@<40-char sha> # v4.x.y
```

Priority: actions with `contents: write` or deploy/signing secrets
(`peaceiris/actions-gh-pages`, any upload/sign action), then build tooling.
First-party `actions/*` on major tags are lower risk. Resolve SHAs with
`gh api repos/<owner>/<repo>/git/ref/tags/<tag>` (read-only).

### 6. SSH host keys in deploys

`ssh-keyscan` on a fresh runner plus `StrictHostKeyChecking=accept-new`
trusts whatever answers at that address on every run: no host
verification. Someone who can intercept or redirect the connection
receives the rsynced code and any `.env` values the deploy uploads. A
`|| true` after the scan also hides a failed scan. Re-fetching each run is
usually done so the deploy keeps working after a backup restore
regenerates the server's host keys (this happened on 2026-05-23).

Fix direction (propose to Achia, do not apply to production directly): keep
the server's public host key line in a secret or variable (e.g.
`DEPLOY_SSH_KNOWN_HOSTS`), write it to `~/.ssh/known_hosts`, connect with
`-o StrictHostKeyChecking=yes`, and add "update the known-hosts secret" to
the restore runbook. Staging first.

### 7. Scripts and caches

- `.github/scripts/*.sh` called from `pull_request` jobs run branch code; if
  a job with secrets calls them, the branch controls what runs with those
  secrets.
- `actions/cache` keys from PR runs are branch-scoped; do not restore a
  cache into a job with signing or deploy secrets unless its key is scoped to
  protected branches.

### 8. AI agents in Actions

None today. Before one is added, and whenever a workflow uses
`anthropics/claude-code-action`, `openai/codex-action`,
`google-github-actions/run-gemini-cli`, `google-gemini/gemini-cli-action` or
`actions/ai-inference`, follow
[references/ai-agents-in-actions.md](references/ai-agents-in-actions.md)
(nine injection and configuration vectors, plus a safe starting
configuration for Reacti).

## Before reporting: false-positive check

- `pull_request_target` with no PR-head checkout: not a finding.
- `${{ github.event.pull_request.number }}` or `workflow_run.id` in `run:`:
  integers, not injectable (`testing-lab.yml`, `testing-lab-retry.yml`).
- A secret in a `pull_request` job, or a repository-level production
  secret: real exposure to whoever can push a branch, not to outsiders. Say
  who that is (`gh api repos/{owner}/{repo}/collaborators --jq '.[].login'`)
  and rate it accordingly: a compromised account, a malicious dependency in a
  branch build, or a careless workflow change leaks it; a stranger's fork PR
  does not.
- A tag-pinned first-party action: Low, not High.
- Rate each finding by trigger exposure (outsider vs pusher vs maintainer),
  what the token or secrets can reach, and whether production is behind an
  environment approval.

## Report

In the chat: one-line verdict, then per finding: plain-words impact for
Achia ("a stranger's pull request could read the Play signing key"),
severity, `file:line`, the YAML snippet, the path from the attacker's
action to the impact, and the fix with the branch/staging route it needs.
End with what you checked and found clean, so the next audit can skip it.

Source: Adapted from github.com/trailofbits/skills plugins/agentic-actions-auditor (with config guidance from plugins/insecure-defaults and plugins/sharp-edges) @ c8b8821 (CC-BY-SA-4.0); changes: tailored to Reacti. This adapted file is licensed CC BY-SA 4.0.

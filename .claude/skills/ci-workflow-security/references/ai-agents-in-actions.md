# AI agents in GitHub Actions

Reacti runs no AI agent in Actions today. Read this before one is added
(for example `anthropics/claude-code-action` for PR review) and whenever a
workflow contains one of:

| `uses:` prefix (ignore the `@ref`) | Agent |
|---|---|
| `anthropics/claude-code-action` | Claude Code Action |
| `openai/codex-action` | OpenAI Codex |
| `google-github-actions/run-gemini-cli` | Gemini CLI |
| `google-gemini/gemini-cli-action` | Gemini CLI (legacy) |
| `actions/ai-inference` | GitHub AI Inference |

Also follow job-level `uses:` (reusable workflows) and local composite
actions (`uses: ./...`) one level deep: an agent can hide there.

## The model

An agent in CI is a program that follows instructions found in its input,
running with the job's token and secrets. Anyone who can put text into that
input can try to steer it (prompt injection). The questions are: who can
reach the input, what can the agent do, and what consumes its output.

Attacker-controlled text includes issue and PR titles and bodies, comments,
review bodies, branch names (`github.head_ref`), commit messages and author
names, discussion text, `workflow_dispatch` inputs, and any file in a
checked-out PR branch.

## Capture for each agent step

- Prompt fields: Claude `prompt` (v1) or `direct_prompt` / `override_prompt`
  (v0.x, still common; read the field names in the file, not the `@ref`);
  Codex `prompt`, `prompt-file`; Gemini `prompt`; AI Inference `prompt`,
  `system-prompt`, `system-prompt-file`.
- Tool and sandbox config: Claude `claude_args` (`--allowedTools`,
  `--disallowedTools`, `--append-system-prompt`) or v0.x `allowed_tools`,
  `disallowed_tools`, `custom_instructions`, plus `settings`; Codex
  `sandbox`, `safety-strategy`, `codex-args`; Gemini `settings` JSON.
- Who can trigger: Claude `allowed_non_write_users`, `allowed_bots`,
  `trigger_phrase`; Codex `allow-users`, `allow-bots`.
- Workflow context: `on:` triggers, `env:` at workflow, job and step level,
  `permissions:`, which secrets the job can read.

## The nine vectors

Injection paths (A to G) and amplifiers (H, I).

| | Vector | Look for | Not a finding when |
|---|---|---|---|
| A | Env var intermediary | `env: X: ${{ github.event.issue.body }}` (any scope) and the prompt reads `$X` or tells the agent to read it. The prompt has no `${{ }}` and looks clean | the env value is an integer or a trusted context |
| B | Direct expression | attacker context inside a prompt field: `prompt: "Review: ${{ github.event.pull_request.body }}"` | only `.number`, `.id`, repo name |
| C | Runtime fetch | the prompt tells the agent to run `gh issue view`, `gh pr view`, `gh pr diff`, `gh api` on attacker-authored content; the YAML only shows the number | the fetched object is maintainer-only |
| D | `pull_request_target` + PR checkout | trigger plus `actions/checkout` with `ref:` = PR head sha/ref or `github.head_ref`, or `git fetch` of the PR; the agent reads attacker files with base-repo secrets | checkout has no `ref:` (base branch) or uses `base.sha` |
| E | Logs into prompt | build/test output, `steps.*.outputs.stderr`, artifacts from a `workflow_run`, or dispatch inputs carrying logs fed to an "auto-fix CI" agent; attacker code shapes the error text | logs come only from protected-branch runs |
| F | Expandable "safe" tools | allowlists like `Bash(echo:*)`, `Bash(cat:*)`, `Bash(printf:*)`: the shell runs `$(...)` before the allowed command, so `echo $(env)` dumps secrets | no shell tool at all |
| G | Eval of agent output | a later step puts `${{ steps.<agent>.outputs.* }}` into `run:` through `eval`, `$()`, backticks, unquoted expansion, or builds a shell command from parsed JSON | output only posted as a comment, written to a file, or compared in `if:` |
| H | Dangerous sandbox | `--allowedTools Bash(*)` / `allowed_tools: Bash(*)`, broad `Bash(curl:*)`, `settings:` file with hidden permissions, Codex `danger-full-access` or `safety-strategy: unsafe`, Gemini `"sandbox": false` or `--yolo` | |
| I | Wildcard allowlists | `allowed_non_write_users: "*"`, `allowed_bots: "*"`, `allow-users: "*"`, `allow-bots: true` | named users only |

H and I are not injection paths by themselves: alone they are Low or Info;
next to any of A to G they raise that finding's severity.

## Severity

Raise for: external triggers (`pull_request_target`, `issue_comment`,
`issues`, `discussion`), wildcard allowlists, broad tools, write
permissions, deploy or signing secrets reachable from the job, direct
injection (B) over multi-hop (A, C, E). Lower for: `push` to protected
branches, maintainer-only `workflow_dispatch`, read-only token, no secrets,
fork PR context.

Each finding: vector name, severity, file and step with line, one sentence
of impact, the YAML evidence, and a numbered data flow from the attacker's
action ("opens a PR whose description says ...") through every hop
(mark hops that only happen at runtime) to the consequence ("agent pushes
code or reads secrets with the job's token").

## A safe starting point for Reacti

If Achia approves an agent workflow (a workflow change: branch, lab, her
yes), start from these constraints and justify any loosening in the PR:

- Trigger on `pull_request` (fork PRs then run without secrets) or
  maintainer `workflow_dispatch`; never `pull_request_target`,
  `issue_comment` or `issues` unless the agent has no secrets, no write
  token and no tools.
- `permissions: contents: read` plus at most `pull-requests: write` to
  comment. No deploy, signing, SSH, store or analytics secrets in the job
  (a repository secret can be read by any new job).
- No attacker text in the prompt, directly or via `env:`; give the agent the
  PR number and let it read the diff, knowing the diff itself is untrusted.
- No `Bash(*)`; a short allowlist of exact read-only commands; no `echo`,
  `cat`, `curl`, `gh api` with a write token.
- Leave `allowed_non_write_users` and `allowed_bots` unset (write-access
  users only).
- Its output is only ever posted as a comment; never `eval`, never used to
  build shell commands, never auto-merged. The merge gate and Achia's yes
  still decide every merge.
- Pin the action to a commit SHA (section 5 of the main skill).
- Never let it run deploy, staging build or release workflows.

---

Source: Adapted from github.com/trailofbits/skills plugins/agentic-actions-auditor (SKILL.md, references/foundations.md, vector-a..i, action-profiles.md, cross-file-resolution.md) @ c8b8821 (CC-BY-SA-4.0); changes: tailored to Reacti. This adapted file is licensed CC BY-SA 4.0.

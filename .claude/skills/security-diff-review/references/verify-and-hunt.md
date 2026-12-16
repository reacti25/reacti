# A. False-positive check, B. variant hunt

## A. Is this finding real?

Reviewers (and LLMs especially) see bugs in code that only looks dangerous,
and rate them too high. Every suspected issue goes through these steps
before it is reported. Finish all steps even if one already fails, then give
the verdict.

### Step 0: restate the claim

Write, in one or two sentences each:

- **Claim**: e.g. "user B can mark user A's message as viewed through
  `POST /api/auth/chat/mark-viewed/{id}`".
- **Root cause**: the missing or broken protection, with `file:line`.
- **Trigger**: the exact request an attacker sends.
- **Impact**: what they gain (read a one-time photo, see another user's
  reaction video, impersonate, flood).
- **Attacker**: unauthenticated internet user, any logged-in user, a friend,
  a group member, an admin. Most Reacti findings need "any logged-in user"
  at most: signing up is free.
- **Bug class**: logic/authorization, injection, information disclosure,
  crypto, denial of service, race.

Half of false positives fall apart here: the claim does not make sense when
stated precisely.

### Step 1: trace the data

From the HTTP request (or websocket subscription, or push payload) to the
sink, list every layer and what it checks:

`routes/api.php` middleware (`auth:api`, `throttle`) -> Form Request rules
and `authorize()` -> controller -> service query scopes -> model
(`$fillable`, casts, `$hidden`) -> response / broadcast.

Look for the guard that makes it safe. Common ones in Reacti: the query is
scoped by `receiver_id`/`sender_id`, a scoped `exists:` rule, a friendship
or block check in the service, the channel callback, `hash_equals` on a
signature, Laravel's automatic escaping in `{{ }}`, Eloquent bindings.

If the path crosses three or more layers with conditions, or involves
queues, broadcasts or two requests racing, slow down: write each hop with
`file:line` before concluding.

### Step 2: exploitability

- **Reachable**: is there a route or channel an attacker can actually call?
  Dead code that nothing calls is still worth a Low note, not a High.
- **Controlled**: does the attacker control the value that matters? Values
  from `config()`, the DB written by the server, or `Auth::id()` are not
  attacker-controlled; route parameters, body fields, headers, file names
  and message text are.
- **Race**: for a race claim, show two requests can really interleave
  (e.g. two `mark-viewed` calls stamping `one_time_opened_at`) and what the
  second one gains.

### Step 3: impact

Real impact: someone reads, changes or deletes data that is not theirs,
acts as someone else, gets a credential, or takes the service down cheaply.
Not security impact: a 500 on malformed input with nothing leaked, a failed
cleanup when the primary control holds (one-time media that is already
unfetchable after the window, even if the file deletion lags).

### Step 4: proof sketch

```
Data flow: [request] -> [layer that should stop it] -> [sink] -> [impact]
Attacker controls: [which field]
Steps: 1. log in as B  2. POST /api/auth/... with A's id  3. response shows ...
```

Best proof: a failing PHPUnit Feature test in a scratch branch (SQLite,
`RefreshDatabase`, `actingAs($b, 'api')`). Never prove against staging or
production data.

### Step 5: devil's advocate (answer all seven)

Against the finding:
1. Am I reacting to a scary-looking pattern rather than a traced path?
2. Am I treating server-controlled data as attacker-controlled?
3. Did I actually show the condition can happen (both sides null, id 0,
   empty secret)?
4. Is this a defense-in-depth gap while the primary control still holds?
5. Could I be imagining this? Re-read the code.

For the finding:
6. Am I dismissing it only because the exploit takes several steps?
7. Did I assume a check exists that I have not actually read? Find it, or
   drop the assumption.

### Step 6: gates and verdict

| Gate | Passes when |
|---|---|
| Reachability | a real route/channel/job leads there and the attacker can call it |
| Control | the attacker controls the deciding value |
| Impact | real security impact as in step 3 |
| Proof | the sketch or test shows trigger and impact |
| Conditions | any null/zero/empty/race condition is shown to be possible |
| Environment | no framework or platform protection blocks it entirely (middleware, escaping, bindings, Keychain) |

Verdict format:

```
#1 TRUE POSITIVE - <endpoint> acts on any message id (<file>:<line>)
#2 FALSE POSITIVE - "unscoped GroupMessage::find" in GroupMessageController::markAsViewed;
   the next lines return 403 unless $message->group->isMember($userId)
```

(#2 is a real example from the repo: `find(` alone is not a finding when an
explicit ownership or membership check follows it.)

When checking several findings, do step 0 for all first, then check whether
two rejected findings combine into a real attack chain.

## B. Variant hunt: where else is this bug?

Use after a true positive (yours or someone else's). Not for first
discovery.

### 1. Root cause as one sentence

"[Untrusted input] reaches [dangerous operation] without [protection]", or
for logic bugs the broken rule: "a member may only act on messages of groups
they belong to; `X` acts on any message id".

Expand it into concrete axes, grounded by grep (do not invent names):

- Sibling code: 1:1 vs group (`ChatController` / `GroupMessageController`,
  `OneTimeMediaService` / `GroupOneTimeMediaService`), app API vs admin
  (`Web/Backend/`), send vs edit vs delete vs forward.
- Related identifiers: `receiver_id`, `sender_id`, `user_id`, `owner_id`,
  `member`, `room_id`, `group_id`.
- Same API misuse: every `getClientOriginalExtension()`, every `->find(` on
  a request id, every `env(` in `app/`, every `{!!`.
- Data edge cases: null on both sides, 0, empty string, empty array.

### 2. Exact match first

Write a search that matches only the known instance and confirm it hits. If
it matches nothing, you have misunderstood the bug.

Use the Grep tool, or `git grep` in a shell (ripgrep is not installed on
Achia's PC):

```sh
git grep -n 'Chat::find($message_id)' -- backend/app
```

### 3. Generalize one element at a time

```sh
git grep -nE 'Chat::find\(' -- backend/app                      # any variable
git grep -nE '(Chat|GroupMessage|Room)::find\(' -- backend/app   # sibling models
git grep -nE '::find(OrFail)?\(\$request' -- backend/app        # ids straight from input
```

After each change read all new matches. Stop when more than half are noise;
step back and try a different axis instead of widening further. Always
search the whole repo (`backend/app`, `backend/routes`, `app/lib`), not just
the folder where the first bug was. Exclude tests with
`git grep ... -- backend/app app/lib ':!*test*'` once the production hits
are clear.

### 4. Triage each candidate

Argue against it: look for a guard earlier in the function, in middleware,
in a Form Request, or in every caller. A candidate survives only if you
looked and found none. Unreachable today but unprotected: report at lower
severity and say what would make it reachable.

### 5. Write it up

For each variant: `file:line`, severity, confidence. Then a short table of
rejected candidates grouped by reason ("scoped by receiver_id in the
query", "admin-only route"). Suggest one regression guard: usually a Feature
test per endpoint for the deny case; for a pure pattern ban (e.g. no
`{!!` with user data) an architecture-style PHPUnit test that greps the
source, like the app's `no_em_dashes_test.dart` and `no_tls_override_test.dart`.

---

Source: Adapted from github.com/trailofbits/skills plugins/fp-check (SKILL.md, references/*) and plugins/variant-analysis (SKILL.md, references/*) @ c8b8821 (CC-BY-SA-4.0); changes: tailored to Reacti. This adapted file is licensed CC BY-SA 4.0.

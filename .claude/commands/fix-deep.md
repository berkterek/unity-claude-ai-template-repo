# /fix-deep — Evidence-First Bug Fix Pipeline

Fixes a logic bug by **proving it before touching code**. Never guesses. Never speculates. If the root cause cannot be proven with logs, it stops and asks for more evidence.

## Usage

```
/fix-deep <bug description>
/fix-deep <bug description> --log <path/to/logfile.txt>
/fix-deep <bug description> --log-text "<pasted log content>"
```

If no argument is given, ask: "Describe the bug. Paste any logs or error text if you have them."

## When to use vs /fix

| Command | Use when |
|---------|----------|
| `/fix` | Stack trace is clear, root cause is obvious |
| `/fix-deep` | Logic bug, NullRef with no clear source, race condition, wrong value at runtime, "sometimes happens" bugs |

---

## Step 0 — Argument Parsing

Parse `$ARGUMENTS` before any other step:

- If `$ARGUMENTS` contains `--heavy` → set `FORCE_OPUS_TIER=true`
- Otherwise → `FORCE_OPUS_TIER=false`

---

## Step 0.5 — Plugin Preflight

Check which of these plugins are available in the skill list:

| Plugin | Used in | Fallback |
|--------|---------|---------|
| `superpowers:systematic-debugging` | Step 1 — root cause hypothesis (complexity ≥ 0.4) | Proceed with unity-fixer hypothesis directly |

Print availability status before proceeding:
```
Plugins: superpowers:systematic-debugging [✓/✗]
```

---

## Step 0b — Complexity Scoring

Score the bug complexity on a 0.0–1.0 scale before spawning any agents:

| Score | Label | Signals |
|-------|-------|---------|
| 0.0–0.3 | **Simple** | Single class, isolated method, no cross-system trace |
| 0.4–0.6 | **Medium** | 2–4 classes, event flow involved, DI wiring suspect |
| 0.7–1.0 | **Complex** | Cross-module, ECS + Mono bridge, race condition, Addressables lifecycle |

**Scoring signals:**
- Bug spans multiple modules or systems? +0.3
- Involves IEventBus events or DI wiring? +0.2
- Involves ECS, Addressables, or async lifecycle? +0.3
- Single method, single class? −0.3

**Print before proceeding:**
```
Complexity: [score] — [Label]
Rationale: [one sentence]
```

### SCOPE_GATE

Show the user the SCOPE_GATE block from `.claude/docs/director-gates.md`.
Pass: bug description, complexity score.
Wait for `go` before proceeding to log intake or spawning any agents.

After receiving `go` → run:
```bash
mkdir -p "$(git rev-parse --show-toplevel)/.claude/state" && echo '{"gate":"SCOPE_GATE","pipeline":"fix-deep","ts":"'$(date -u +%Y-%m-%dT%H:%M:%SZ)'"}' > "$(git rev-parse --show-toplevel)/.claude/state/gate-cleared.$CLAUDE_CODE_SESSION_ID"
```

---

## Step 0b — Log Intake

Determine the evidence source. In order of preference:

### A — User provided log file
If `--log <path>` was given → read the file.

### B — User provided log text
If `--log-text "<text>"` was given → use it directly.

### C — MCP console collection (automatic fallback)
If no log was provided → spawn a **unity-fixer** subagent with this prompt:

```
You are a Unity log collector. Do NOT fix anything. Only collect evidence.

## Bug
[INSERT HERE: the bug description from the /fix-deep argument]

## Instructions
1. Use `mcp__UnityMCP__read_console` with type "Error" — collect all errors.
2. Use `mcp__UnityMCP__read_console` with type "Warning" — collect relevant warnings.
3. Use `mcp__UnityMCP__read_console` with type "Log" — collect any logs related to the bug.
4. Read `mcpforunity://editor/state` to confirm the editor is in a state relevant to the bug.

## Output Format
LOGS COLLECTED:
[paste all collected log lines verbatim]

EDITOR STATE:
[isPlaying, isCompiling, activeScene, etc.]

NO_LOGS_FOUND — if console is clean and no related output exists.
```

If **NO_LOGS_FOUND** → print:

```
⚠ No logs found in Unity console.
To proceed, either:
1. Reproduce the bug in the editor so logs appear, then run /fix-deep again
2. Paste your log with: /fix-deep <description> --log-text "<your log here>"
3. Continue without logs (hypothesis mode — less reliable): type "proceed"
```

Wait for user input. If "proceed" → continue with empty evidence, clearly marked as hypothesis-only.

---

## Step 0c — Knowledge Graph Preload

Before spawning the hypothesis-forming agent, decide whether the knowledge graph can accelerate root cause investigation. This follows the same graph-first pattern as `/fix` and `/search`, but — like `/search` — is **stricter on staleness** than `/catch-up`: a stale graph can point the hypothesis at code that already moved, which is worse than no graph at all for a "prove it before touching code" pipeline.

Check `.claude/project-features.json`:
- If `.graph == true` AND `.claude/graph/graph.json` exists → candidate for the graph path.
- Otherwise → set `GRAPH_CONTEXT` empty, skip to Step 1 (file-scan behavior, unchanged).

If it is a candidate, verify the graph is **usable** (fresh AND non-empty):

```bash
python3 -c "
import json, os, time
g = json.load(open('.claude/graph/graph.json'))
cb = g.get('codebase', {})
n = len(cb.get('classes', []))
lb = '.claude/graph/.last-build'
age_h = (time.time() - os.path.getmtime(lb)) / 3600 if os.path.exists(lb) else 1e9
print('classes=%d age_h=%.1f' % (n, age_h))
"
```

- If `classes == 0` (empty graph — e.g. a fresh template with no game code yet) → set `GRAPH_CONTEXT` empty, fall back to file scan. Do NOT warn — an empty graph is a valid state.
- If `age_h > 24` (stale) → tell the user, then fall back to file scan:
  ```
  ⚠ Knowledge graph is stale (last built > 24h ago).
    Run /build-knowledge-graph for graph-accelerated investigation. Falling back to file scan.
  ```
- Otherwise (fresh AND non-empty) → build `GRAPH_CONTEXT` from the graph inventory:

```bash
python3 -c "
import json
g = json.load(open('.claude/graph/graph.json'))
cb = g.get('codebase', {})
classes = cb.get('classes', [])
interfaces = cb.get('interfaces', [])
events = cb.get('events', [])
installers = cb.get('vcontainer', {}).get('installers', [])
print('CLASSES (%d):' % len(classes))
for c in classes:
    print('  %s | mono=%s | deps=%s | pub=%s | sub=%s' % (
        c['name'], c.get('is_mono_behaviour', False),
        c.get('dependencies', []), c.get('events_published', []), c.get('events_subscribed', [])))
print('INTERFACES (%d):' % len(interfaces))
for i in interfaces: print('  %s' % i['name'])
print('EVENTS (%d):' % len(events))
for e in events: print('  %s' % e['name'])
print('INSTALLERS (%d):' % len(installers))
for inst in installers:
    regs = [r.get('type','') for r in inst.get('registrations', [])]
    print('  %s | registrations=%s' % (inst['name'], regs))
"
```

Keep this output as `GRAPH_CONTEXT` and embed it into the Step 1 unity-fixer prompt. When `GRAPH_CONTEXT` is empty, hypothesis formation behaves exactly as before — no regression.

---

## Step 1 — Hypothesis Formation

**If `superpowers:systematic-debugging` is available AND complexity score ≥ 0.4:** Invoke `superpowers:systematic-debugging` first to structure the root cause hypothesis. Pass the bug description and log evidence. Use its output (hypothesis + confidence + injection plan) to enrich the unity-fixer prompt below.

Spawn a **unity-fixer** subagent with this prompt:

```
You are a senior Unity engineer doing root cause analysis. You have log evidence. Do NOT write any fix yet.

## Bug
[INSERT HERE: the bug description from the /fix-deep argument]

## Log Evidence
[INSERT HERE: the log evidence collected in Step 0]

## Knowledge Graph (class/interface/event/installer inventory — query this BEFORE scanning source files)
[INSERT HERE: the GRAPH_CONTEXT output from Step 0c — if empty, write "No usable graph — scan source files directly."]

## Project Context
- Read .claude/CLAUDE.md for architecture overview
- VContainer DI, UniTask async, IEventBus for events

## Your Task
1. If a knowledge graph inventory is provided above (non-empty), use it FIRST to narrow down the fault fast — do not re-scan folders for what it already answers:
   - "who calls this method" / "what breaks if this changes" → the graph's dependencies/callers/impact data
   - "who publishes/subscribes to event E" → the graph's pub/sub data
   - "what does installer I register" → the graph's registrations data
   Only read source files for the exact lines/conditions the graph cannot provide (logic bodies, the specific bug location).
2. If the graph inventory is empty (or absent), read the relevant source files — follow the call chain from the log evidence, as before.
3. Form a hypothesis: what is the most likely root cause?
4. Identify exactly which lines/conditions need to be proven.
5. List the specific code locations where debug logs must be injected to confirm or deny your hypothesis.

## Output Format
HYPOTHESIS:
<one sentence — the suspected root cause>

CONFIDENCE: <LOW | MEDIUM | HIGH>
Reason: <why this confidence level>

FILES READ:
- <file path> — <what you found>

DEBUG INJECTION PLAN:
- <file:line> — <what log to add and what it will prove>
(list every injection point needed to confirm the hypothesis)

DO NOT fix anything. Report only.
```

Print the hypothesis to the user.

---

## Step 2 — Debug Injection

Spawn a **unity-coder** subagent with this prompt:

```
You are a Unity developer adding temporary diagnostic logs. Do NOT fix any logic. Only add Debug.Log statements.

## Bug
[INSERT HERE: the bug description from the /fix-deep argument]

## Hypothesis to Prove
[INSERT HERE: the HYPOTHESIS line from Step 1]

## Injection Plan
[INSERT HERE: the DEBUG INJECTION PLAN list from Step 1]

## Rules
- Add `Debug.Log("[FIX-DEEP] <context>: " + value)` at every injection point
- Use the "[FIX-DEEP]" prefix on ALL debug logs so they are easy to find and remove later
- Do NOT change any logic — only add log lines
- Do NOT fix anything you suspect is wrong — logs only

## When Done
List every file and line you added a log to.
Report: DONE or BLOCKED with reason.
```

---

## Step 3 — Evidence Collection (Post-Injection)

Print:
```
Debug logs injected. Now reproduce the bug in the Unity editor, then press Enter to read the evidence.
```

Wait for user confirmation (Enter / "done" / "ready").

**If complexity score ≥ 0.4:** Spawn **unity-fixer** (MCP log collection) and **unity-scout** (static risk scan) simultaneously. Both complete before proceeding to Step 4.

**If complexity score < 0.4:** Spawn unity-fixer only.

Then spawn a **unity-fixer** subagent with this prompt:

```
You are a Unity evidence reader. Collect the debug output from the injected logs.

## Hypothesis Being Tested
[INSERT HERE: the HYPOTHESIS line from Step 1]

## Expected Log Markers
All injected logs start with "[FIX-DEEP]"

## Instructions
1. Use `mcp__UnityMCP__read_console` with type "Log" — collect ALL "[FIX-DEEP]" prefixed lines.
2. Use `mcp__UnityMCP__read_console` with type "Error" — collect any errors that appeared.
3. Report verbatim — do not interpret yet.

## Output Format
EVIDENCE LOGS:
[every [FIX-DEEP] log line verbatim, in order]

ERRORS DURING REPRODUCTION:
[any error lines]

NO_EVIDENCE — if no [FIX-DEEP] logs appeared (bug was not reproduced).
```

### unity-scout Agent Prompt (complexity ≥ 0.4 only, runs in parallel with unity-fixer)

```
You are a Unity risk analyst. While evidence logs are being collected, scan the codebase for Unity-specific patterns related to this bug hypothesis.

HYPOTHESIS: [INSERT HERE: the HYPOTHESIS line from Step 1]

## Instructions

Scan for patterns that could confirm or refute the hypothesis:
- VContainer registration and scope hierarchy
- UniTask cancellation and lifecycle
- ECS structural change patterns
- Input System Enable/Disable lifecycle
- Addressables handle management
- Unity null semantics (?. vs == null)

## Output Format (REQUIRED)

STATIC_EVIDENCE:
- [file:line] — [how this supports or refutes the hypothesis]
OR: STATIC_EVIDENCE: none
```

After both agents complete, append unity-scout findings to the evidence:
```
EVIDENCE LOGS: [from unity-fixer]
STATIC_EVIDENCE: [from unity-scout]
```
Pass both to Step 4 — Evidence Gate.

If **NO_EVIDENCE** → show **EVIDENCE_GATE** (`.claude/docs/director-gates.md`).

Per-option behaviour for this caller:
- `retry` → repeat Step 3
- `manual: <description>` → continue with the user's description as the evidence
- `stop` → abort

---

## Step 4 — Evidence Gate (CRITICAL)

Spawn a **unity-fixer** subagent with this prompt:

```
You are a strict evidence evaluator. Decide if the hypothesis is proven.

## Hypothesis
[INSERT HERE: the HYPOTHESIS line from Step 1]

## Evidence Collected
[INSERT HERE: the EVIDENCE LOGS and STATIC_EVIDENCE from Step 3]

## Task
1. Compare the evidence to the hypothesis.
2. Does the evidence PROVE the hypothesis? Be strict — "probably" is not proven.

## Output Format — choose exactly one:

PROVEN:
Evidence: <quote the specific log line(s) that prove it>
Root cause confirmed: <one sentence>

REFUTED:
Evidence shows: <what the logs actually indicate>
Revised hypothesis: <new hypothesis based on evidence>
New injection needed: <yes/no — if yes, list new injection points>

INCONCLUSIVE:
Missing evidence: <what specific log output would prove or refute>
Suggested action: <what the developer should do next in the editor>
```

### Gate Decision

**PROVEN** → if the number of affected files reported by the evidence gate is **more than 3**: fire **BREAKING_GATE** (see `.claude/docs/director-gates.md`) before proceeding. Show the full affected file list and wait for `go` or `stop`. Then proceed to Step 5 (Fix).

**REFUTED** → show **HYPOTHESIS_GATE** (`.claude/docs/director-gates.md`) with the revised
hypothesis. The 2-cycle bound lives in the gate — do not restate a different number here.
- `retry` → go back to Step 2 with the revised hypothesis
- `stop` → abort, remove debug logs

Once the 2 cycles are spent → show **EXHAUSTION_GATE** with `$WHAT_WAS_RETRIED` = the
hypothesis loop, `$N` = 2, `$PASS_TYPE` = revision, and the last revised hypothesis listed.
Both options need spelling out here, because neither is obvious at this particular gate:

- `skip` → proceed to Step 5 (Fix) against the **last revised hypothesis, explicitly unproven**.
  This is the one place in `/fix-deep` where a fix is attempted without evidence, so label it
  as such in the handoff to the fixer and in the final report. `Skipping ships:` must say
  exactly that — a fix aimed at an unverified cause, which may not be the bug.
- `stop` → abort.

**Remove the debug logs on both paths, not just `stop`.** Two investigation cycles have added
logging; `skip` moves on to a fix and `stop` aborts, and in neither case does that logging
belong in the code afterwards. This was missed until a test run flagged it: asked to fill
`Skipping ships:`, an agent noted on its own that "any debug logging added during the two
investigation cycles remains in the code unless removed" — the `stop` branch said to remove it
and the fall-through said nothing.

**INCONCLUSIVE** → print:
```
⚠ Cannot confirm root cause — more evidence needed.

Missing: [the missing evidence described by the evidence evaluator]
Suggested action: [the suggested action from the evidence evaluator]

Options:
1. Follow the suggested action in the editor, then type "retry"
2. Provide additional log: /fix-deep <description> --log-text "<new log>"
3. Abort: type "stop"
4. Override (proceed without full proof — your responsibility): type "force"
```

Wait for user input. `force` → proceed to Step 5 with a warning prefixed to the commit message.

If still **INCONCLUSIVE** after 2 retry cycles → stop:
```
⛔ Root cause could not be proven after multiple attempts.
This bug requires more investigation before a safe fix can be applied.
Recommendation: add persistent logging to production/staging and reproduce with real data.
Debug logs have been left in place for your review — remove them manually or run /fix-deep cleanup.
```

---

## Step 5 — Fix

**Agent routing — decide before spawning:**

| Target location | Agent |
|-----------------|-------|
| `_Framework/`, `Games/Abstracts/`, `Games/Concretes/` (no Unity API) | **coder** |
| MonoBehaviour, Provider, Installer, scene wiring, Unity lifecycle | **unity-coder** |
| Mixed (both pure C# and Unity glue) | **unity-coder** |

If `FORCE_OPUS_TIER == true` → spawn the implementation agent with `model: opus`.
Else → use the default tier.

Spawn the appropriate subagent with this prompt:

```
You are a senior C# Unity developer. Fix a confirmed bug.

## Bug
[INSERT HERE: the bug description from the /fix-deep argument]

## Proven Root Cause
[INSERT HERE: the confirmed root cause from Step 4 Evidence Gate]

## Evidence
[INSERT HERE: the EVIDENCE LOGS and STATIC_EVIDENCE from Step 3]

## Files to Change
[INSERT HERE: the AFFECTED FILES list from the evidence gate]

## Rules
- Read .claude/CLAUDE.md before writing any code
- Follow all rules in .claude/rules/
- Before using an unfamiliar Unity API, check `docs/engine-reference/unity/deprecated-apis.md` — the reviewer applies gate `TD-UNITY-RISK` and will return CHANGES NEEDED on a deprecated call
- Fix ONLY the proven root cause — do not refactor surrounding code
- Remove ALL "[FIX-DEEP]" debug log lines as part of this fix
- No singletons — VContainer only
- No coroutines — UniTask only

## When Done
List every file you modified with a one-line summary.
Confirm all [FIX-DEEP] debug logs have been removed.
Report: DONE or BLOCKED with reason.
```

---

## Step 5.5 — Unity Validator

Spawn a **unity-verifier** subagent:

```
You are a Unity build validator.

## What Was Fixed
[INSERT HERE: bug description — confirmed root cause]

## Files Changed
[INSERT HERE: the list of files modified by the Coder agent]

## Instructions
1. Use `mcp__UnityMCP__refresh_unity` to trigger recompile.
2. Wait until `isCompiling` is false.
3. Use `mcp__UnityMCP__read_console` with type "Error" — check for compile errors.
4. If compile errors → report COMPILE FAILED.
5. **Prove the loaded assembly is not stale — a clean console does NOT establish it.** On a
   failed compile Unity keeps the last good DLL loaded, so steps 1-4 and the tests below
   describe an assembly that predates this fix. Measured: `358/358 passed` with four call
   sites broken, while `refresh_unity` reported success without recompiling and
   `read_console` returned 0 errors on the first ask. Probe both directions:
   - `mcp__UnityMCP__unity_reflect(action: "search", query: "<a type this change DELETED>", scope: "all")`
   - `mcp__UnityMCP__unity_reflect(action: "search", query: "<a type this change ADDED>", scope: "all")`

   A deleted type still resolving, or an added type not resolving → report STALE ASSEMBLY,
   not COMPILE FAILED, and stop before the tests. If nothing was added or deleted, say the
   probe was not applicable rather than skipping it.
6. If the assembly is current → use `mcp__UnityMCP__run_tests` to run Edit Mode tests.
7. If any tests fail → report TEST FAILED.
8. If all pass → report VALIDATED.
9. Also verify: no "[FIX-DEEP]" strings remain in any modified file.

## Output Format
VALIDATED — zero compile errors, assembly confirmed current, all tests pass, no debug logs remaining.

VALIDATED (assembly unprobed) — zero compile errors, all tests pass, no debug logs remaining;
the change added and deleted no types, so the stale-assembly probe was not applicable and
assembly freshness is NOT established. Files changed: [list].

COMPILE FAILED:
- [error] — [file:line]

STALE ASSEMBLY — the loaded DLL predates this fix; the clean console is not about this code.
- probe: [type name] — [still resolves after deletion / does not resolve after addition]

TEST FAILED:
- [test name] — [failure]

DEBUG_LOGS_REMAINING:
- [file:line] — [log content]
```

Validator loop: same as `/fix` — max 2 fix passes before stopping and asking user.

---

## Step 6 — Reviewer

Reviewer priority — try in order, fall back if unavailable:
1. Codex, run from this session — no subagent: write the reviewer prompt below to a file in the session scratchpad and run `.claude/scripts/codex-review.sh <that file>` with Bash (`timeout: 600000`). Exit 0 → its stdout is the verdict. Exit 1 or 3 → step 2. Never spawn `codex:codex-rescue` for a review: it loads every rule (~70k tokens) only to forward this same call.
2. Spawn Agent with `subagent_type: "unity-reviewer"` (fallback if Codex unavailable)

```
You are acting as a CODE REVIEWER, not a fixer. Do not modify any file. Your only
output is a review verdict.

Review this evidence-proven bug fix.

## Bug
[INSERT HERE: the bug description from the /fix-deep argument]

## Proven Root Cause
[INSERT HERE: the confirmed root cause from Step 4 Evidence Gate]

## Evidence That Proved It
[INSERT HERE: the EVIDENCE LOGS and STATIC_EVIDENCE from Step 3]

## Scope lock (MANDATORY)
Review ONLY the files listed under "Files Changed". Read each one in full before
judging it. Never run a bare `git diff` — scope every diff with explicit paths
(`git diff -- <path> <path>`). The orchestration ledger is NOT part of any fix and
must never be reported as a scope violation: `.claude/**`, `docs/**`, `*.json`,
`*.jsonl`, `*.md` (unless a `.md` is itself listed under "Files Changed").

## Files Changed
[INSERT HERE: the list of files modified by the Coder agent]

## Review Criteria
1. Fix addresses the proven root cause — not a broader change
2. No [FIX-DEEP] debug logs remain
3. No new bugs introduced
4. Architecture (gate `TD-ARCHITECTURE`) — VContainer DI, no singletons, interfaces only across modules
5. UniTask — no async void, CancellationToken on every async method
6. Unity null safety — no ?. or is null on UnityEngine objects
7. Performance (gate `TD-PERFORMANCE`) — no allocations in Update/FixedUpdate
8. Unity engine risk (gate `TD-UNITY-RISK`) — no API listed in `docs/engine-reference/unity/deprecated-apis.md` is used; the change does not fall in an area listed in `breaking-changes.md`; where `current-best-practices.md` names a better alternative, it was used or the deviation is stated
9. Scope discipline (gate `CD-SCOPE`) — **count the callers of every type, method and field this change introduces.** **Zero callers anywhere is a violation** — name it, including an interface nobody implements or consumes, a private method nothing invokes, and a field nothing reads. **Exactly one production caller is not a violation** — the test suite is the second caller (`rules/architecture.md` → one-caller rule); do not read this exception as "never flag an abstraction". Also: no file was changed that the task did not require, and no unrelated code was refactored

## Output contract (MANDATORY — a verdict that violates this is invalid)
Emit one line per item, for every one of the 9 review criteria above. No item may be
omitted, merged, or answered "n/a" without a stated reason. Format:

  <N> | CONFIRMED or GAP | <file>:<line> | <one sentence of evidence you actually read>

**`GAP` requires a violation you can point at.** If you looked and the criterion is met, the verdict is `CONFIRMED` — write it and move on. A `GAP` whose own evidence sentence says no violation is present ("no `?.` misuse found", "namespace format itself is fine") is **invalid**, and so is a `GAP` for something that merely *could* have been done differently. Measured 2026-08-21 on a planted-defect fixture: 4 of 10 criteria came back `GAP` with evidence that contradicted the verdict — the per-item line requirement pressures invention. Filling every line is mandatory; finding a fault on every line is not.

A CONFIRMED with no `file:line` is invalid. Restating the criterion back is not
evidence — cite what is actually in the file. Criterion 2 (no `[FIX-DEEP]` logs
remain) must cite the search you ran, not an assumption.

Then a final line:

  Verdict: APPROVED (only if zero GAP) or CHANGES NEEDED
```

> **Why this prompt is shaped this way — do not simplify it.** See the measurement
> note in `orchestrate.md` Step 3: without the scope lock and the per-item output
> contract, the Codex reviewer made 1 tool call, answered 3 of 12 criteria, returned a
> reasonless APPROVED, and reported the orchestration ledger as a scope violation.

Review loop: max 3 passes (same as `/fix`).

---

## Step 6.6 — Play Mode Smoke Test (NON-SKIPPABLE)

> **Lesson:** compiling and passing tests does not guarantee runtime behavior. A fault Play mode would show in ten seconds can cost three fix cycles.

Show the user this message:

```
⚠️  Play Mode Smoke Test — Manual Step

Please check the following in Unity:
  1. Play moduna gir
  2. [INSERT HERE: 1-2 sentences showing whether the original bug reproduces — derive from the root cause]
  3. Any new errors or unexpected behavior in the Console?

Result:
  ok    — devam et
  fail  — describe the problem and we will fix it
```

Wait for `ok` or `fail`. On `fail` → spawn unity-coder with the reported issue, then repeat from Step 5.5.

---

## Step 6.7 — Silent Failure Audit

Spawn a **silent-failure-hunter** subagent with this prompt:

```
Audit the following C# files for silent failure patterns:

FILES: [INSERT HERE: the list of files modified by the Coder agent]

Check for:
1. catch blocks that swallow exceptions without logging or rethrowing
2. async void outside Unity lifecycle methods (Awake, Start, OnEnable, OnDisable, OnDestroy)
3. IEventBus subscriptions (Subscribe<T>) without a matching Unsubscribe<T> in Dispose/OnDisable
4. UniTask.Forget() calls without an onException error handler
5. Empty catch blocks: catch { } or catch (Exception) { }

For each finding:
- [file:line] — [pattern type] — [description] — [suggested fix]

If nothing found: CLEAN
```

If hunter reports **CLEAN** → proceed to Committer.

If hunter reports findings → show **QUALITY_GATE**.

Show the QUALITY_GATE block from `.claude/docs/director-gates.md`, passing the hunter's findings as the CHANGES NEEDED items. Then:

- `fix` → spawn **unity-coder** with all findings as a fix list, then re-run the hunter **exactly once** — no further re-audit. Then **re-validate before COMMIT_GATE** (see below); the second hunter result never blocks on its own.
- `skip` → proceed to committer.
- `stop` → abort.

> The one-re-audit cap is caller-specific and deliberately **not** part of the QUALITY_GATE definition, which describes only the human decision surface. Do not delete it as redundant.

**A coder ran here, so every verification result on the table is now about the previous code.** Step 5.5 said VALIDATED and Step 6 said APPROVED about a tree that no longer exists; carrying those verdicts into COMMIT_GATE hands the human a sign-off on code nobody compiled. Whenever the audit's `fix` branch is taken:

1. Re-run **Step 5.5 — Unity Validator** on the files the audit coder changed. This is the whole gate, stale-assembly probe included — a silent-failure fix routinely deletes a `catch` or adds a type, so the probe is applicable more often here than anywhere else.
2. Re-run **Step 6 — Reviewer** on those same files only, once, with the audit findings as context.
3. If either comes back failing, the fix budget is already spent → show **EXHAUSTION_GATE** (`skip` ships the known-bad state, `stop` abandons). Do not open another fix loop.

Take the same three steps after **any** later coder spawn, not only this one — the Play Mode smoke-test fix at Step 6.6 changes code under exactly the same conditions.

---

### COMMIT_GATE

Show the user the COMMIT_GATE block from `.claude/docs/director-gates.md`.
Pass: bug description, all changed files (with [FIX-DEEP] logs removed), reviewer verdict, verifier verdict.
Wait for `go` before spawning the committer. `stop` → leave files staged, print summary without committing.

---

## Step 7 — Committer

**Execute commits directly.** Read `.claude/agents/committer.md` for full conventions, then:

- Bug fixed: [the bug description]
- Proven root cause: [one sentence confirmed root cause]
- Files changed: [list of modified files]
- Run: `git status`, `git diff`
- Stage only files related to this fix
- Commit message format: `"fix(proven): <short description in English>"`
  Note: `proven` scope signals this fix was evidence-verified, not speculative
- One commit; do NOT push
- Report: commit hash and message

---

## Completion

Run: `rm -f "$(git rev-parse --show-toplevel)/.claude/state/gate-cleared.$CLAUDE_CODE_SESSION_ID"`

Invoke the **learner** skill to capture debugging insights.

Print:
```
## ✓ Fixed (Evidence-Proven)
Bug: [description]
Root cause: [one sentence]
Evidence: [the log line(s) that proved it]
Commit: [hash] — [message]
Reviewer: [Codex | Claude] — APPROVED
```

---

## Cleanup Command

If the user types `/fix-deep cleanup` → spawn a **unity-coder** subagent to find and remove any remaining `[FIX-DEEP]` debug logs across the entire project.

$ARGUMENTS

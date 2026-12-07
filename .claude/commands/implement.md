# /implement — Test Writer → Coder → Reviewer → Committer Pipeline

> **Rules to Read first** (path-scoped — not in context until a matching file is touched):
> `.claude/rules/testing.md`

Implements a feature or task using a four-agent TDD pipeline: test writer writes failing tests first, coder implements to pass them, reviewer checks, committer commits.

## Usage

```
/implement <task description>
/implement add BoxCollectedEvent publishing to BayManager
```

If no argument is given, ask: "What needs to be implemented?"

## Pipeline

```
[1] TEST WRITER → [2] CODER → [3] REVIEWER ⟲ (loop until APPROVED) → [3.7] SILENT FAILURE AUDIT → [4] COMMITTER
```

---

## Step 0 — Flag Detection & Plugin Preflight

**Read `$ARGUMENTS` and detect flags:**

```
Check $ARGUMENTS for --heavy flag → if present, set FORCE_OPUS_TIER=true
Check $ARGUMENTS for --lite flag  → if present, set FORCE_HAIKU_TIER=true
```

Strip the flags from `$ARGUMENTS` before passing the task description to any agent prompt.

**Plugin availability check:**
Check which of these plugins are available in the skill list:

| Plugin | Used in | Fallback |
|--------|---------|---------|
| `superpowers:test-driven-development` | Step 0c — test-first discipline, only after the router chose a test type | Proceed with built-in test-type-router only |
| `superpowers:brainstorming` | Complex tasks (score ≥ 0.7) — design exploration before coding | Skip brainstorming |
| `code-simplifier` | Post-implementation quality pass | Skip simplification step |
| `claude-md-management:revise-claude-md` | Completion — update CLAUDE.md with learnings | Skip |

Print availability status before proceeding:
```
Plugins: superpowers:test-driven-development [✓/✗] | superpowers:brainstorming [✓/✗] | code-simplifier [✓/✗] | claude-md-management [✓/✗]
```

---

## Step 0.5 — MCP Preflight

Read and apply `.claude/skills/core/mcp-preflight.md`.

- **State 1** (connected) → continue; unity-verifier will use MCP for compile + test checks
- **State 2** (disconnected) → stop; offer to run pipeline without MCP validation (Steps 2.5 and 3.5 will fall back to dotnet CLI)
- **State 3** (not installed) → continue in code-only mode; Steps 2.5 and 3.5 use dotnet CLI fallback automatically

---

## Step 0a — Brainstorming (Complex tasks only)

If complexity score ≥ 0.7 AND `superpowers:brainstorming` is available → invoke `superpowers:brainstorming` before writing any code. Use it to surface design alternatives and tradeoffs for the new module or cross-system feature. Document the chosen approach in one paragraph, then proceed.

---

## Step 0a2 — Knowledge Graph Query

If `.claude/project-features.json` has `graph == true` AND `.claude/graph/graph.json` exists:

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

Keep this output in your active context as `GRAPH_CONTEXT`. You will embed it into subagent prompts below.

If graph is disabled or missing → set `GRAPH_CONTEXT` to empty, proceed.

---

## Step 0b — Complexity Scoring

**Step 0c — Read Review Mode**

Read `production/review-mode.txt` (default: `lean` if file missing). This controls pipeline depth:

| Mode | Effect |
|------|--------|
| `solo` | Skip Test Writer and Reviewer — Coder → Committer only. For prototypes/jams. |
| `lean` | Standard pipeline. For regular solo development. |
| `full` | Standard pipeline + unity-developer second reviewer always active (regardless of complexity score). For team review or learning sessions. |

Set mode by editing `production/review-mode.txt`. Print the active mode before proceeding.

Before spawning any agents, score the task complexity on a 0.0–1.0 scale and decide the pipeline variant:

| Score | Label | Signals | Pipeline |
|-------|-------|---------|----------|
| 0.0–0.3 | **Simple** | Single class, no new interfaces, no DI wiring, no events | → ask user (see Simple routing block below) |
| 0.4–0.6 | **Medium** | 2–4 classes, new interface, or touches existing event bus | Full pipeline: Test Writer → Coder → Reviewer → Committer |
| 0.7–1.0 | **Complex** | New module, cross-system events, ECS integration, or Addressables | Full pipeline + unity-developer reviewer (always active in `full` mode, or when score ≥ 0.7 in `lean` mode) |

**Scoring signals:**
- Creates a new module folder? +0.3
- Adds or modifies IEventBus events? +0.2
- Touches ECS systems or Addressables? +0.3
- Modifies AppScope, InputService, or a [Domain]Module? +0.2
- Single method addition to existing class? −0.3

**Simple routing (score < 0.3):** Stop the /implement pipeline and show:

```
Complexity: [score] — Simple
This task is small enough for a lighter run.
  continue   — proceed with full /implement pipeline (or re-run with --lite flag for a lighter coder)
  stop       — cancel
```

- `continue` → proceed with full /implement pipeline below
- `stop` → abort
- User may also re-invoke with `--lite` flag to use the haiku-tier coder

**Print before proceeding (Medium/Complex):**
```
Complexity: [score] — [Label]
Rationale: [one sentence]
Pipeline: [which variant]
```

**Complex (score ≥ 0.7):** This task is large — consider re-running with the `--heavy` flag for an opus-tier coder. (At this tier the pipeline already adds the `unity-developer` Opus second reviewer automatically.)

If the task creates a new module folder (complexity score includes the +0.3 new-module signal): fire **ARCHITECTURE_GATE** immediately after printing the complexity block (see `.claude/docs/director-gates.md`). Show the proposed module structure (interface, service, config, installer, events) and wait for `go` before continuing.

---

## Step 0c — Test Type Routing

Read `.claude/skills/core/test-type-router.md` and apply the decision matrix to the task target.

Extract the target class or file path from `[INSERT HERE: the task description from the /implement argument]`. Run the router and emit:

```
TEST TYPE DECISION
  Target:   [class name or file path]
  Decision: [EditMode | PlayMode-ECS | PlayMode-Scene | NoTest]
  Reason:   [one sentence]
```

**`superpowers:test-driven-development` decides HOW, never WHETHER.** Its "no production code without a failing test, no exceptions" applies only to targets this router sends to a test type. A NoTest decision is the human-approved exception the skill itself allows — do not invoke the skill for a NoTest target, and do not let it reopen the decision.

- **NoTest** → skip Step 1 (Test Writer) entirely; proceed directly to Step 2 (Coder)
- **PlayMode-Scene** → Test Writer writes the stub only; note that `/create-test` must be run separately for scene + TestBootstrap wiring
- **EditMode** or **PlayMode-ECS** → proceed normally; Test Writer uses the correct assembly

---

### SCOPE_GATE

Show the user the SCOPE_GATE block from `.claude/docs/director-gates.md`.
Pass: task description, complexity score, and known affected files (if any).
Wait for `go` before spawning any agents.

After receiving `go` → run:
```bash
mkdir -p "$(git rev-parse --show-toplevel)/.claude/state" && echo '{"gate":"SCOPE_GATE","pipeline":"implement","ts":"'$(date -u +%Y-%m-%dT%H:%M:%SZ)'"}' > "$(git rev-parse --show-toplevel)/.claude/state/gate-cleared.$CLAUDE_CODE_SESSION_ID"
```

---

For **Complex** tasks: after the standard Reviewer step passes, spawn a **unity-developer** subagent with the same changed files list and the review criteria from `.claude/agents/unity-developer.md` before proceeding to the Committer.

---

## Step 1 — Test Writer

Spawn Agent with `subagent_type: "claude"` (`model: sonnet` — isolated tester is worker-tier) with this prompt:

```
Read .claude/agents/tester.md for your role and testing philosophy.
Read .claude/rules/testing.md for project-specific rules — these override tester.md where they conflict.
Read .claude/CLAUDE.md for project architecture.

## Knowledge Graph (class/interface/event/installer inventory — use instead of scanning source files)
[INSERT HERE: the GRAPH_CONTEXT output from Step 0a2 — if empty, write "No graph available, scan source files."]

## Project overrides (take precedence over tester.md)
- Use NSubstitute for mocking, not hand-rolled fakes
- Only mock interfaces, never concrete classes

## Task
[INSERT HERE: the task description from the /implement argument]

## Your job
1. Identify what class(es) and method(s) this task requires.
2. Write all tests that define the expected behavior — they must FAIL right now (no implementation yet).
3. Do NOT write any implementation code.

When done: list every test file created with a summary of what each covers.
Report: DONE or BLOCKED with reason.
```

If test writer reports **BLOCKED** → stop, show the blocker to the user, do not continue.

---

## Step 2 — Coder

**FIRST — SPARC_GATE (blocking, before any coder spawn).**

Show the SPARC_GATE block from `.claude/docs/director-gates.md` → Hook-Enforced Gates: the Specification (what will be built) and the Architecture (which files, interfaces, data flow). Wait for `go`, then create the state file exactly as that entry specifies (absolute path — a relative `touch` creates a file the hook never reads). **Do not delete it when the coder returns — delete it at Completion, with `gate-cleared`.**

> Deleting it here deadlocks the first fix pass, and does so deterministically. Steps 2.5, 3, 3.6 and 3.7 all spawn a `coder` / `unity-coder` again, `guard-sparc-approved.sh` exits **2** for every one of them while the file is absent, and none of those steps re-opens the gate — so the pipeline blocks itself on an approval the human already gave. The approval does not need the deletion to be bounded: `guard-sparc-approved.sh` calls `unity_gate_cleared_valid "sparc-approved"`, so the same 45-minute `UNITY_GATE_TTL` as `gate-cleared` applies, plus `session-restore.sh`'s SessionStart clear. Same shape as the compaction-revokes-`gate-cleared` bug: the file had a bound already, and a second, eager teardown was the defect.

This step is not optional and not merely documentation: `guard-sparc-approved.sh` is registered on `PreToolUse`/`Agent` and exits **2** for any `coder` / `unity-coder` spawn while `.claude/state/sparc-approved` is absent. Skipping it does not skip the gate — it turns the gate into a blocked spawn whose only explanation is the hook's stderr.

**Agent routing — decide before spawning:**

| Target location | Agent |
|-----------------|-------|
| `_Framework/`, `Games/Abstracts/`, `Games/Concretes/` (no Unity API) | **coder** |
| MonoBehaviour, Provider, Installer, scene wiring, Unity lifecycle | **unity-coder** |
| Mixed (both pure C# and Unity glue) | **unity-coder** |

If the task targets `_Framework/` or pure C# service/interface code with no Unity API, spawn a **coder** subagent. Otherwise spawn a **unity-coder** subagent.

**Tier override (apply after agent type is decided):**

```
If FORCE_HAIKU_TIER == true  → spawn the chosen agent with model: haiku
Else if FORCE_OPUS_TIER == true → spawn the chosen agent with model: opus
Else                         → spawn the chosen agent (default sonnet tier)
```

```
You are a senior C# Unity developer. Implement the following task.

## Task
[INSERT HERE: the task description from the /implement argument]

## Knowledge Graph (class/interface/event/installer inventory — use instead of scanning source files)
[INSERT HERE: the GRAPH_CONTEXT output from Step 0a2 — if empty, write "No graph available, scan source files."]

## Existing Tests (make these pass)
[INSERT HERE: the full output from the Test Writer agent]

## Project Rules (read first)
- Read .claude/CLAUDE.md before writing any code
- Follow all rules in .claude/rules/ (architecture, csharp-unity, performance, serialization, unity-specifics)
- Before using an unfamiliar Unity API, check `docs/engine-reference/unity/deprecated-apis.md` — the reviewer applies gate `TD-UNITY-RISK` and will return CHANGES NEEDED on a deprecated call
- No singletons — VContainer only
- No coroutines — UniTask only
- No legacy Input API
- sealed classes by default
- IEventBus for cross-system communication
- #region tags required in _GameFolders/Scripts/
- Do NOT modify the test files — only write implementation code

## When Done
List every file you created or modified with a one-line summary of the change.
Confirm all tests now pass.
Report: DONE or BLOCKED with reason.
```

If coder reports **BLOCKED** → stop, show the blocker to the user, do not continue.

---

## Step 2.5 — Unity Validator (gate `TD-COMPILE`) (MANDATORY — runs before Reviewer)

Spawn a **unity-verifier** subagent with this prompt:

```
You are a Unity build validator. Your only job is to verify that the project compiles and all tests pass.

## What Was Implemented
[INSERT HERE: the task description from the /implement argument]

## Files Changed
[INSERT HERE: the list of files modified by the Coder agent]

## Instructions
1. Use `mcp__UnityMCP__refresh_unity` to trigger a script recompile.
2. Wait until `isCompiling` is false (poll `editor_state` resource).
3. Use `mcp__UnityMCP__read_console` with type "Error" to check for compile errors.
4. If compile errors exist → report COMPILE FAILED with the full error list. Stop here.
5. **Prove the loaded assembly is not stale — a clean console does NOT establish this.**
   When compilation fails, Unity keeps the last good DLL loaded, so steps 1-4 and the tests
   below all describe an assembly that predates this change. Measured: `358/358 passed`
   while four call sites were broken; `refresh_unity` returned success without recompiling
   and `read_console` returned 0 errors on the first ask. Ask the assembly what it holds,
   both directions:
   - `mcp__UnityMCP__unity_reflect(action: "search", query: "<a type this change DELETED>", scope: "all")`
   - `mcp__UnityMCP__unity_reflect(action: "search", query: "<a type this change ADDED>", scope: "all")`

   A deleted type that still resolves, or an added type that does not, is proof of a stale
   DLL → report STALE ASSEMBLY. Do not report COMPILE FAILED (there may be no code defect)
   and do not proceed to the tests.

   If the change added and deleted no types, say which files changed and that the probe was
   not applicable — never silently skip it. Do not substitute `run_tests(test_names: [...])`:
   it silently matched 0 tests even with correct fully-qualified names, producing the same
   green-on-nothing it would be meant to detect.
6. If the assembly is current → use `mcp__UnityMCP__run_tests` to run all Edit Mode tests.
7. Check test results for any failures.
8. If any tests fail → report TEST FAILED with test names and failure messages. Stop here.
9. If all tests pass → report VALIDATED.

## Output Format
VALIDATED — zero compile errors, assembly confirmed current, all tests pass.

VALIDATED (assembly unprobed) — zero compile errors, all tests pass; the change added and
deleted no types, so the stale-assembly probe was not applicable and assembly freshness is
NOT established. Files changed: [list].

COMPILE FAILED:
- [error message] — [file:line]

STALE ASSEMBLY — the loaded DLL predates this change; the clean console is not about this code.
- probe: [type name] — [still resolves after deletion / does not resolve after addition]

TEST FAILED:
- [test name] — [failure message]
```

### Validator Loop (max 2 fix passes)

> **STALE ASSEMBLY is not a fix pass — do not spawn a coder for it.** There may be no code
> defect at all; the Editor is simply serving an old DLL. Re-run the validator after a
> forced refresh, and if the probe still says stale, stop and tell the user: this needs the
> Editor looked at, and burning a fix pass on it sends a coder to edit correct code.

If validator reports **COMPILE FAILED** or **TEST FAILED** → spawn a **unity-coder** subagent to fix the issues:

```
You are a senior C# Unity developer. Fix the following build or test failures.

## Original Task
[INSERT HERE: the task description from the /implement argument]

## Failures (fix ALL of these)
[INSERT HERE: the full COMPILE FAILED or TEST FAILED output from the Unity Validator]

## Rules
- Fix only what is listed — do not refactor anything else
- For assembly definition issues: check that the test assembly references the correct game assembly and has NSubstitute in precompiledReferences with overrideReferences: true
- For compile errors: fix the exact file:line reported
- For test failures: fix the implementation, never change the test

## When Done
List every file you changed. Report: DONE or BLOCKED.
```

After unity-coder fixes → re-run the **Unity Validator** on the updated files.

If still failing after **2 fix passes** → show **EXHAUSTION_GATE** (`.claude/docs/director-gates.md`) with
`$WHAT_WAS_RETRIED` = the Unity validator, `$N` = 2, `$PASS_TYPE` = fix, and every remaining
compile error or test failure listed. Fill `Skipping ships:` from the errors themselves —
`skip` here hands the reviewer code that does not compile, so say so.

---

## Step 3 — Reviewer

Reviewer priority — try in order, fall back if unavailable:
1. Codex, run from this session — no subagent: write the reviewer prompt below to a file in the session scratchpad and run `.claude/scripts/codex-review.sh <that file>` with Bash (`timeout: 600000`). Exit 0 → its stdout is the verdict. Exit 1 or 3 → step 2. Never spawn `codex:codex-rescue` for a review: it loads every rule (~70k tokens) only to forward this same call.
2. Spawn Agent with `subagent_type: "unity-reviewer"` (fallback if Codex unavailable)

```
You are acting as a CODE REVIEWER, not a fixer. Do not modify any file. Your only
output is a review verdict.

Review the following Unity C# implementation.

## What Was Implemented
[INSERT HERE: the task description from the /implement argument]

## Scope lock (MANDATORY)
Review ONLY the files listed under "Files Changed". Read each one in full before
judging it. Never run a bare `git diff` — scope every diff with explicit paths
(`git diff -- <path> <path>`). The orchestration ledger is NOT part of any task and
must never be reported as a scope violation: `.claude/**`, `docs/**`, `*.json`,
`*.jsonl`, `*.md` (unless a `.md` is itself listed under "Files Changed").

## Files Changed
[INSERT HERE: the list of files modified by the Coder agent]

## Review Criteria
1. Tests — all pre-written tests pass; no test files were modified
2. Architecture (gate `TD-ARCHITECTURE`) — VContainer DI, no singletons, interfaces only across modules
3. Naming — PascalCase types, _camelCase private fields
4. Performance (gate `TD-PERFORMANCE`) — no allocations in Update/FixedUpdate, no LINQ on hot paths
5. Events — IEvent structs past-tense with Event suffix, published via IEventBus
6. UniTask — no async void outside lifecycle, CancellationToken on every async method
7. Unity null safety — no ?. or is null on UnityEngine objects
8. Serialization — FormerlySerializedAs on any renamed [SerializeField]
9. Unity engine risk (gate `TD-UNITY-RISK`) — no API listed in `docs/engine-reference/unity/deprecated-apis.md` is used; the change does not fall in an area listed in `breaking-changes.md`; where `current-best-practices.md` names a better alternative, it was used or the deviation is stated
10. Scope discipline (gate `CD-SCOPE`) — **count the callers of every type, method and field this change introduces.** **Zero callers anywhere is a violation** — name it, including an interface nobody implements or consumes, a private method nothing invokes, and a field nothing reads. **Exactly one production caller is not a violation** — the test suite is the second caller (`rules/architecture.md` → one-caller rule); do not read this exception as "never flag an abstraction". Also: no file was changed that the task did not require, and no unrelated code was refactored

## Output contract (MANDATORY — a verdict that violates this is invalid)
Emit one line per item, for every one of the 10 review criteria above. No item may be
omitted, merged, or answered "n/a" without a stated reason. Format:

  <N> | CONFIRMED or GAP | <file>:<line> | <one sentence of evidence you actually read>

**`GAP` requires a violation you can point at.** If you looked and the criterion is met, the verdict is `CONFIRMED` — write it and move on. A `GAP` whose own evidence sentence says no violation is present ("no `?.` misuse found", "namespace format itself is fine") is **invalid**, and so is a `GAP` for something that merely *could* have been done differently. Measured 2026-08-21 on a planted-defect fixture: 4 of 10 criteria came back `GAP` with evidence that contradicted the verdict — the per-item line requirement pressures invention. Filling every line is mandatory; finding a fault on every line is not.

A CONFIRMED with no `file:line` is invalid. Restating the criterion back is not
evidence — cite what is actually in the file. Presence of a symbol is not evidence
that its contract is correct.

Then a final line:

  Verdict: APPROVED (only if zero GAP) or CHANGES NEEDED
```

> **Why this prompt is shaped this way — do not simplify it.** See the measurement
> note in `orchestrate.md` Step 3: without the scope lock and the per-item output
> contract, the Codex reviewer made 1 tool call, answered 3 of 12 criteria, returned a
> reasonless APPROVED, and reported the orchestration ledger as a scope violation.

### Review Loop

Repeat until APPROVED or stopped (max 3 passes):

1. If reviewer reports **CHANGES NEEDED** → spawn a **unity-coder** subagent to fix every listed issue:
   ```
   You are a senior C# Unity developer. Fix the following review issues.

   ## Original Task
   [INSERT HERE: the task description from the /implement argument]

   ## Review Feedback (fix ALL of these)
   [INSERT HERE: the full CHANGES NEEDED list from the Reviewer]

   ## Rules
   - Fix only what the reviewer flagged — do not refactor anything else
   - Read .claude/CLAUDE.md before making changes

   ## When Done
   List every file you changed with a one-line summary.
   Report: DONE or BLOCKED with reason.
   ```

2. After unity-coder fixes → re-run the reviewer using the same priority order (`codex-review.sh` → unity-reviewer) with the updated files.

3. If APPROVED → proceed to Step 3.5.

4. If still **CHANGES NEEDED** after 3 passes → show **EXHAUSTION_GATE** (`.claude/docs/director-gates.md`)
   with `$WHAT_WAS_RETRIED` = the reviewer loop, `$N` = 3, `$PASS_TYPE` = reviewer, and every
   remaining finding listed. Fill `Skipping ships:` from the reviewer's own findings — it
   already named the rule each one violates. `skip` proceeds to the verifier.

---

## Step 3.5 — Unity Verifier (Final Bounded Check)

**Skip check — first.** If no code-writing agent (coder, unity-coder, fixer) ran since Step 2.5 last returned
`VALIDATED` — the reviewer approved on its first pass — the tree is the one Step 2.5 already compiled and tested:
- no `.prefab` in Files Changed → skip this step, print `Step 3.5 skipped — tree unchanged since Step 2.5 VALIDATED.`
  and continue to Step 3.6;
- a `.prefab` in Files Changed → spawn the verifier below with instruction 4 only (prefab structure); drop 1-3 and 5.

> **Why:** measured on a downstream project, `unity-verifier` ran `run_tests` 51 times across 42 spawns, and here it
> re-ran Step 2.5's compile + test on byte-identical code. A fix pass changes the tree, so any fix since Step 2.5
> runs this step in full — the skip never covers code nobody tested.

Otherwise spawn a **unity-verifier** subagent once with this prompt (max 3 internal iterations):

```
You are a Unity post-implementation verifier. Perform a final bounded check on the delivered implementation.

## What Was Implemented
[INSERT HERE: the task description from the /implement argument]

## Files Changed
[INSERT HERE: the list of files modified by the Coder agent]

## Instructions
Run up to 3 internal fix-check iterations. In each iteration:
1. Use `mcp__UnityMCP__refresh_unity` and wait for compile to finish.
2. Check `mcp__UnityMCP__read_console` for errors.
3. Run `mcp__UnityMCP__run_tests` and check for failures.
4. Verify prefab structure is intact: root holds logic components, Body child holds visual components.
5. If compile errors or test failures exist and iterations remain — fix and re-check.
6. If clean after any iteration → stop and report VERIFIED.
7. If still failing after 3 iterations → report VERIFY FAILED with all remaining issues.

## Output Format
VERIFIED — compile clean, all tests pass, prefab structure valid.

VERIFY FAILED:
- [issue description]
```

If unity-verifier reports **VERIFY FAILED** → show **EXHAUSTION_GATE** (`.claude/docs/director-gates.md`) with
`$WHAT_WAS_RETRIED` = the verifier, `$N` = 3, `$PASS_TYPE` = iteration, and every remaining
issue listed. Fill `Skipping ships:` from those issues — `skip` commits code the verifier
could not get compiling and passing in three tries, so name what is still broken.

---

## Step 3.6 — Play Mode Smoke Test (NON-SKIPPABLE)

> **Lesson:** compiling and passing tests does not guarantee runtime behavior. In the TapToStartView.cs case the wrong state condition was written (Idle instead of TapToStart) — the compiler said nothing, the reviewer missed it, and Play mode would have shown it in ten seconds. It cost three fix cycles.

**This step always waits for manual approval from the user. A code review or a successful compile cannot stand in for it.**

**Agent smoke pass first (only when Unity MCP is connected).** Read `docs/PLAYTEST.md`, enter Play, run
`Tools/Framework/Debug Commands/List`, then use commands (`Run`, per `rules/debug-commands.md`) only to **set up**
the state the feature needs. Reach the feature's outcome through the real path — the in-game action, not a command —
and check what `PLAYTEST.md` says is visible (hierarchy / screenshot), plus `read_console` for errors. Report
observed vs expected in two or three lines, naming any command you used as setup. This does not replace the manual
step below; it tells the user what to look at. If this feature changed the flow or added an outcome, the
hand-written `PLAYTEST.md` sections must already say so — if not, that is a fix before the manual step.

Show the user this message:

```
⚠️  Play Mode Smoke Test — Manual Step

Please check the following in Unity:
  1. Play moduna gir
  2. [INSERT HERE: 1-2 sentences on what should be seen or happen — derive from the implemented feature]
  3. Any errors or unexpected behavior in the Console?

Result:
  ok    — devam et
  fail  — describe the problem and we will fix it
```

Wait for `ok` or `fail`. On `fail` → spawn unity-coder with the reported issue, then repeat from Step 3.5 and Step 3.6.

---

## Step 3.7 — Silent Failure Audit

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

**A coder ran here, so every verification result on the table is now about the previous code.** Step 2.5 said VALIDATED and Step 3 said APPROVED about a tree that no longer exists; carrying those verdicts into COMMIT_GATE hands the human a sign-off on code nobody compiled. Whenever the audit's `fix` branch is taken:

1. Re-run **Step 2.5 — Unity Validator** on the files the audit coder changed. This is the whole gate, stale-assembly probe included — a silent-failure fix routinely deletes a `catch` or adds a type, so the probe is applicable more often here than anywhere else.
2. Re-run **Step 3 — Reviewer** on those same files only, once, with the audit findings as context.
3. If either comes back failing, the fix budget is already spent → show **EXHAUSTION_GATE** (`skip` ships the known-bad state, `stop` abandons). Do not open another fix loop.

Take the same three steps after **any** later coder spawn, not only this one — the Play Mode smoke-test fix at Step 3.6 changes code under exactly the same conditions.

---

## Step 3.8 — Simplification (before the commit, never after)

If `code-simplifier` is available → run a final simplification pass on all changed files.

It sits here and not under Completion for one reason: it **edits code**. Run after Step 4, its edits are not in the commit the user was just shown, and they carry no compile, no test and no review — the two defects the audit re-validation above exists to prevent, arriving one step later through a different door.

If it changed anything, it is a code-writing step like any other: re-run **Step 2.5 — Unity Validator** on what it touched before continuing to COMMIT_GATE. If it changed nothing, say so and continue.

---

### COMMIT_GATE

Show the user the COMMIT_GATE block from `.claude/docs/director-gates.md`.
Pass: task description, all changed files, reviewer verdict, verifier verdict.
Wait for `go` before spawning the committer. `stop` → leave files staged, print summary without committing.

---

## Step 4 — Committer

**Execute commits directly.** Read `.claude/agents/committer.md` for full conventions, then:

- Task implemented: `[INSERT HERE: the task description from the /implement argument]`
- Files changed: `[INSERT HERE: the list of files modified by the Coder agent]`
- Run: `git status`, `git diff` to confirm all changes
- Stage only files related to this task
- Commit message format: `"feat: <short description in English>"`
- One commit unless changes are clearly separable into logical units
- Do NOT push — user pushes manually
- Report: commit hash and message when done

---

## Completion

Run: `rm -f "$(git rev-parse --show-toplevel)/.claude/state/gate-cleared.$CLAUDE_CODE_SESSION_ID" "$(git rev-parse --show-toplevel)/.claude/state/sparc-approved.$CLAUDE_CODE_SESSION_ID"`

Both, and only here — `sparc-approved` is held open for the whole pipeline (Step 2) precisely so the fix passes can re-spawn a coder.

If `superpowers:verification-before-completion` is available → invoke it before reporting done.

If `claude-md-management:revise-claude-md` is available → invoke it to update CLAUDE.md with any new patterns or constraints discovered during this implementation.


Print:
```
## ✓ Implemented
Task: [task description]
Commit: [hash] — [message]
Reviewer: [Codex | Claude] — APPROVED
Plugins used: [list of plugin skills invoked, or "none"]
```

$ARGUMENTS

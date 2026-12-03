# Hook & Rule Effectiveness Cleanup Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Status:** PLANNED, not started.

**Goal:** Remove the hooks and rules that measurably cost turns without catching anything. Make the warn-only hooks
actually reach the model. Wire up the hooks the rules already claim are running.

**Architecture:** One central change: `unity_hook_warn` in `_lib.sh` emits `hookSpecificOutput.additionalContext`
JSON, de-duplicated per session. Every warn hook then moves onto it. Noise hooks are deleted; the plan-time
validators stay. All work happens on a dedicated branch in this template repo. Quick tests (bats, syntax, JSON) run
here; the real smoke test runs in a downstream project (word-soda) on its own branch.

**Tech Stack:** bash hooks + `_lib.sh`, jq, bats (`/opt/homebrew/bin/bats`), Python 3 (report script), Claude Code
hook protocol (`PreToolUse` / `PostToolUse` additionalContext, `Stop` decision, `SubagentStop`).

**Spec:** this document's **Evidence** section. Measured 2026-11-26 from session transcripts of `nile-jelly-slicer`
(51 main sessions, 11-24 → 11-26) and `word-soda` (136 main sessions, 11-13 → 11-26), subagents included, plus both
projects' current code.

**End State:**
- Branch `hook-effectiveness-cleanup` (off `improvement`) holds every change below, one commit per task.
- `unity_hook_warn` prints a single-line JSON `additionalContext` on stdout and exits 0. The same
  (hook, file, message) is reported at most once per session. Every PostToolUse/PreToolUse warn hook calls it.
- Deleted: `check-ls-grep.sh`, `check-null-propagation.sh`, their bats files and every doc/CLAUDE.md line that
  describes them. `verify-after-write.sh` is replaced by `track-edit.sh`, which only records the path
  (`unity_track_edit`) so `stop-verify` / `session-save` / `pre-compact` keep their input. `gateguard.sh`,
  `track-read.sh`, `lib-gateguard-facts.sh` and `validate-plan-facts.sh` are untouched, except that the gateguard
  "PLAN ROOT NOT FOUND" message is fixed (Task 3).
- `stop-verify.sh` no longer runs `dotnet build`. A `.sh`/`.json` syntax error written this session makes it return
  `{"decision":"block","reason":…}` once (`stop_hook_active` respected).
- `check-async-void.sh` blocks (exit 2). `warn-serialization.sh` stays a warning and stays silent when the field type
  changed.
- `.claude/settings.json.new` exists with: removed hooks unregistered; `SubagentStop → subagent-stop-settle.sh`,
  `PreToolUse Edit|Write → check-debug-commands.sh`, `PostToolUse Edit|Write → check-playtest-drift.sh` added. The user
  swaps it in by hand.
- Rules: `csharp-unity` Card 4 (`#region`) gone. Handler-interface wording changed (Task 8). Duplicate skills
  `skills/core/solid-oop.md` and `skills/core/bootstrap-pattern.md` gone. Dated history lines moved out of
  always-loaded rules. CLAUDE.md incident paths fixed.
- `.claude/scripts/hook-effectiveness-report.py` reproduces the Evidence table from any project's transcripts.
- Full bats suite green here. The word-soda smoke checklist (Task 11) is all ticked. The re-measurement (Task 12) is
  scheduled.

## Verified by direct experiment (not inferred)

**Hook visibility probe, 2026-11-26.** An isolated scratch repo had five PostToolUse `Write` hooks, each printing a
random token. Headless `claude -p` ran it 3 times (haiku, sonnet, sonnet). The session transcript's
`api-request-blob` is what was actually sent to the model:

| Output form | Reached the model |
|---|---|
| exit 0 + stderr (all of today's warn hooks) | **No.** Recorded as `hook_success` only. |
| exit 0 + plain stdout | **No.** |
| exit 0 + JSON `hookSpecificOutput.additionalContext`, two hooks on one Write | **Yes, both** (merged) |
| exit 2 + stderr | **Yes** |

Task 10 Step 5 re-runs this probe against the real `_lib.sh` after Task 2.

**Pre-execution risk checks, 2026-11-26.** These were run before any code change, because the goal is not to
break the existing structure.

1. **Would visible warnings push the model into wrong fixes?** Every warn hook was run over every current game
   script of both projects (540 files, sandbox copies in the scratchpad, no repo touched):

   | Hook | Files flagged | Verdict |
   |---|---|---|
   | `check-no-hotpath-expensive-calls` | 3 | **3/3 false positives.** "Bare transform" on *another* object's `.transform` (`_knife.transform.position`, `_collider.transform.lossyScale`); no GC, and the suggested `[SerializeField] Transform _transform` fix is meaningless there. |
   | `check-no-runtime-instantiate` (Destroy branch) | 6 | **All false positives, and harmful if acted on.** `Destroy(_mesh)` / `Destroy(_meshFilter.sharedMesh)` free runtime-generated meshes; removing them leaks memory. Pool cleanup `Destroy` is correct. One hit is generated Input System code. |
   | `check-mono-justification` | 9 | Line counts are true, but it flags Providers (`VfxProvider` 341, `InputProvider` 203), while the rule's ≤ 80 target is for Controller/View shells. It also flags the generated `JellySlicerControls.cs`. |
   | `check-test-scene-exists` | 1 | True positive (template's `SamplePlayModeTests` points at a missing scene). |
   | linq-hotpath, getcomponent-in-awake, unitask-cancellation, async-void, architecture-doc | 0 | Silent on current code. |

   → Task 4 now fixes or narrows the first three **before** they become visible.
2. **SubagentStop timing and payload.** A headless probe spawned one subagent running `sleep 15`. `SubagentStop`
   fired at 18.0 s, i.e. at real completion, not at the dispatch ack, with `agent_type` and `agent_id` in the
   payload. The double-decrement case is already pinned by `subagent-stop-settle.bats` ("a SubagentStop after its own
   fallback matured does not decrement twice"). Not yet proven: background agents in an interactive session (Task 11).
3. **Stop-block loop.** A probe Stop hook returning `{"decision":"block"}` was called twice: `stop_hook_active=false`
   (blocked; the model read the reason and acted), then `true` (allowed). No loop.
4. **Rule-change conflicts.** No hook enforces Handler interfaces or `#region`. Two reviewer prompts do enforce
   Handler interfaces: `agents/reviewer.md:125` and `agents/unity-reviewer.md:57`. Changing only the rule would make
   reviewers return CHANGES NEEDED for code that follows the new rule. `#region` is required in
   `commands/implement.md:278`, `commands/orchestrate.md:129,430`, `agents/unity-coder.md:87`,
   `tests/reviewer-fixtures/make-fixture.sh` + README D6, plus skill templates. → Task 8 lists them all.
5. **`check-async-void` exemptions** cover lifecycle methods and test folders only. A UI callback `async void
   OnClick()` would be blocked. This is consistent with `unity-async.md` (UniTask + `.Forget`), and there are 0
   occurrences today. No change.

**Dependency findings the first draft missed (why Task 0.5 exists):**
- `verify-after-write.sh` is the **only** caller of `unity_track_edit`, which fills `session-edits.txt`.
  `stop-verify.sh`, `session-save.sh` and `pre-compact.sh` read that file. Deleting the hook outright would silently
  empty all three, so it is replaced by `track-edit.sh` (Task 3).
- `gateguard.sh` is not only a "Read first / present facts" hook. It is the **write-time enforcer of plan
  coverage**: game code (`_GameFolders/Scripts/*.cs`) not declared in an approved `tasks.md` is blocked, including
  inside subagents, where `guard-pipeline-direct-work.sh` does not reach. 63 of its 185 blocks were this branch.
  **It stays.**

## Evidence (baseline — Task 12 compares against this)

Blocks are counted once per `tool_use_id`. Earlier drafts counted transcript lines, which double-count; their
339 / 216 figures were wrong.

| Finding | Number | Consequence |
|---|---|---|
| Exit-0 hook output never reaches the model (proven above) | `verify-after-write` 401 CS-error reports, 1,402 runs, 61.6 min; Mono >150 lines 53; serialization 7 | Warn hooks are inert → Task 2, 4 |
| `check-null-propagation` warnings | 84 over 19 files, 0 true positives (all interfaces, `IDisposable`, UI Toolkit elements); never seen by the model, so deleting it changes no behaviour | Delete → Task 3 |
| `gateguard` blocks | 185 = STAGE 1 "Read first" 117, game code not in plan 63, non-game "present facts + retry" 4, other 1 | **Keep.** Plan-coverage enforcement. STAGE 1 overlaps Claude Code's native read-before-edit, but removing it may only move the block to the native error. Task 12 measures it; not removed here. |
| `check-ls-grep` blocks | 153, zero correctness value | Delete → Task 3 |
| `stop-verify` CS0246 errors | 47, of which 28 name a type Written in that same session (stale Unity csproj → false positive) | Drop `dotnet build` → Task 5 |
| `warn-serialization` sample | `_winPanelView → _winPopupView` also changed type; `FormerlySerializedAs` would be wrong | Stay warn, skip type change → Task 4 |
| `async void` in game code | 0 in both projects | Blocking costs nothing → Task 6 |
| `subagent-stop-settle.sh` registration | absent in template, word-soda and nile `settings.json` | Depth decrement relies on the 1800 s fallback → Task 7 |
| `check-debug-commands.sh`, `check-playtest-drift.sh` registration | absent everywhere; `architecture.md` / `debug-commands.md` claim they block | Register → Task 7 |
| `I*Handler` mocked in tests | 0 of 14 Handlers (all are Pattern B `Func<>` factories) | Reword the rule → Task 8 |
| `#region` presence | 72–73 % of class files; no hook enforces it | Delete the card → Task 8 |
| `skills/core/solid-oop.md`, `skills/core/bootstrap-pattern.md` Reads | 0 in both projects | Delete → Task 8 |
| Hooks that earned their place (keep untouched) | `check-write-via-bash` 45, `guard-gate-cleared` 18, `guard-pipeline-direct-work` 17, `guard-editor-runtime` 6, `check-no-monobehaviour-in-services` 4, `check-duplicate-symbol` 1 | — |
| Bats baseline | 802 tests, 0 failing, ~100 s | Quick-test reference |

**Not measured, so not touched:** path-scoped `*-reference.md` rules (they auto-load without a Read, so a Read count
proves nothing), `validate-plan-facts` / `validate-plan-paths` (they run at plan time with their own pass/fail
output), the `ITickable` ban (measured cost is 1–2 forwarder classes, so it stays).

## Global Constraints

- All work on branch `hook-effectiveness-cleanup`, created from `improvement`. Nothing merges to `main` until Task 11
  passes.
- `settings.json` is edited only by the user. Claude writes `.claude/settings.json.new` plus a diff, and the user
  swaps it in (`check-config-protection.sh`; same procedure as `docs/plans/hook-reliability-fix.md` Item 1).
- Never write a project file through Bash (`check-write-via-bash.sh`). Use Edit/Write.
- Downstream repos (word-soda, nile) are touched only after the user explicitly approves, and only on a new branch
  there.
- Hook paths in `settings.json` keep the `"$CLAUDE_PROJECT_DIR"/.claude/hooks/<name>.sh` form.
- The kill switches `DISABLE_UNITY_HOOKS=1` and `DISABLE_HOOK_<NAME>=1` and the profile levels keep working for every
  remaining hook.

## Rollback

Every change can be undone without touching `main`.
- **Template:** the work lives only on `hook-effectiveness-cleanup`. Abandon it with `git switch improvement`. After
  the merge, `git revert -m 1 <merge sha>` on `improvement`.
- **settings.json (either repo):** before every swap, `settings.json.bak` is kept. Undo:
  `! mv .claude/settings.json.bak .claude/settings.json` + restart.
- **One misbehaving hook, no revert needed:** `DISABLE_HOOK_<NAME>=1` (e.g. `DISABLE_HOOK_SUBAGENT_STOP_SETTLE=1`).
  `subagent-stop-settle` degrades safely: the 1800 s fallback still decrements.
- **word-soda:** the work lives only on `chore/hook-effectiveness-cleanup`. Abandon it with
  `git switch <previous branch>`.

## Review Focus

1. Several PostToolUse hooks emit JSON on the same Write. Each must print exactly one JSON object on stdout and
   nothing else (a stray `echo` breaks the parse). Test: Task 2 asserts that `stdout | jq -e .` succeeds and that
   there is no extra stdout line.
2. A warn hook that also used to print an explanation block to stderr: that text must now be inside
   `additionalContext`, not lost. Test: Task 4 asserts the key phrase is in `.hookSpecificOutput.additionalContext`.
3. Dedupe must not swallow a new problem in the same file. Test: Task 2, the same file with a different message emits
   twice.
4. `stop-verify` must not loop. Test: Task 5, input `{"stop_hook_active":true}` with a broken JSON file in the batch
   → exit 0, no block.
5. A narrowed hook must still catch its real cases, not go silent everywhere. Test: Task 4's
   `mono: 160-line *Controller warns` and the hot-path hook's existing GetComponent / `Camera.main` /
   `FindObjectOfType` tests stay green.

---

### Task 0: Branch and baseline

**Files:** none modified; this plan file is committed.

- [ ] **Step 1:** `git switch improvement && git switch -c hook-effectiveness-cleanup`
- [ ] **Step 2:** `bats .claude/hooks/tests/ 2>&1 | grep -c '^not ok'`. Expected: `0`. Record the total from
  `bats --count .claude/hooks/tests/` (expected 802).
- [ ] **Step 3:** Commit `docs/plans/hook-effectiveness-cleanup.md` — `docs(plans): hook and rule effectiveness cleanup plan`.

### Task 0.5: Dependency pre-flight for every hook this plan removes or changes

The first draft would have broken `session-save`, `pre-compact` and gateguard's plan-coverage enforcement. This task
makes that class of miss mechanical rather than a matter of memory.

**Files:** Create `docs/plans/hook-effectiveness-cleanup.deps.md` (working note, deleted in Task 10).

- [ ] **Step 1:** For each hook touched by Tasks 3–6 (`check-ls-grep`, `check-null-propagation`,
  `verify-after-write`, `stop-verify`, `check-async-void`, `warn-serialization`, and each warn hook in Task 4), list:
  (a) every `_lib.sh` function it calls; (b) every state file it writes (`grep -n 'UNITY_[A-Z_]*FILE\|STATE_DIR' <hook>`);
  (c) for each such function or state file, every other hook or script that reads it
  (`grep -rn '<name>' .claude/hooks .claude/scripts`).
- [ ] **Step 2:** Any hook whose output another component reads gets a replacement row before it is deleted (as
  `verify-after-write` → `track-edit.sh` already does). Expected: no row left with a reader and no replacement.
- [ ] **Step 3:** No commit. The note travels with the branch and is deleted in Task 10.

### Task 1: Measurement script in the repo

The scratchpad scripts from the 2026-11-26 session become one reproducible tool, so Task 12 can re-run it.

**Files:**
- Create: `.claude/scripts/simulate-warn-hooks.sh <project-root>...`. Copies each project's `Assets/_GameFolders`,
  `Assets/_Framework` and `.claude/project-features.json` into a `mktemp -d` sandbox. Runs every PostToolUse warn
  hook with a synthetic `Write` payload per `.cs` file (`UNITY_HOOK_STATE_DIR` and `CLAUDE_PROJECT_DIR` point into the
  sandbox, so no real repo is written). Prints `<hook> <file> <first message line>` per hit and a per-hook count.
  This is the 2026-11-26 scratchpad procedure made repeatable.
- Create: `.claude/scripts/hook-effectiveness-report.py`
- Create: `.claude/hooks/tests/fixtures/hook-report/session.jsonl` (hand-written, ~10 lines)
- Test: `.claude/hooks/tests/hook-effectiveness-report.bats`

**Interfaces:**
- Produces: `python3 .claude/scripts/hook-effectiveness-report.py <transcript-dir>... [--since YYYY-MM-DD] [--until YYYY-MM-DD] [--json]`.
  The date filter uses each session's first `timestamp`, so a past baseline can be re-counted after new sessions
  are added. Prints three
  sections. **BLOCKS** counts `PreToolUse:* hook error: [.../hooks/<name>.sh]` per tool_result, de-duplicated per
  tool_use_id. **WARN (exit 0, unseen)** counts `attachment.type == hook_success` whose stdout/stderr matches
  `WARN|Warning`, per hook. **CONTEXT** counts `hook_additional_context` per hook name. `--json` prints the same as
  `{"blocks":{}, "warn_unseen":{}, "context":{}}`.

- [ ] **Step 1:** Write the fixture with one gateguard block, one ls-grep block (the same tool_use_id seen twice, to
  pin the de-duplication), one `hook_success` warning from `check-mono-justification`, and one
  `hook_additional_context`.
- [ ] **Step 2:** Bats test `report counts each hook once per tool_use_id`. Run the script with `--json` on the
  fixture dir and assert `.blocks.gateguard == 1`, `.blocks["check-ls-grep"] == 1`,
  `.warn_unseen["check-mono-justification"] == 1`.
- [ ] **Step 3:** Run it. Expected: FAIL (script missing).
- [ ] **Step 4:** Implement the script with the stdlib only. Walk `*.jsonl` and `*/subagents/*.jsonl`.
- [ ] **Step 5:** Run it. Expected: PASS. Then run it on both real transcript dirs with `--until 2026-11-26`.
  Expected: the block counts match the Evidence table (gateguard 185, check-ls-grep 153, check-write-via-bash 45).
  A small surplus is acceptable only if sessions from 11-26 itself were added later; note it.
- [ ] **Step 6:** Run `simulate-warn-hooks.sh` on both projects as they are **before** any hook change. Expected:
  the same picture as pre-execution check 1 (hot-path 3, instantiate 6, mono 9, test-scene 1, others 0), allowing
  for code committed in those projects since. This is the "before" snapshot for Task 4 Step 5. Save its output
  in the commit body.
- [ ] **Step 7:** Commit `feat(scripts): hook effectiveness report and warn-hook simulation`.

### Task 2: Make `unity_hook_warn` reach the model

**Files:**
- Modify: `.claude/hooks/_lib.sh` (`unity_hook_warn`, currently lines 130–135, and its comment)
- Modify: `.claude/hooks/session-restore.sh` (clear the dedupe file at SessionStart)
- Test: `.claude/hooks/tests/lib-hook-warn.bats` (new)

**Interfaces:**
- Produces: `unity_hook_warn "<message>"`. Reads `UNITY_HOOK_EVENT` (default `PostToolUse`; PreToolUse hooks set it
  before calling) and `UNITY_HOOK_NAME` (default: the caller's script basename without `.sh`). It prints one line:
  `jq -cn --arg e "$UNITY_HOOK_EVENT" --arg c "[<name>] <message>" '{hookSpecificOutput:{hookEventName:$e,additionalContext:$c}}'`.
  Then it exits 0.
- Dedupe key: `sha1(<name>|<file_path or ->|<message>)`, appended to `${UNITY_HOOK_STATE_DIR}/warn-seen.txt`. A key
  that is already present → exit 0 silently. `UNITY_HOOK_FILE` carries the file path when the caller has it.
- `UNITY_HOOK_MODE=warn` (downgraded blocks) keeps using stderr. Not in scope.

- [ ] **Step 1:** Bats test `warn emits one valid JSON object on stdout`: `run` a 3-line harness script that sources
  `_lib.sh` and calls `unity_hook_warn "x"`. Assert `status == 0`, `echo "$output" | jq -e '.hookSpecificOutput.additionalContext == "[harness] x"'`
  and exactly 1 output line.
- [ ] **Step 2:** Bats test `PreToolUse event name is honoured`: `UNITY_HOOK_EVENT=PreToolUse` →
  `.hookSpecificOutput.hookEventName == "PreToolUse"`.
- [ ] **Step 3:** Bats tests `same file+message is reported once per session` (second call → empty output) and
  `same file, different message is reported again` (Review Focus 3).
- [ ] **Step 4:** Run them. Expected: FAIL.
- [ ] **Step 5:** Implement. Fix the comment: exit-0 stderr is **not** seen by the model; additionalContext is.
  Add `warn-seen.txt` to the `rm -f` list in `session-restore.sh`.
- [ ] **Step 6:** Run the full suite. Expected: 0 failing. The existing tests for `check-architecture-doc`,
  `check-mono-justification` and `check-playtest-drift` that assert on stderr text now fail. Update their assertions
  to read the JSON `additionalContext` instead of `$output` stderr, in this commit.
- [ ] **Step 7:** Commit `fix(hooks): warn hooks emit additionalContext so the model sees them`.

### Task 3: Delete the noise hooks, keep the edit tracker

**Files:**
- Delete: `.claude/hooks/check-ls-grep.sh`, `.claude/hooks/check-null-propagation.sh`,
  `.claude/hooks/tests/check-ls-grep.bats`, `.claude/hooks/tests/check-null-propagation.bats`
- Replace: `.claude/hooks/verify-after-write.sh` → `.claude/hooks/track-edit.sh`. It reads `.tool_input.file_path`,
  calls `unity_track_edit "$FILE_PATH"` and exits 0. No build, no output.
- Test: `.claude/hooks/tests/track-edit.bats` (new)
- Modify: `.claude/hooks/gateguard.sh`, the "PLAN ROOT NOT FOUND" block (lines ~190–200). It printed 26 times with a
  misleading message. When `UNITY_PLAN_ROOT` / `docs` is absent, say that plan coverage is unavailable and fall
  through to the existing STAGE 2 text. No block-logic change.
- Modify: `.claude/CLAUDE.md`: delete the "Shell Commands (NON-NEGOTIABLE)" section.
- Modify: `.claude/docs/hooks-blocking.md`, `hooks-warning.md`, `hook-profiles.md`, `quick-start.md`, `README.md`
  (hook tables): remove the two deleted hooks and rename `verify-after-write` → `track-edit`. Files under
  `docs/PLAN_*`, `docs/archive/`, `docs/superpowers/` and `docs/incidents/` are history. Leave them.
- Create: `.claude/settings.json.new` (first version; Task 7 extends it). Remove `check-ls-grep` and
  `check-null-propagation`; point the `verify-after-write` entry at `track-edit.sh` with the status message
  "Tracking edit..."; change nothing else.

- [ ] **Step 1:** Bats test `track-edit records the written path for stop-verify and session-save`: pipe
  `{"tool_input":{"file_path":"/tmp/x/A.cs"}}` into the hook with a temp `UNITY_HOOK_STATE_DIR`. Assert exit 0,
  empty stdout, and `session-edits.txt` contains `/tmp/x/A.cs`. Then run `session-save.sh` with the same state dir
  and assert its output or state file lists `A.cs` (whichever the existing `session-save.bats` asserts on).
- [ ] **Step 2:** Run it. Expected: FAIL. Implement `track-edit.sh` (`chmod +x`). Run it. Expected: PASS.
- [ ] **Step 3:** `grep -rn -E 'check-ls-grep|check-null-propagation|verify-after-write' --exclude-dir=state --exclude-dir=.git . | grep -v -E 'docs/(PLAN_|archive/|superpowers/|incidents/|plans/)'`.
  Edit every hit, then re-run. Expected: empty.
- [ ] **Step 4:** `for f in .claude/hooks/*.sh; do bash -n "$f" || echo "$f"; done`. Expected: no output.
  `jq . .claude/settings.json.new >/dev/null`. Expected: exit 0. `diff <(jq -S . .claude/settings.json) <(jq -S . .claude/settings.json.new)`
  shows two removals and one command rename.
- [ ] **Step 5:** Full bats. Expected: 0 failing, with `gateguard.bats`, `session-restore.bats`,
  `validate-plan-facts.bats`, `lib-gateguard-facts.bats` and `session-save.bats` among the passes.
- [ ] **Step 6:** Commit `chore(hooks): remove ls-grep and null-propagation, replace verify-after-write with track-edit`.

### Task 4: Move every warn hook onto `unity_hook_warn`

**Files (modify):** `check-no-hotpath-expensive-calls.sh`, `check-no-linq-hotpath.sh`,
`check-getcomponent-in-awake.sh`, `check-no-runtime-instantiate.sh`, `check-unitask-cancellation.sh`,
`check-test-scene-exists.sh`, `check-ecs-structural-changes.sh`, `check-architecture-doc.sh` (warn branch only),
`warn-serialization.sh`, `graph-auto-update.sh` (warn branch), `check-input-system.sh` (warn branch; sets
`UNITY_HOOK_EVENT=PreToolUse`). `check-mono-justification.sh` and `check-playtest-drift.sh` already call it and only
need `UNITY_HOOK_FILE` set.
**Test:** the existing bats file of each hook.

**Interfaces:**
- Consumes: `unity_hook_warn`, `UNITY_HOOK_EVENT`, `UNITY_HOOK_FILE` (Task 2).

**Narrow before exposing (pre-execution check 1).** These three changes land in this task, before the hooks start
reaching the model:
- `check-no-hotpath-expensive-calls.sh`: delete the "Bare transform property" check. Keep the other checks
  (GetComponent / Find / Camera.main in hot paths).
- `check-no-runtime-instantiate.sh`: delete the `Destroy()` warning branch. Keep its blocking branch unchanged.
- `check-mono-justification.sh`: the "> 150 lines" warning applies only to `*Controller.cs` / `*View.cs`. Skip any
  file whose first 5 lines contain `<auto-generated`.
- Add bats tests: `hot-path: other object's .transform in Update is silent`,
  `instantiate: Destroy of a runtime mesh is silent`, `mono: 160-line *Provider is silent`,
  `mono: 160-line *Controller warns`, `mono: auto-generated file is silent`.

- [ ] **Step 1:** In each bats file, change the warn assertions to
  `echo "$output" | jq -e '.hookSpecificOutput.additionalContext | contains("<key phrase>")'`, keeping today's key
  phrase (Review Focus 2). Add a test to `warn-serialization.bats`:
  `stays silent when the field type changed with the name` — old
  `[SerializeField] private WinPanelView _winPanelView;`, new `[SerializeField] private WinPopupView _winPopupView;`
  → empty output.
- [ ] **Step 2:** Run them. Expected: FAIL.
- [ ] **Step 3:** In each hook, replace the `echo …` / `>&2` warning block with one `unity_hook_warn "<same text>"`
  call. Multi-line text goes in as one string. In `warn-serialization.sh`, compare the declared type of the
  old and new field and skip when it differs.
- [ ] **Step 4:** Full bats. Expected: 0 failing. `grep -L unity_hook_warn` on the file list above. Expected: empty.
- [ ] **Step 5:** Re-run the sandbox simulation (Task 1's `simulate-warn-hooks.sh`) on fresh copies of both
  projects and compare with the Task 1 Step 6 snapshot. Expected: hot-path "bare transform" hits 0; instantiate
  Destroy hits 0; mono only `*Controller.cs` / `*View.cs` files over 150 lines (on 2026-11-26 these were
  `BubbleController` 182, `PieceController` 181, `HudView` 170 and `ScreenView` 215, so the list may differ if
  those projects changed since); test-scene unchanged; every other hook unchanged. Any hit not in the "before"
  snapshot → classify it before continuing.

Root cause of the hot-path false positives, for the record: the regex `(^|[^_a-zA-Z0-9])transform\.` accepts `.` as
the preceding character, so `_knife.transform` matches. The check is deleted rather than fixed, because today it is
invisible and deleting it changes nothing the model sees.
- [ ] **Step 6:** Commit `fix(hooks): route all warn hooks through unity_hook_warn, drop false-positive checks`.

### Task 5: `stop-verify` without `dotnet build`

The `dotnet build` step is a false positive 60 % of the time (stale csproj). Unity compilation through
`unity-verifier` is the source of truth.

**Files:**
- Modify: `.claude/hooks/stop-verify.sh` (drop the `SLN` / `dotnet build` block; collect `.sh` / `.json` failures)
- Test: `.claude/hooks/tests/stop-verify.bats` (create, or extend if present)

**Interfaces:**
- Input: Stop payload on stdin. Read `.stop_hook_active` with jq instead of discarding stdin.
- Output: no failures, or `stop_hook_active == true` → exit 0, no stdout. Failures → stdout
  `{"decision":"block","reason":"stop-verify: syntax errors in files written this session:\n<path>: <first error line>…"}`,
  exit 0.

- [ ] **Step 1:** Tests. `blocks once on a malformed json written this session`: seed `$UNITY_EDITS_FILE` with a temp
  `bad.json` containing `{`. Assert `.decision == "block"` and that `.reason` contains `bad.json`.
  `does not block when stop_hook_active is true` (Review Focus 4). `ignores .cs files — no dotnet invoked`: put
  a stub `dotnet` on PATH that touches a marker file, and assert the marker is absent.
- [ ] **Step 2:** Run them. Expected: FAIL.
- [ ] **Step 3:** Implement. Update the header comment ("Exit: 0 always; blocks via decision JSON once per stop").
- [ ] **Step 4:** Full bats. Expected: 0 failing.
- [ ] **Step 5:** Commit `fix(hooks): stop-verify drops dotnet build and blocks on syntax errors`.

### Task 6: `check-async-void` blocks

**Files:** Modify `.claude/hooks/check-async-void.sh` (warn → `unity_hook_block`), `.claude/docs/hooks-warning.md` →
move its row to `hooks-blocking.md`, `.claude/rules/unity-async.md` (if it says "warns"). Test:
`.claude/hooks/tests/check-async-void.bats`.

This is a PostToolUse hook: exit 2 on PostToolUse feeds stderr back to the model but does not undo the write.
Accepted. The model is told immediately, and with 0 occurrences in both projects the friction is zero.

- [ ] **Step 1:** Change the bats assertions to `status == 2` and stderr containing `async void`. Keep the existing
  `[UnityTest]` / lifecycle-exemption tests as `status == 0`.
- [ ] **Step 2:** Run them. Expected: FAIL. Implement. Run them. Expected: PASS. Full bats green.
- [ ] **Step 3:** Commit `fix(hooks): async void in game code is a blocking error`.

### Task 7: `settings.json.new` — registrations the rules already assume

**Files:** Modify `.claude/settings.json.new` (from Task 3). Modify `.claude/commands/setup-project.md` lines
~1267–1268 (the "inherited once the template's settings.json carries it" note becomes plain fact).

- [ ] **Step 0:** `bats .claude/hooks/tests/subagent-stop-settle.bats`. Expected: 8/8 pass, including "does not
  decrement twice" and "two parallel agents: one finishing leaves the other counted". The timing and payload were
  proven by the 2026-11-26 probe, so no hook change is needed to register it.
- [ ] **Step 1:** Add `"SubagentStop": [{"hooks":[{"type":"command","command":"\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/subagent-stop-settle.sh"}]}]`.
  Add `check-debug-commands.sh` to the existing `PreToolUse` `Edit|Write` matcher group and `check-playtest-drift.sh`
  to the existing `PostToolUse` `Edit|Write` group. Keep the order and status-message style of the neighbouring
  entries.
- [ ] **Step 2:** `jq . .claude/settings.json.new >/dev/null` → exit 0. The diff against `settings.json` shows exactly
  two removals, one command rename (`verify-after-write` → `track-edit`) and three additions.
- [ ] **Step 3:** Commit `chore(settings): stage settings.json.new (2 removals, 1 rename, 3 registrations)`.
- [ ] **Step 4 (user):** The user reviews the diff, then runs
  `! cp .claude/settings.json .claude/settings.json.bak && mv .claude/settings.json.new .claude/settings.json`
  and restarts the session (the hook list is read at start).

### Task 8: Rule and skill cleanup

**Files:**
- Delete: `.claude/skills/core/solid-oop.md`, `.claude/skills/core/bootstrap-pattern.md`. Regenerate
  `.claude/docs/auto-loaded-skills.md` by running `.claude/hooks/auto-load-skills.sh`, not by hand.
- Modify: `.claude/rules/csharp-unity.md`: delete Card 4 (`#region`). Delete the `#region` skeleton in
  `csharp-unity-reference.md`. Remove `#region` checks from reviewer/verifier agent prompts and their fixtures
  (`grep -rn '#region' .claude/agents .claude/commands .claude/tests`).
- Modify: `.claude/rules/solid-oop.md` Interface Scope table and Handler Rules. The Handler row becomes:
  "Handler: an `I*Handler` only when the Controller receives it through a `Func<…, I*Handler>` factory. A Handler
  created with plain `new` has no interface. Handlers are tested as concrete classes." Mirror this in
  `architecture.md` Card 5 GOTCHA and the Module Portability Checklist ("every Handler has `I*Handler`").
  **In the same commit**, update the two reviewer checklists that enforce the old wording:
  `agents/reviewer.md:125` and `agents/unity-reviewer.md:57`. Otherwise reviewers reject code that follows the new
  rule (pre-execution check 4).
- Modify (the `#region` removal, same commit): `commands/implement.md:278`, `commands/orchestrate.md:129,430`,
  `agents/unity-coder.md:87`, `agents/unity-test-builder.md`, `commands/new-module.md`, `commands/setup-project.md`,
  `commands/create-test.md`, `tests/reviewer-fixtures/make-fixture.sh` + `README.md` row D6, and the skill code
  templates (`skills/core/playmode-scene-testing.md`, `code-simplification.md`, `skills/systems/*/SKILL.md`).
  In templates, simply drop the `#region` lines; do not restructure the code.
- Modify: `.claude/rules/bootstrap-pattern.md` Card 6: replace the "History:" bullet with one pointer line to
  `docs/incidents/` (create `docs/incidents/scene-swap-holder-revert.md` holding the moved text).
- Modify: `.claude/CLAUDE.md`: every `docs/incidents/…` pointer becomes `../docs/incidents/…` (the folder is at the
  repo root). Move the dated measurement clauses ("Measured 2026-11-06…", "Measured on word-soda 2026-11-26…",
  "nile `/plan-module` n=4…") into the matching incident files and keep each rule line as rule + pointer.
- Tests: `.claude/tests/rule-awareness-probe/` and `.claude/tests/reviewer-fixtures/` (per `docs/incidents/test-layers.md`).

- [ ] **Step 1:** Make the edits.
- [ ] **Step 2:** `grep -rn -E 'skills/core/(solid-oop|bootstrap-pattern)\.md|#region' .claude --exclude-dir=state`.
  Expected: only intentional hits (none in rules, agents or commands).
- [ ] **Step 3:** For every `../docs/incidents/<x>.md` in CLAUDE.md, `test -f docs/incidents/<x>.md`. Expected: all
  exist.
- [ ] **Step 4:** Run the reviewer-fixture and rule-awareness probes as their READMEs describe. Expected: no fixture
  expects a `#region` finding; the probes pass.
- [ ] **Step 5:** Full bats green. Commit `docs(rules): drop #region card, scope handler interfaces, move history out of rules`.

### Task 9: Execute `docs/plans/template-slimming.md`

Separate plan, already measured: 35 commands and 14 agents with 0 calls. Run its steps as written. Its Step 1 hook
list partly overlaps Task 3 (`_lib.sh`, `session-restore.sh`), so re-grep after Task 3 instead of trusting its list.

- [ ] **Step 1:** Follow `template-slimming.md`. One commit per its steps.
- [ ] **Step 2:** Full bats green.

### Task 10: Quick-test gate (this repo)

- [ ] **Step 1:** `bats .claude/hooks/tests/`. Expected: 0 `not ok`. The total equals 802 minus the deleted files'
  tests plus the new ones; write both numbers in the commit body.
- [ ] **Step 2:** `for f in .claude/hooks/*.sh; do bash -n "$f" || echo BAD "$f"; done`. Expected: no BAD.
  `find .claude/hooks -name '*.sh' ! -perm -u+x`. Expected: empty.
- [ ] **Step 3:** `jq . .claude/settings.json >/dev/null`, after the user swapped it in. Every `hooks/<name>.sh`
  referenced in it exists.
- [ ] **Step 4:** `tests/setup-compile-probe/run-probe.sh` only if Task 8/9 touched `packages/framework/`. Otherwise
  skip and say so.
- [ ] **Step 5:** Re-run the visibility probe against the **real** hooks. In the scratch probe repo, register this
  branch's `check-mono-justification.sh` (via `_lib.sh`) on `PostToolUse Write`. Run
  `claude -p "Write X.cs (a 160-line MonoBehaviour), then output only the text of any hook context you received" --setting-sources project --allowedTools Write --permission-mode acceptEdits`.
  Expected: the "exceeds 150 lines" text appears in the answer **and** in the transcript's `api-request-blob`. If it
  does not, stop; Tasks 2 and 4 are void.
- [ ] **Step 6:** Delete `docs/plans/hook-effectiveness-cleanup.deps.md` once every row in it is resolved.

### Task 11: Smoke test in a real project (word-soda)

Pre-condition: the user approves touching word-soda (memory rule: another repo's changes need their own permission).

- [ ] **Step 1:** In word-soda: `git switch -c chore/hook-effectiveness-cleanup`.
- [ ] **Step 2a (drift check, before copying anything):** list the changed set with
  `git -C <template> diff --name-status improvement...hook-effectiveness-cleanup -- .claude`. For each path,
  `diff <template@improvement version> <word-soda version>`. Two outcomes:
  - identical → safe to overwrite with the branch version;
  - different (word-soda has its own local edits) → **do not overwrite**. Apply only this plan's change to
    word-soda's copy by hand, and list the file in the smoke report.
  `settings.json` is always in the second group: build word-soda's own `settings.json.new` from its current file
  with the same 2 removals, 1 rename and 3 additions. Never copy the template's file over it.
- [ ] **Step 2b:** Copy and delete per Step 2a. Keep word-soda's own `project-features.json`, `state/` and graph
  files. Back up `settings.json` as `settings.json.bak`, have the user swap in the new one, restart the session.
- [ ] **Step 3:** Run each scenario in a live session and tick it:
  - [ ] `tree`-free listing: `ls Assets | grep Game` runs without a block.
  - [ ] **Regression:** a subagent writing a game `.cs` that is **not** in the plan is still blocked by gateguard
    ("declare … in the plan").
  - [ ] **Regression:** after a few edits, `.claude/state/session-edits.txt` lists them, and the next
    `session-restore` / `pre-compact` summary names them.
  - [ ] An edit that adds `_x?.Foo()` produces no null-propagation output.
  - [ ] A MonoBehaviour pushed past 150 lines → the next assistant turn references the warning. Revert it.
  - [ ] Renaming a serialized field (same type) → the warning is visible. Renaming with a type change → silent.
    Revert it.
  - [ ] `async void Foo()` in a service → blocked (exit 2 message seen). Revert it.
  - [ ] Using `DebugCommandRegistryAccessor` in game code → blocked by `check-debug-commands`. Revert it.
  - [ ] Writing a broken `.json` then ending the turn → one Stop block naming the file, no loop. Fix it.
  - [ ] One real `/orchestrate` task. After it ends, `.claude/state/subagent-depth` reads `0` without the 1800 s
    fallback (SubagentStop fired). `guard-gate-cleared` and `guard-pipeline-direct-work` still behave as before.
- [ ] **Step 4:** `python3 .claude/scripts/hook-effectiveness-report.py ~/.claude/projects/-Users-berkterek-Desktop-Github-word-soda`
  on the smoke sessions only (pass the session files). Expected: check-ls-grep / null-propagation / verify-after-write
  are 0; gateguard blocks only on the planned "not in plan" scenario; `context` shows the warn hooks.
- [ ] **Step 5:** All green → merge `hook-effectiveness-cleanup` into `improvement` in the template, commit on the
  word-soda branch, and ask the user about nile.

### Task 12: Re-measure after ~2 weeks of normal use

- [ ] **Step 1:** Run the report on word-soda (and nile, if synced) for the post-merge period.
- [ ] **Step 2:** Decide per visible warn hook (hot-path, LINQ, GetComponent-in-Awake, runtime-instantiate,
  Mono >150, serialization, architecture-doc). The assistant's next turn acts on the warning in < 10 % of cases, or
  > 50 % of sampled warnings are false positives → delete the hook. Consistently true and acted on → promote it to
  block. Otherwise keep it.
- [ ] **Step 3:** Record the before/after table in this file under a "Result" heading and set **Status**.

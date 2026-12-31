# Unity Claude AI Template

A personal Claude Code configuration template for Unity 6 projects. Drop the `.claude/` folder into any Unity project to get automatic code quality enforcement, slash commands, and AI-assisted workflows — all following a consistent architecture.

---

## Table of Contents

- [What This Is](#what-this-is)
- [Quick Start](#quick-start)
- [Configuration File Map](#configuration-file-map)
- [Stack](#stack)
- [Knowledge Graph](#knowledge-graph)
- [Usage Modes](#usage-modes)
- [Adding to an Existing Project](#adding-to-an-existing-project)
- [Building a Game from Scratch](#building-a-game-from-scratch)
- [Hooks — Auto-Enforced on Every Write](#hooks--auto-enforced-on-every-write)
- [Slash Commands](#slash-commands)
- [Agents](#agents)
- [Model Tiers](#model-tiers)
- [Recommended Plugins](#recommended-plugins)
- [Review Modes](#review-modes)
- [Director Gates](#director-gates)
- [Session State](#session-state)
- [Engine Version Reference](#engine-version-reference)
- [Built-In Skills](#built-in-skills)
- [Writing New Skills](#writing-new-skills)
- [Hook Audit Log](#hook-audit-log)
- [Manual Setup](#manual-setup-required-after-setup-project)
- [Architecture in a Nutshell](#architecture-in-a-nutshell)
- [Distribution as a Claude Code Plugin](#distribution-as-a-claude-code-plugin)
- [CI Integration — GitHub Actions](#ci-integration--github-actions)
- [Project-Specific Files](#project-specific-files-not-in-this-template)
- [License](#license)

---

## What This Is

Claude Code reads the `.claude/` folder when it opens a project. This template pre-loads it with:

- **Rules** — architecture, naming, SOLID/OOP, testing, ECS, serialization, and Addressables standards that Claude follows automatically
- **Hooks** — shell scripts that run on every file write, blocking bad patterns before they land
- **Commands** — slash commands for common workflows (`/new-module`, `/setup-project`, `/debug-session`, etc.)
- **Agents** — specialized AI roles (`unity-coder`, `unity-fixer`, `unity-reviewer`, `unity-scout`, `committer`, and more)

---

## Quick Start

### Prerequisites

Install these packages in Unity Package Manager before running `/setup-project`:

| Package | Source | Package ID |
|---------|--------|-----------|
| **VContainer** | OpenUPM or git URL | `jp.hadashikick.vcontainer` |
| **UniTask** | OpenUPM or git URL | `com.cysharp.unitask` |
| **New Input System** | Package Manager | `com.unity.inputsystem` |
| **Newtonsoft Json** | Package Manager | `com.unity.nuget.newtonsoft-json` — `LocalSaveLoadDal` will not compile without it |

The four above are `/setup-project`'s **Gate A** — with any one missing it creates the folder
structure and stops, because the C# it generates would not compile.

| Also in the Required Stack | Source | Package ID |
|---------|--------|-----------|
| **R3** | Git URL | `com.cysharp.r3` — reactive state (`ReactiveProperty`) for values a View renders |

R3 is required by the rules (`rules/event-patterns.md` Card 5) but is **not** a Gate A package:
`/setup-project` generates no R3 code, so gating setup on it would be a gate with nothing behind
it. Install it before writing a View that renders service state.

Optional packages are installed separately — see [Manual Setup](#manual-setup-required-after-setup-project).

### 1. Install into your project

**Option A — bootstrap script (recommended):**

```bash
# From within your Unity project root (must have a .git directory)
bash /path/to/unity-claude-ai-template-repo/install.sh

# Force overwrite an existing .claude/ folder
bash /path/to/unity-claude-ai-template-repo/install.sh --force

# Or install into a specific target
bash /path/to/unity-claude-ai-template-repo/install.sh /path/to/your-project
```

The script copies `.claude/`, `.claudeignore`, and `.claude-plugin/`; makes all hook scripts executable; clears ephemeral session state; and prints a NEXT STEPS block.

**Option B — manual copy:**

```
your-unity-project/
└── .claude/
    ├── CLAUDE.md
    ├── rules/
    ├── hooks/
    ├── commands/
    ├── agents/
    ├── scripts/            ← plan-time validators (run by commands, not hooks)
    ├── path-allowlist.txt  ← declared exceptions to the Scripts/ folder rules
    └── settings.json
```

### 2. Open with Claude Code

```bash
cd your-unity-project
claude
```

### 3. Run setup

```
/setup-project
```

This generates project-specific boilerplate: assembly definition files, base framework classes (`IEventBus`, `EventBus`, `EventBusAccessor`, `AppModules`, `AppScope`, `ConfigCatalog`, `EventBusModule`). If MCP is connected, it also creates scenes, sets up AppScope in the Bootstrap scene, and configures Build Settings — all through the Unity Editor automatically.

**Feature selection:** `/setup-project` asks about Addressables, Testing, and ECS DOTS. Based on your answers it writes `.claude/project-features.json`, skips irrelevant folders and asmdefs, removes disabled hooks from `settings.json`, and adds a `## Project Features` header to `CLAUDE.md`.

**Conflict detection (Step 0):** If `.claude/project-features.json` already exists, setup compares it against the actual project (folder presence, `manifest.json`) and reports any conflicts — useful after a partial or manual cleanup.

> **Package gating:** If VContainer/UniTask/Input System/Newtonsoft Json are missing, setup creates only the folder structure and stops. If NSubstitute DLL is missing (and Testing=yes), test `.asmdef` references and test templates are skipped. Re-run once packages are installed to continue.

---

## Global Claude Configuration (`~/.claude/CLAUDE.md`)

The global `~/.claude/CLAUDE.md` file applies to every Claude Code session across all projects. Use it for personal interaction preferences that are not project-specific.

The template does **not** ship the anti-sycophancy block in `.claude/CLAUDE.md` — it was removed (2026-11-06) because it
duplicated the global file and was paid again by every subagent. Put it in your `~/.claude/CLAUDE.md` once; it then
applies to every project, this one included:

```markdown
## Interaction Style

- Do NOT validate my ideas by default. No "great question", "good idea", "interesting approach" padding.
- If I present two conflicting options, you MUST pick one and justify it. "Both are good" is not an acceptable answer.
- Challenge my assumptions before agreeing. State the weaknesses, risks, and failure cases of any idea I propose — including my own.
- Be direct, not diplomatic. If an approach won't work, say "This won't work because X" instead of "Have you considered...".
- When I'm wrong, correct me. Do not change a correct answer just because I push back.

## What You Do NOT Do

- Do not call a flawed approach "interesting" or "clever".
- Do not agree first and critique later.
- Do not soften technical problems to spare my feelings.
- Do not add filler affirmations ("Sure!", "Absolutely!", "Of course!") at the start of responses.
```

> **Why this matters:** Claude's default behavior includes sycophantic affirmations and agreement-first patterns that reduce usefulness during technical work. These rules suppress that behavior globally. See [GitHub issue #14759](https://github.com/anthropics/claude-code/issues/14759) for background.

---

## Configuration File Map

`CLAUDE.md` is the main entry point Claude Code reads at session start. Everything loaded at launch counts toward
Claude Code's instruction budget (warning above 150k characters) and is re-sent with every message and every
subagent, so launch loading is kept small and everything else loads when it is needed. Measured 2026-10-08: memory
files went from 185.2k to ~60k tokens.

### What loads when

| When | What |
|------|------|
| Launch | `.claude/CLAUDE.md` (an index, no `@`-imports) and the four always-loaded rules: `architecture`, `solid-oop`, `csharp-unity`, `bootstrap-pattern` |
| Every SessionStart (incl. after `/compact`) | `session-restore.sh` injects `docs/rule-index.md` (which path-scoped rule to Read before which decision) and the reference skill list as text. The skill list is `docs/auto-loaded-skills.md` **filtered to installed packages** (see below), also written to `.claude/state/auto-loaded-skills.md` for subagents |
| Every subagent spawn | The same launch memory as the main session — except agents with `omitClaudeMd: true` in their frontmatter (`committer`, `unity-git-master`, `unity-scout`, `debate-*`), which never touch code. Subagents get no SessionStart text, so their Step 0 Reads `.claude/state/auto-loaded-skills.md` (fallback: `docs/auto-loaded-skills.md`) |
| A matching file is Read/Edited | A path-scoped rule (`paths:` frontmatter) — not on a new-file Write, not via MCP, and dropped again by `/compact` |
| A prompt keyword matches | `inject-rule-pointers.sh` names the rule to Read; `enforce-skill-for-keywords.sh` (strict) names the package skill. Neither injects a body, and text inside pasted blocks is ignored |
| On demand | Every other `.claude/docs/*.md` — listed under "Reference" in CLAUDE.md |

`@` imports resolve relative to the importing file's folder: inside `.claude/CLAUDE.md` write `@docs/x.md`. The old
`@.claude/docs/x.md` form silently loaded nothing. `rule-budget.bats` fails if launch loading passes 145k characters
or an import does not resolve.

**Why launch memory is the cost lever (measured 2026-11-06).** Launch memory travels in a subagent's first message
together with its task prompt, so two spawns with different tasks never share it through the prompt cache — every
`coder`/`tester`/`unity-verifier` spawn writes the whole memory again (nile: 355 `coder` spawns, zero cache hits on
it, even 207 that started under 5 minutes after the previous one). Running the work in the main session instead does
not avoid this — a fresh or `/clear`ed session pays the same memory, and a long session re-sends all accumulated
context every turn. So every token cut from CLAUDE.md or the four core rules is saved once per spawn and once per
session. Measured: launch memory is ~26k tokens per spawn (an agent with `omitClaudeMd: true` started at 6.5k vs
32.7k for the same probe without it). Detail: `docs/incidents/token-cost-agent-startup.md`.

**Skill list filter.** A skill line in `auto-loaded-skills.md` is dropped when its package is not installed: UPM ids
are checked in `<unity_project_folder>/Packages/manifest.json`, Asset Store imports by folder (DOTween →
`Assets/Plugins/Demigiant`, Odin → `Assets/Plugins/Sirenix`). The mapping lives in `_skill_package_markers()` in
`session-restore.sh`. Fail-open: no manifest, or a skill with no mapping, keeps the line.

### `.claude/graph/` — Knowledge graph

| File | Purpose |
|------|---------|
| `schema.json` | JSON-Schema (draft-07) for `graph.json` — v1.8.0 |
| `graph.json` (generated) | Living index of the codebase — do not edit by hand. Stores `{"$partition": "..."}` refs for scenes/prefabs |
| `scenes.json` (generated) | Partition file — full `scenes[]` array, written atomically alongside `graph.json` |
| `prefabs.json` (generated) | Partition file — full `prefabs[]` array, written atomically alongside `graph.json` |
| `extractors/asmdef-extractor.sh` | Parses every `*.asmdef` |
| `extractors/csharp-extractor.sh` | Regex extractor — emits `methods[]` + `partial_calls[]` (confidence: INFERRED) |
| `extractors/csharp_extractor.py` | tree-sitter AST extractor — higher accuracy (confidence: EXTRACTED). Optional — see [C# Extractor](#c-extractor-tree-sitter-optional) |
| `extractors/mcp-extractor.md` | MCP scene/prefab extraction skill |
| `graph-builder.py` | Top-level orchestrator + SHA256 cache + call edge merge (Python stdlib, no jq) |
| `graph-traversal.py` | BFS traversal — impact, callers, path, god-nodes, --finalize-calls. Imports `graph_bfs_core` for shared logic |
| `graph_bfs_core.py` | Shared pure BFS module — no file I/O, no CLI. Imported by both `graph-traversal.py` and `graph-mcp-server.py` |
| `graph-mcp-server.py` | stdio MCP server — loads graph partitions into RAM, exposes callers/impact/path/god-nodes/what/where as `mcp__graph_mcp__*` tools. Used when `hybrid_graph: true` |
| `graph-validator.sh` | Architecture invariant checks (R1–R6) |
| `graph_cluster.py` | Community detection — groups related classes into modules. Uses Louvain (`networkx`) when available; falls back to stdlib greedy. Install `pip install networkx` for better results on sparse codebases. |
| `graph_analyze.py` | Surprising connections + enhanced god-nodes (cross-boundary edge analysis) |
| `graph_validate.py` | Two-mode validator. **Default (consistency):** internal graph integrity — orphan events, dangling call edges, missing installer classes (skips `unresolved:true` registrations). No source files read. **`--accuracy` flag:** re-extracts a sample via `csharp_extractor.py` (tree-sitter) and compares against graph — run manually or in CI |
| `graph-viz.py` | `graph.html` generator — resolves `$partition` refs, builds a class/interface/event node model with calls/implements/publish/subscribe/registers edges, emits one HTML file with inline CSS + a vis-network force-directed layout. Offline, no CDN, no build step; references a vendored `vis-network.min.js` (pinned 9.1.6). See [Visualizer](#visualizer-graphhtml) |
| `codex-validator.md` | Codex accuracy spot-check prompt |
| `graph-watch.sh` | Optional fswatch/inotifywait watch loop |

### `.claude/rules/` — Rule files

Four rules load at launch (`architecture`, `solid-oop`, `csharp-unity`, `bootstrap-pattern`). Every other rule is
path-scoped and loads as described in [What loads when](#what-loads-when). Each rule file begins with a `## Cards` section containing WHEN/WRONG/RIGHT/GOTCHA cards — quick-scan summaries of the most important rules. The prose reference follows below the cards. Read the cards first; consult the prose for full context.

| File | Covers |
|------|--------|
| `architecture.md` | VContainer DI, module structure, IEventBus, EventBusAccessor, Provider pattern, InputService, AppScope; **Scripts/ folder rules** (only `Games/`, `Tests/`, `Editors/` at the top level; only `Abstracts/`, `Concretes/`, `Ecs/` under `Games/` — enforced fail-closed, with declared exceptions in `.claude/path-allowlist.txt`); **domain folder convention** (the first folder under `Games/Abstracts\|Concretes/` is a domain — never a layer like `Services/`, never a catch-all like `Core/`; free below it); a short pointer to the `ARCHITECTURE.md` contract |
| `architecture-docs.md` | **`ARCHITECTURE.md` intent contract** — one per `Concretes/<Domain>/` and per `.asmdef`-owning `_Framework/` or allowlisted folder; English, ≤40 lines, four fixed headings, no class names. Path-scoped to `**/ARCHITECTURE.md`, so `/new-module` and `/setup-project` Read it before creating one |
| `csharp-unity.md` | Naming, namespaces, #region, null checks, UniTask, encapsulation; namespace collision rule (`Game.Concretes.<Domain>` vs UnityEngine aliases) |
| `performance.md` | Zero-alloc hot paths, caching, pooling, draw calls, UI canvas; material folder structure (`Arts/Materials/<Domain>/`); mesh folder structure (`Arts/Models/<Domain>/` — Blender exports land here); shader file structure (`_GameFolders/Arts/Shaders/`); URP shader rule (Standard forbidden) |
| `serialization.md` | FormerlySerializedAs, Unity null checks, SerializeReference |
| `logging.md` | Runtime game code logs through `DLog`, never `UnityEngine.Debug` (Editor/test code keeps `Debug`); one tag per domain, **declared in the game's `GameLogTag`, never in the package** — live by default; `Error` is deliberately neither stripped nor tag-filtered; an error path never falls back without logging, and a caught exception is passed as an object, not `.Message` |
| `save-load.md` | `ISaveLoadService`/`ISaveLoadDal` chain (never `PlayerPrefs`/`File` in game code); `*SaveData` = `[Serializable]` **class** with `int Version` (never a struct — the DAL's `object` parameter boxes it); `*SaveData` vs `*Model` split; `SaveKeyHelper` key contract, one key per domain; `HasKey`→`Load`→config-default read path; atomic write (temp file + `File.Replace`); corrupt-save fallback catches `JsonException`, never `Exception` |
| `unity-lifecycle.md` | Editor guards, platform defines, lifecycle order, threading, Time, `.meta` files |
| `unity-async.md` | UniTask, no coroutines, CancellationToken, DontDestroyOnLoad |
| `unity-input.md` | New Input System, InputService (pure C#, pull-based — no tick) + InputHandler (per-prefab), action map switching, `FixedUpdate` latch rule |
| `unity-prefabs.md` | Prefab rules, new GameObject() forbidden, Destroy() rules, BaseCanvas pattern, Prefab Variants (Base+Variant decision table), **prefab DRY — same-parent duplicate siblings must be extracted (Card 5, + layout prerequisite, verified by `.claude/scripts/check-duplicate-siblings.py`)**, folder structure, logic/visual separation |
| `testing.md` | Risk-based TDD gate (thin shells, providers, static installers, visual work, dev-only tooling → NoTest; a guard clause is not a branch; excess tests are findings like missing ones), test type decision tree (EditMode / PlayMode-Programmatic / PlayMode-Scene / ECS / NoTest), one scenario per test (`AssertEx.All` — Unity's NUnit 3.5 has no `Assert.Multiple`; `/setup-project` generates the helper into both test assemblies), NSubstitute on interfaces, AAA pattern, assembly setup |
| `ecs-dots.md` | Authoring/Baker, component naming, ISystem+IJobEntity, ECB, Hybrid linking |
| `addressables.md` | No Resources.Load, async loading, handle lifecycle, address constants |
| `event-patterns.md` | UnityEvent forbidden, IEventBus vs Action vs C# event vs R3 `ReactiveProperty` decision tree (Card 5: a late subscriber gets the current value from R3 and nothing from a C# event) |
| `scene-hierarchy.md` | Standard 6-container scene hierarchy (`[Setup]` → `[Services]` → `[UI]` → `[Environment]` → `[Characters]` → `[VFX]`), classification table, prefab/container rules, MCP placement enforcement (no hand-duplicated siblings) |
| `bootstrap-pattern.md` | Code-first static Module pattern: `[X]Module` static class → `AppModules.cs` → `AppScope`. ConfigCatalog, SceneModules, new module addition flow (one line in AppModules, no Editor asset); scene swaps — AppScope `DontDestroyOnLoad`, every swap `LoadSceneMode.Single` through `ISceneLoader` |
| `solid-oop.md` | MonoBehaviour role boundaries (View/Provider/Controller/Manager only, shell ≤ ~80 lines — the hook warns at 150); **suffix rule: `*View` is Canvas/UI only, `*Controller` is gameplay/character, `*Provider` abstracts Unity API, `*Manager` is a single-domain registry**; SRP one-sentence test (must not contain AND); OCP polymorphism rule; DIP constructor-interface rule |
| `ui-toolkit-runtime.md` | **UI Toolkit is version-gated** — game UI on Unity 6 (6000.0)+, Editor-only below; screen routing table (full-screen menus → UI Toolkit, world-anchored / Animator-driven → UGUI, world-space and custom shaders only at the versions that allow them); tokens-only USS; no `var()` in inline UXML `style=` (clone crash); one shared `PanelSettings` mirroring `BaseCanvas`; `*View` queries in `OnEnable`; transform-only motion and no transition on theme swap (`Allocator.Domain` exhaustion); explicit font fallback chains (the Editor hides missing glyphs); the design system is a pinned UPM package, never copied into `Assets/`; done means looked at, at two widths; **MVVM with R3** (not MVC/MVP, not `binding-path` strings), with a scenario table for when a screen gets a ViewModel and when it talks to its service directly |
| `web-tool-data-contract.md` | **Web authoring tools only** — export schema single-source, enum int map, version field, unit/scale contract, parity fixture lock, importer error-on-missing, tool-side import validation (version + required-field checks before hydrating) |
| `web-tool-architecture.md` | **Web authoring tools only** — zero-build `file://` constraint, single model source of truth, pure-core/DOM-shell split, ~400 line limit, event delegation, idempotent render, runner-less tests, stable row identity (never array index) |
| `web-tool-design-system.md` | **Web authoring tools only** — design tokens, fixed spacing scale, control-type decision table, viewport primacy, unit display, destructive actions undoable-or-confirmed, keyboard access with visible focus, visible unsaved/invalid/empty state, bounded undo history, localStorage draft persistence across reloads |
| `roadmap-milestones.md` | **First Playable discipline** — milestones are a *design* decision born in the GDD; `/roadmap` maps modules onto them and **stops and asks** if the GDD defines none. Exactly one milestone is `← OPEN` (lowest-numbered with an empty verdict); nothing outside it is planned or started without explicit confirmation. A milestone closes **only** on a dated written human verdict — not a green suite, not a count of ✅ Complete modules, not an Editor play session, not a debug trigger. M0 stays small and stubs are legal currency. A milestone may carry an optional **scope budget** in working days — recorded only together with its consequence, which is fixed: budget spent and not closable means the milestone shrinks to stubs, never that the date moves; a bare number is a deadline nothing enforces. Written because a real project produced 87k lines of markdown, 29k of C#, 12 Complete modules and 459/459 green tests with **zero playable runs** — dependency order answers what *can* be built next, never what *should* be |

### `.claude/docs/` — Key reference docs (not loaded at startup)

| File | Purpose |
|------|---------|
| `rule-index.md` | Which path-scoped rule to Read before which decision — injected at every SessionStart |
| `rules-overview.md` | What each rule covers |
| `hooks-blocking.md` | Blocking hooks table |
| `hooks-warning.md` | Warning hooks table |
| `agents-index.md` | Agent roster |
| `skills-index.md` | Skills library index |
| `auto-loaded-skills.md` | Plain list of third-party/plugin/learned/platform skills with descriptions — kept current by `auto-load-skills.sh`, injected at every SessionStart (not an `@`-import) |
| `commands.md` | Commands reference |
| `director-gates.md` | Full gate definitions (SCOPE, ARCHITECTURE, BREAKING, QUALITY, COMMIT) |
| `architecture-summary.md` | Key architecture rules summary |
| `context-management.md` | Review modes, compaction, checkpoint usage |
| `quick-start.md` | Quick start guide |
| `setup-checklist.md` | Manual post-setup steps |
| `model-tiers.md` | Model tier definitions and aliases |
| `knowledge-graph.md` | Knowledge graph query cheatsheet and session-start instructions |
| `orchestrate-rules.md` | NON-NEGOTIABLE /orchestrate execution rules |

### `docs/` — Human-readable project docs

| File | Purpose |
|------|---------|
| `ARCHITECTURE.md` | High-level system architecture diagram and pipeline flow |
| `SETUP.md` | Quick start, adding to existing project, hook audit log, model tiers |
| `ROADMAP.md` | Milestone mapping + module table — status rollup for all modules (`/roadmap` maintains it; **edited in place, never regenerated**, because it holds human verdict lines and hand-written annotations that exist nowhere else) |
| `modules/<n>-<name>/` | Per-module vertical slices: `spec.md`, `design.md`, `tasks.md` (`/plan-module <n>` creates them) |
| `CATCH_UP.md` | Auto-generated codebase guide (created by `/catch-up`, not committed) |
| `archive/WORKFLOW.md` | Archived — old horizontal phase-based pipeline (replaced by modules/ system) |

---

## Knowledge Graph

`.claude/graph/` ships a Graphify-inspired Unity-specific knowledge graph (v1.8.0). When enabled (default in
`/setup-project`), the graph indexes every class, interface, event, installer, scope, asmdef, scene,
prefab, **method**, and **call edge**. Graph-aware commands across planning, implementation,
fix/debug, investigation, migration, and audit/review pipelines run a Step 0 graph preload —
reading this graph instead of scanning files from scratch, and falling back to a file scan only
when the graph is stale (> 24h), empty, or disabled.

**v1.3.0 partition architecture** (unchanged since)**:** `scenes[]` and `prefabs[]` live in sibling files `scenes.json` and `prefabs.json`. `graph.json` stores `{"$partition": "..."}` references — keeping the main artifact slim regardless of scene/prefab count. All three files are generated and committed together.

**Accuracy check on a real project (nile `12bb3911` + a full MCP rebuild, 2026-11-09) — read before trusting the graph:**

- Checked against a raw-source scan written independently of the extractor: 540 class/interface declarations
  vs 539 graph records, VContainer registrations match (the extra source hits are `RegisterCallback` and
  `RegisterBuildCallback`, not service registrations), the two published-but-never-subscribed events are
  genuinely dangling, scope parents match the Inspector values, 40 of 40 sampled call edges name a callee
  present in the caller's file. Module 13 code-map: LOCATION 100%, BEHAVIOUR 63%. All of it is **one project**,
  and the reference is regex, not Unity — it shows the graph reads the source faithfully, not that it matches the
  compiled assemblies. Not verified: method counts and signatures, prefab components against YAML/GUID, any scene
  other than the one loaded, and that a sampled call edge really comes from that method.
- **Bug found and fixed:** `resolve_implementers` keyed interfaces by simple name, so two interfaces sharing a
  name (`Framework.SaveLoadSystems.ISaveLoadService` and a game-side one) silently lost one record and left a
  standing `GRAPH_DISK_MISMATCH` that `--full` could not clear. Both records are kept now, and each same-named
  candidate lists the implementer — a class names its interface by simple name only, so which of the two it
  implements is not resolved. Test: `test_resolve_implementers_same_name.py`.
- **Second check — Unity reflection on the compiled assemblies (same snapshot):** methods 435 of 436 and
  signatures 2468 of 2469 match, 97.7% of sampled call edges fall inside the named method's line range, prefabs
  59 of 63, the three scenes checked match. It also found two defects, **fixed in extraction v8**: interface
  members with no modifier were stored as `private` (C# makes them public — 164 of 166 interface methods wrong),
  and calls to members the project type does not declare — `Instantiate` (engine base), `GetType` /
  `ReferenceEquals` (`object`), `Received` (NSubstitute) and UniTask extension methods — were recorded as
  `internal` edges with `method_match: false`; `nameof(...)` was recorded as a call. These now resolve to a
  member on the type, its project base classes or interfaces, else `callee_kind: external` with no project link.
  Tests: `test_extractor_interface_access_nameof.py`, `test_call_edge_undeclared_members.py`.
- **Known limit — partial classes:** a `partial` class yields one record per declaration (GridManager: lines
  15–120 and 123–313), not one merged record. Merging would break the line range `where` returns, so it stays split.
- BEHAVIOUR stops short of 100% for structural reasons: Unity-invoked methods (`OnEnable`) have no caller in
  code, and property or field reads are not edges.
- **Graphify was measured as a replacement and rejected.** On the same snapshot `graphify extract --code-only`
  built in 7 s but gave no `end_line`, no signature or doc and no VContainer registrations (LOCATION start-line
  only 77.8%, BEHAVIOUR 22.2% by the same rows; the adapter was written here, so read the direction, not the
  figures). Its LLM document pass (`--backend claude-cli`) added 55 nodes from 18 markdown files — concepts with
  no line reference, duplicates of existing code nodes — and extracted nothing from the 12 uxml/uss files.

**graph-nudge hook (T10) and the T11 measurement — read before enabling the graph for planning:**

- `.claude/hooks/graph-nudge.sh` (PreToolUse `Read|Grep|Bash|mcp__graph_mcp__.*`) never blocks. When an agent reads or
  `cat`/`sed -n`/`grep`s a `.cs` under `Assets/(_Framework|_GameFolders/Scripts)` it adds one line pointing at
  `graph-traversal.py what/where`. Budget 5 nudges per agent per session; silent for 30 min after that agent's own
  graph query. State is keyed per `agent_id`, so a main-session query does not silence a subagent. Every decision
  (`nudge`, `stamp`, `quiet-recent-query`, `quiet-budget-spent`) is appended to `.claude/state/graph-nudge.log` —
  PreToolUse output is not in the transcript, so that log is the only proof it fired.
- Toggle: `.claude/project-features.json` `"graph": false` makes it silent; also `DISABLE_HOOK_GRAPH_NUDGE=1`,
  `DISABLE_UNITY_HOOKS=1`, `UNITY_HOOK_PROFILE=minimal`. A hook added to `settings.json` loads only after a full
  Claude Code restart, not `/clear`.
- `.claude/scripts/graph-usage-report.py <project-dir> [since] [nudge-log]` counts, per session and agent, `cat .cs` /
  `sed -n` / `grep` / `Read .cs` / graph calls. Pair it with `pipeline-breakdown.py <project-dir> [since]` for cost.
- **Measured on nile `/plan-module` (opus planner, n=4): graph use rose 0 → 1 → 3 → 6 real queries, shell reading did
  not fall (52 / 57 / 29 / 40 `cat`+`sed -n`+`grep`), and the run cost did not fall (avg 3.0M vs a 3.5M baseline of 23
  runs; module 34 was the dearest at ~4.5M, driven mostly by re-reading the old plan and a five-screen scope, not by
  the graph).** `where` output also told the planner to read `offset=11 limit=197` of a 207-line file. Verdict so
  far: no measured saving; the 40k-character graph context pre-loaded into one planner added load without fewer
  reads. Kill criterion (`docs/PLAN_graph_complete_map.md`): no drop in grep / full-read share → the feature is
  recorded as not useful and removed. One more comparable run (a fresh plan, not a re-plan) decides it.

**v1.8.0 / extraction v7 (v8 adds the two fixes above) — member ranges, docs and symbol lookups (`what` / `where`):**

- Tree-sitter mode gives classes, interfaces, methods, **properties and fields** a `line`/`end_line`
  range; methods carry `signature`; XML `<summary>`/`<remarks>` become a capped `doc` object.
  Registrations (both modes) carry `method`, `chain` and `line`; `RegisterFactory` is recognised.
- `graph-traversal.py what <Symbol>` prints a token-budgeted fact sheet (range, signature, doc,
  registrations, callers, members); `where <Symbol>` prints `file:start-end` plus ranged `Read`
  arguments. Both are also MCP tools. Details: `.claude/commands/knowledge-graph.md`.
- New validator rule `ENTRYPOINT_DOUBLE_INTERFACES`: `RegisterEntryPoint<T>().AsImplementedInterfaces()`,
  which VContainer rejects at scope build.
- Namespace-qualified static calls (`Game.Concretes.Lobby.LobbyModule.InstallMenu()`) now record
  callee `LobbyModule.InstallMenu` instead of `Game.InstallMenu`. The right-most PascalCase segment
  is a syntactic guess (`StaticClass.Instance.M()` becomes `Instance.M`), so these edges are `INFERRED`.
- Also fixed: a promoted `--incremental` run kept `--changed-files` and dropped every other file.
- `graph_coverage.py` + `graph-coverage-run.sh` measure how much of a module's `code-map.md` the graph
  can locate and explain, against another repo, read-only.
- **Measured value — read before building on this.** On nile module 13 the graph locates 100% of
  code-map symbols and explains 63%, and `what` answers in 0.05 s. **No command consumes it yet,**
  and agents almost never query the graph on their own (2 of 763 transcripts). Classifying the
  discovery calls of 8 real `/plan-module` planners: the graph could answer ~11% (where / callers /
  members); ~14% more are prefab/scene/GUID lookups that the MCP prefab extraction would answer
  (it was skipped in that project); the rest are `.md` docs, uxml/uss, `.asset` and rule files the
  graph does not cover. Pushing graph facts into planner prompts was therefore **not** built.
- `schema_version` **1.8.0**, `EXTRACTION_VERSION` **7** (v8 adds the interface-access, `nameof` and call-edge fixes above).

**extraction v6 — the factory-delegate overload no longer records an interface as the concrete type:**

- `Register<TService>(resolver => new Impl(..), lifetime)` puts the **service** type in the generic
  slot, not the concrete one. Both extractors read the generic as concrete, so an interface landed
  in `registrations[].type` and raised `INSTALLER_MISSING_CLASS` against a type that is an
  interface by design and will never appear in `classes[]`. `type` is now the type the lambda
  constructs, with the generic moved to `as`; an opaque body (block body, or `Factory.Create()`)
  yields an unresolved record instead of a false concrete. The discriminator is structural — is
  the first argument a lambda — never the generic's name, because `Register<Foo>(r => new Foo())`
  is the same overload with a concrete generic.
- Two defects surfaced with it. The regex fallback identified an installer by testing the **file
  name** for `Installer` — the name `rules/bootstrap-pattern.md` deliberately abolished in favour
  of `*Module` — so it reported `installers: []` for every project built from this template and
  discarded every registration it had parsed. And making that detection structural exposed the
  fallback's pre-existing name guesses, which the validator did not exempt; `inferred` records are
  now exempt from `INSTALLER_MISSING_CLASS`, with their count printed to stderr so a
  tree-sitter-less build is visible rather than silently approximate.
- `EXTRACTION_VERSION` **6**, `schema_version` unchanged at **1.7.0** — the first version to follow
  the documented default (meaning changed, no field added) rather than the exception.

**v1.7.0 — `.AsImplementedInterfaces()` registrations are findable by interface name:**

- That call names no type, so the extractor stores the literal string `"AsImplementedInterfaces"`
  in `as`. A lookup by interface therefore returned **nothing** for every service registered the
  way `rules/bootstrap-pattern.md` *mandates* — the same failure as the old name-suffix installer
  test, one layer down: the convention the project is required to follow was the one the graph
  could not answer questions about. The builder now expands the placeholder into `as_resolved`
  from the concrete type's own **and inherited** `implements` (a base-chain walk across files,
  which only the global builder pass can do), and `/knowledge-graph registrations <IFoo>` matches it.
- **`as` is not rewritten.** An explicit `.As<IEventBus>()` is a statement of intent; a wildcard
  that happens to cover `IEventBus` is a side effect. Collapsing the two would destroy a real
  distinction and break the single-string contract other consumers rely on.
- **Every expansion is marked.** `as_resolution` is `full` only when a concrete type was named and
  the whole base chain was walkable; otherwise `partial` plus `as_resolution_reason`
  (`type-unresolved`, `class-not-in-graph`, `base-not-in-graph`). A partial list is still emitted —
  it beats the empty one it replaces — and the marker is what stops it reading as exhaustive.
- Expect `IDisposable`/`IInitializable` to match nearly every service. That is correct, not noise:
  the idiom genuinely registers them. A filter hiding VContainer lifecycle interfaces from that
  query would be a lie. `ITickable` is the exception, and for a project reason rather than a graph
  one — this template does not use container-driven ticks, so a `registrations ITickable` answering
  "none" is the correct answer, not a missed extraction.
- Also in this release: `registrationEntry` became a shared schema definition, so **scope**
  registrations are declared at all (`GameScope`'s `RegisterComponent` calls were undeclared), and
  `lifetime`'s description now says the truth — the extractor hardcodes `""` in every branch and
  never reads the `Lifetime` argument, so the field is not the registered lifetime today.
- `schema_version` **1.7.0**, `EXTRACTION_VERSION` **5**.

**v1.6.0 — three fields that were confidently wrong:**

- **`events[].file` now names the declaration site.** It was built purely from
  `classes[].events_published/subscribed`, so it named whichever class published or subscribed
  *first* — never the `IEvent` struct's own file, since events are declared in
  `<Domain>Events.cs` and published from a service. `line` and `namespace` were dropped and
  `confidence` reported the publishing class's value. The extractor had always emitted correct
  declaration records; the builder simply never read them. It does now, and they are
  authoritative.
- **A declared-but-unreferenced event is no longer invisible.** It used to be absent from
  `events[]` entirely, so an event nobody publishes or subscribes to could not be found at all.
  The R2 `EVENT_DANGLING` rule catches "publisher but no subscriber"; the strictly worse
  "neither" case had no detection anywhere.
- **An event known only from a reference says so.** `declaration_unresolved: true` with an
  **empty** `file`, rather than borrowing the referencing class's path — same rule as an
  unresolved scope parent: an unknown announces itself instead of impersonating a fact.
- **Installer detection is structural, not a name suffix.** The old test was
  `name.endswith("Installer") or (name.endswith("Module") and is_static)`, which silently missed
  `AppModules` and `SceneModules` — plural, so neither suffix matches — the two names
  `bootstrap-pattern.md` *mandates*. The project's own required convention was the one shape the
  extractor could not see, in every project built from this template. The test is now "declares an
  `Install*` method taking an `IContainerBuilder`", which is why adding `"Modules"` to the suffix
  list was rejected: it fixes today's two names and falls over on the next `GameModules`.
  An aggregator appears with an empty `registrations[]` — it registers nothing itself, it orders
  the modules that do.
- **The `--full` MCP-cache log stated a false cause.** With a cache written seconds earlier it
  printed `mcp cache stale (0m old)` and told the reader to run `/build-knowledge-graph` — the
  command they had just run. The branch fires for two reasons and now names the one that applied;
  a `--full` run bypasses the cache by design, and the correct sequence is `--full` → MCP
  extraction → `--incremental`.
- `schema_version` **1.6.0**, `EXTRACTION_VERSION` **4** — both, for the same reason as v1.5.0:
  fields were added *and* the same input file now yields a different record.

**v1.5.0 — a scope's parent is resolved from code, and an unresolved one says so:**

- A `LifetimeScope`'s parent reaches VContainer by **two** routes, and the graph now reads both.
  `ParentReference.Create<T>()` in `Awake()` is read by `csharp_extractor.py`; the serialized
  `parentReference.TypeName` on the prefab is read by the MCP extractor. Both end in the same
  runtime call (`GetRuntimeParent()` → `Find(parentReference.Type)`), so neither is "the real one" —
  but **code wins on conflict**, because `Create<T>()` overwrites the whole struct at runtime and a
  differing serialized value is therefore dead config, not a competing answer. `parent_source`
  records which route answered.
- **An unresolved parent is never a bare `null` any more.** It carries
  `parent_unresolved_reason`: `mcp-extraction-absent` (the Inspector route was never read — Unity
  was not connected) or `no-parent-declared` (both routes read, neither named a parent —
  deliberately ambiguous, since it fits a genuine root scope *and* a parent assigned indirectly).
  `/knowledge-graph scope-tree` prints the reason and the route.
- **Why this was not cosmetic:** `scope-tree` used to render a null parent as `(root)`, turning
  "the extractor could not resolve this" into the printed assertion "this scope is a root scope".
  A scope wrongly reported as root looks exactly like the failure a `GameScope.Configure()` guard
  exists to catch — a second container, a second `IEventBus`, publishers and subscribers on
  different buses, and every test still green. The resolution lives in the C# extractor rather than
  the MCP one for the same reason: in the MCP extractor a `--full` build with the Editor closed
  would still emit that bare null.
- `schema_version` moved to **1.5.0** *and* `EXTRACTION_VERSION` to **3** — the exception, not the
  rule (see below): `parent` widened to accept `null`, two fields were added (shape), and the same
  input file now yields a different record (meaning).

**v1.4.0 — extraction semantics versioning and a disk↔graph reconciliation net:**

- `extraction_version` (top-level in `graph.json`, alongside `schema_version`/`generator`) records the
  builder's `EXTRACTION_VERSION` at build time. It answers a different question from `schema_version`:
  the latter tracks the document's *shape*, the former tracks *what the values mean*. On an
  `--incremental` run the builder reads the stored value back and, on a mismatch (or a missing/corrupt
  graph), promotes that one run to `--full` and says why on stderr — then writes the new value, so the
  promotion is self-clearing. This is what stops a semantics change from leaving stale-but-fresh-looking
  records behind in projects nobody remembers to rebuild.
- **`GRAPH_DISK_MISMATCH`** — every build compares the `.cs` files on disk against the files the graph
  actually represents, and warns (stderr, non-fatal, `--quiet`-aware) naming the offenders and
  recommending `--full`. The disk side counts only files that declare a `class` or `interface`
  (comments and string literals are stripped first); the excluded count is printed so it is never
  implicit. Sets are compared, not counts — a count check passes when one file drops and another
  is added, which is the exact failure this net exists to catch.
- **Registration records now name the concrete type.** `RegisterInstance<IFoo>(new Foo())` records
  `type: "Foo"`, `as: "IFoo"` (previously `type: "IFoo"`, and the concrete was lost). `.As<T>()` chains
  are read by both extractors, `as` is always a string, and `/knowledge-graph registrations` resolves
  through either name. **Limit:** `.AsImplementedInterfaces()` stores that literal as a *placeholder* —
  it is not an interface name and will not match one.
- `interface_only` marks the one shape where only a generic interface argument was recoverable
  (`RegisterInstance<IFoo>(opaqueExpr)`); `graph_validate.py` skips `INSTALLER_MISSING_CLASS` on that
  provenance only — never because a name merely looks like an interface.

### Quick commands

| Command | Purpose |
|---------|---------|
| `/build-knowledge-graph [--full\|--incremental]` | Build/refresh the graph |
| `/build-knowledge-graph --validate-with-codex` | Spot-check graph accuracy with Codex |
| `/knowledge-graph summary` | One-screen project overview |
| `/knowledge-graph implementers <I>` | List concrete classes implementing an interface |
| `/knowledge-graph publishers <E>` | List event publishers |
| `/knowledge-graph subscribers <E>` | List event subscribers |
| `/knowledge-graph registrations <T>` | Which installer registers a type |
| `/knowledge-graph scope-tree` | Full VContainer scope hierarchy — with `parent_source` and, when a parent is unresolved, the reason instead of a bare `null` |
| `/knowledge-graph prefab <P>` | Prefab components and variant status |
| `/knowledge-graph violations` | Print architecture errors and warnings |
| `/knowledge-graph diff` | Compare current graph with last backup |
| `/knowledge-graph callers <Class.Method>` | All direct callers of a method |
| `/knowledge-graph impact <ClassName> [--hops N]` | Blast radius — upstream + downstream affected nodes |
| `/knowledge-graph path <A> <B>` | Shortest call-graph path between two nodes |
| `/knowledge-graph god-nodes [--top N]` | Most-connected classes (over-coupling candidates) — shows `community_id` + `severity` after v1.2.0 build |
| `/knowledge-graph communities [--scope S]` | List class community groups detected from call edges |
| `/knowledge-graph surprising [--severity warning\|info]` | Cross-scope/assembly edges that indicate architectural drift |

### Triggers (kept in sync automatically)

- Every Write/Edit → PostToolUse `graph-auto-update.sh` (incremental, background, ~1–2s, serialised — one rebuild at a time)
- Every `git commit` → post-commit hook (incremental rebuild, preserves MCP cache)
- Manual: `/build-knowledge-graph`

### What the extractor captures

| Data | Detail |
|------|--------|
| Classes / interfaces | Name, namespace, file, base types, `implements[]`, `is_mono_behaviour`, `has_static_instance` |
| Methods | Per-class: name, signature, line, accessibility, `is_async`, `is_static`, return type |
| Members, ranges, docs (tree-sitter) | `line`/`end_line` on classes, interfaces, methods, properties and fields; XML `<summary>`/`<remarks>` as a capped `doc` |
| Call edges | `calls[]` — `ClassName.MethodName → callee`, file, line, confidence; resolution fields `callee_class` / `callee_file` / `method_match` / `callee_kind` (`internal` \| `external` \| `unresolved`) set by the builder's global pass |
| Events | Publishers + subscribers via `_eventBus.Publish<T>()` / `.Publish(new T())` and `Subscribe<T>()` |
| VContainer registrations | `Register<T>`, `RegisterInstance`, `RegisterComponent`, `RegisterFactory`, `RegisterEntryPoint` — including `.As<IFoo>()`, `.AsImplementedInterfaces()`, and real `Lifetime` (Singleton/Transient/Scoped); `method`, `chain` and `line` per registration |
| VContainer scopes | `LifetimeScope` subclasses; parent resolved from `[ParentScope(typeof(X))]` in C# code **or** from `LifetimeScope.parentReference` Inspector field via MCP (MCP wins on conflict) |
| Prefabs (MCP) | Component list, variant status, full child GO hierarchy. Optional: scalar Inspector field values (`int`, `float`, `string`, `bool`, `enum`) via `execute_code` + `SerializedObject` — shown by `/knowledge-graph prefab <Name>` |
| Assemblies | Name, file, references, platforms, `allowUnsafeCode` |

### Nested Unity project support

For Unity projects nested under a sub-folder (e.g. `MyGame/Assets/`), set `unity_project_folder` in `.claude/project-features.json` (e.g. `"MyGame"`). The builder, extractors, and watcher all read it and prefix `Assets/` accordingly — never hardcode a project path.

```bash
# Explicit override (takes precedence over config)
bash .claude/graph/extractors/csharp-extractor.sh --root MyGame/Assets
bash .claude/graph/extractors/asmdef-extractor.sh --root MyGame/Assets

# Or set env var for graph-watch
GRAPH_WATCH_ROOT=MyGame/Assets bash .claude/graph/graph-watch.sh
```

With no `--root`/env override, the scan root is resolved from `unity_project_folder` (`"."` → `Assets/`).

### C# Extractor — tree-sitter (optional)

By default the C# extractor uses **regex** (confidence: `INFERRED`). For higher-accuracy AST-based extraction (confidence: `EXTRACTED`), install the tree-sitter Python bindings:

```bash
pip install tree-sitter tree-sitter-c-sharp
```

Once installed, `graph-builder.py` automatically uses `csharp_extractor.py` instead of the regex pipeline — no config change needed. Without it, the build falls back to regex and emits a loud `FALLBACK_EXTRACTOR` warning to both `validation.warnings[]` (in `graph.json`) and stderr — so a degraded build is never silent.

The AST extractor correctly handles:
- `base_list` named child lookup (tree-sitter-c-sharp grammar quirk — field-based lookup returns nothing)
- **Type-inferred event pub/sub** — not just the generic form `Publish<T>()`/`Subscribe<T>()`, but also `Publish(new GoldChangedEvent())` where the event type comes from the argument's `object_creation_expression`. This is walked on the AST per member (fields + method params + method-local `var`), so scoped symbols never leak across methods
- `RegisterInstance<T>`, `RegisterComponent<T>`, `RegisterEntryPoint<T>` VContainer registration variants **plus** type-inferred `RegisterInstance(config)` — the registered type is resolved from the argument identifier against fields and method-local variables
- Null-conditional calls — `_eventBus?.Publish(...)` (via `conditional_access_expression` / `member_binding_expression`)
- **Unresolved registrations are marked, never dropped** — when a registered type can't be resolved (e.g. a mystery local), the entry is emitted as `{"unresolved": true, "confidence": "AMBIGUOUS"}` for human review; consistency validation and the visualizer skip these rather than fabricating a false edge
- `struct_declaration` — `IEvent` structs are added to `events[]`
- VContainer `Installer` / `LifetimeScope` detection for `vcontainer.installers` and `vcontainer.scopes`

> **Known limitation:** a `Publish`/`Subscribe` on an arbitrary receiver (`foo.Publish<X>()`) is detected by method name alone — the extractor does not verify the receiver is an `IEventBus`. This matches the previous regex behaviour (no regression) and is documented in `.claude/docs/knowledge-graph.md`.

> **Recommended** if your project has 50+ classes or complex generics/multi-line declarations. Not required for the graph to function.

### Visualizer (graph.html)

`graph-viz.py` turns `graph.json` into a `graph.html` — inline CSS, an inline JSON data island, and inline glue JS driving a **vis-network** force-directed layout. Offline and build-free (no CDN, no external fonts/images), it opens in any browser — but it is **not** fully self-contained: it references a vendored `vis-network.min.js` (pinned 9.1.6) that must sit in the same directory.

```bash
python3 .claude/graph/graph-viz.py                 # graph.json → graph.html (defaults)
python3 .claude/graph/graph-viz.py --graph path/to/graph.json --out /tmp/graph.html
```

- Nodes: class (MonoBehaviour = blue, plain C# = purple), interface (green square), event (orange)
- Edges: `calls` (grey), `implements` (green), `publish` (orange), `subscribe` (blue dashed), `registers` (purple dotted)
- Interaction: hover for a tooltip (name · type · namespace), drag to reposition, scroll to zoom, drag empty space to pan
- `$partition` refs (`scenes.json` / `prefabs.json`) are resolved recursively; a missing partition **fails fast** rather than rendering a partial graph
- `unresolved:true` registrations are skipped — no fabricated `registers` edge
- Graphs over 800 nodes still render fully, with an on-screen "layout may be dense" note (no silent truncation)

`graph.html` is **generated** and `.gitignore`d — reproducible from `graph.json` via `/build-knowledge-graph --viz`. The vendored `vis-network.min.js` it loads **is** committed; that one file is the only tracked viz artifact.

> This is the one piece taken from [Graphify](https://github.com/Graphify-Labs/graphify) (the force-directed viz idea), rebuilt standalone — our own generator over `graph.json`, rendering with a single vendored, pinned `vis-network.min.js` (no CDN, no build step). Graphify itself was evaluated and **not** adopted as a backend — the fragile layer is the Unity-semantic detection, which is inherently ours to maintain.

### Hybrid MCP backend (optional, off by default)

`hybrid_graph` in `project-features.json` (default `false`) routes the four call-graph queries (`callers`, `impact`, `path`, `god-nodes`) through a custom in-process MCP server (`graph-mcp-server.py`) backed by a shared BFS core (`graph_bfs_core.py`). The eleven Unity-semantic queries (`summary`, `implementers`, `publishers`, etc.) are unaffected — they stay on `jq`.

When `hybrid_graph` is `false` (default), behaviour is **byte-for-byte identical to today** — no stderr output, no pip probe, no MCP dependency.

**To enable:** Run `/setup-project` with `graph=true` — Step 5.6 handles everything automatically:

1. Checks if the `mcp` Python package is importable; installs it if not.
2. Registers `graph-mcp-server.py` in `.mcp.json` at the repo root. That file is **committed**, not gitignored — both entries use a repo-relative path and a bare `python3`, exactly like every hook script here, so it is portable across clones. Keeping it untracked is what made every clone re-hit the session-freeze problem below.
3. Writes `hybrid_graph: true` to `.claude/project-features.json`.
4. Restart Claude Code. If `mcp__graph_mcp__*` tools appear in the session, the server is running.

**Manual enable (if not using `/setup-project`):**
```bash
pip install mcp                   # or: pipx install mcp
claude mcp add --scope project graph-mcp python3 "$(pwd)/.claude/graph/graph-mcp-server.py"
# then set "hybrid_graph": true in .claude/project-features.json
```

**Fallback:** If the MCP server is unavailable while `hybrid_graph` is `true`, call-graph queries automatically fall back to `graph-traversal.py` and emit a warning on stderr.

> **Recommendation:** Leave this off until you have verified that the graph works correctly in your project with the default backend. The hybrid backend produces identical results — the benefit is reduced subprocess overhead on large projects.

### Regression test harness

`.claude/graph/test/verify-graphify.sh` runs a self-contained test suite against the graph pipeline — no Unity Editor required.

```bash
bash .claude/graph/test/verify-graphify.sh
# Expected: 63 PASS, 1 KNOWN_FAIL, 0 FAIL (template mode — C#-dependent tests skip until source files exist)
```

Tests cover: scan-root parity with the builder, builder flags (`--full`, `--incremental`, `--skip-mcp`, `--output`, `--quiet`), all six validator rules (R1–R6) plus `ENTRYPOINT_DOUBLE_INTERFACES`, member ranges / docs / registration method and chain, `what` / `where`, code-map coverage, namespace-qualified call resolution, pivot integrity, MCP prefab merge, `/knowledge-graph` subcommands, call-edge resolution, PostToolUse and post-commit triggers, v1.2.0 modules (cluster/analyze/validate/csharp_extractor), incremental purge, `graph-viz.py`, registration semantics, the validator's `interface_only` guard, disk/graph reconciliation, and `extraction_version` staleness promotion. Sandbox backup/restore ensures the live `graph.json` is never corrupted by a test run.

**A `KNOWN_FAIL` in template mode is expected, not a regression.** The count above is what an empty template produces: checks that need real C# under the builder's scan roots (disk/graph reconciliation, the T10b incremental-purge group) cannot run until a project has source files, so they report `KNOWN_FAIL` or `SKIP` rather than silently passing. Re-run the harness once the project has code — the same checks then run for real, and `PASS` there is the number that means something.

### Confidence levels

`EXTRACTED` (tree-sitter AST), `INFERRED` (regex-mode or call-graph guess), `AMBIGUOUS` (needs human review).

---

## Stack

### Required

| Package | Role |
|---------|------|
| **`com.berkterek.framework`** | This template's own framework — `IEventBus`, `DLog`, the SaveLoad chain, and the SerializedOps Editor applier. A UPM package pulled from `packages/framework/` in this repo, installed by `/setup-project` Step 2b (see **The framework is a package** below) |
| **VContainer** | Dependency injection |
| **UniTask** | Async/await (replaces coroutines) |
| **New Input System** | Input handling |
| **Newtonsoft Json** | Save/load serialization and the SerializedOps manifest parser. Declared as a dependency of the framework package, so resolving that pulls it in |

### Optional (selected during `/setup-project`)

| Package | Role | When disabled |
|---------|------|---------------|
| **Addressables** | Runtime asset loading | Addressables rules and skills are skipped |
| **NSubstitute** | Test mocking (manual DLL install) | Test folders, asmdefs, and test hooks are skipped |
| **Unity ECS DOTS** | Data-oriented systems | ECS folder, asmdef, and ECS hooks are skipped |

`/setup-project` asks about each optional feature upfront and writes `.claude/project-features.json`. Hooks and commands automatically skip disabled features — no false warnings, no irrelevant rules.

### UI Toolkit for game UI — Unity 6 and newer only

> **UI Toolkit can be used for game UI on Unity 6 (6000.0) and newer. On anything older than Unity 6
> it is used for Editor tools only**, and all runtime UI is UGUI. The version is read from
> `ProjectSettings/ProjectVersion.txt`, never assumed.

Even on Unity 6 it is not a blanket switch. Full-screen menus, settings, shop, popups and list
screens go to UI Toolkit; world-anchored UI (health bars, nameplates) and anything driven by
Animator/Timeline stay UGUI; world-space and custom-shader UI Toolkit are allowed only from the
versions that support them (shaders 6000.3+, world-space 6000.5+ in this template). The routing table,
the twelve cards (several of them field-measured traps) and the folder layout are in `.claude/rules/ui-toolkit-runtime.md`.

For components, the recommended starting point is the MIT
[unity-ui-toolkit-design-system](https://github.com/sinanata/unity-ui-toolkit-design-system)
(`com.sinanata.designsystem`: tokens, 42 components, 120 icons, a one-class mobile layout),
installed as a **pinned** UPM git dependency — never copied into `Assets/`, for the same reason the
framework is a package (below). It is optional and not wired into `/setup-project`.

**Architecture, in one table:**

| Concern | Decision | Where |
|---|---|---|
| Opening screens and popups | `IScreenService` (`ShowAsync<T>`, `BackAsync`, `ShowPopupAsync<TPopup, TResult>`); every screen inherits `ScreenView`; one `UIDocument` per screen, inactive until shown | `ui-toolkit-runtime.md` Card 13 |
| Fade / slide / pop animations | USS transitions from one `Motion.uss`; C# only flips a class and awaits `UssTransition`; count-up and loops use the project's tween library | Card 14 |
| Button press / hover / focus / disabled feedback | `.btn` + `:active` / `:hover` / `:focus` / `:disabled` pseudo-classes in `Motion.uss` — no C#; on touch only `:active` fires | Card 14, skill → "1b. Buttons" |
| Look of a screen before it is built | An approved HTML/CSS mockup saved at `docs/ui/mockups/<Screen>.html` (+ one PNG of the whole sheet), drawn on Fable (the `ui-mockup-designer` agent, or the session itself when it is on Fable) and constrained to what USS can do; the look of game screens follows the skill's `game-ui-playbook.md`; the builder reads it, Play mode is compared to it at two widths. Not hook-enforced | "Design Workflow" → Mockup → Approval → Build |
| When a screen gets a ViewModel | Only when it has state of its own (tabs, draft/apply, formatting, two services) — MVVM with R3, never on a buttons-only screen | Card 11 |
| Play button → Game scene, selected level | An interface call to `ISceneService.LoadAsync`, never an event; cross-scene data in an app-scope service | `bootstrap-pattern.md` Card 7 |

Full working code: `.claude/skills/systems/ui-toolkit/SKILL.md` → "Screens, Popups and Motion".

> **Status (2026-09-30): ready to start, with one blocker.** `/setup-project` does not reference R3 in
> the generated assemblies, so the first screen with a ViewModel — and its EditMode test — will not
> compile until the Games asmdef references R3 and the NSubstitute test asmdefs list `R3.dll`.
> Known, non-blocking gaps: four transition behaviours marked "not yet measured" in Card 14, to be
> verified in the first adopting project; no list-screen (shop/inventory) pattern yet; and an existing
> HUD's animations have to be mapped to USS or C# tweens by hand.

### Optional external tooling (not a Unity package)

| Tool | Role | Wiring |
|------|------|--------|
| **Blender 5.1+** with the built-in `MCP` add-on (Blender Lab) | Authoring and exporting 3D assets from Claude Code | The add-on is **not** an MCP server — it is a raw TCP socket on `localhost:9876`. `.claude/scripts/blender-mcp-bridge.py` is the stdio MCP server that fronts it. Already registered in the committed `.mcp.json` — nothing to run. If you also added it at user scope on this machine, remove that one (`claude mcp remove blender`) so the bridge is not started twice against the same port. |

Not selected by `/setup-project` and not part of `project-features.json` — it needs no Unity
package and affects no rule, so nothing has to be skipped when it is absent. Full contract,
setup and the measured export flags: `.claude/skills/third-party/blender-mcp/SKILL.md`.
Do **not** wire `uvx blender-mcp` here — that is the bridge for a different third-party add-on
that binds the same port and speaks a different protocol.

### The framework is a package, not generated files (NON-NEGOTIABLE)

`_Framework/` used to be emitted into `Assets/` by `/setup-project`, one copy per project.
It is now a UPM package living at `packages/framework/` in this repository, and a project
consumes it with one line in `Packages/manifest.json`:

```json
"com.berkterek.framework": "https://github.com/berkterek/unity-claude-ai-template-repo.git?path=/packages/framework#framework/v0.4.0"
```

It carries `FrameworkEvents`, `FrameworkLogging`, `FrameworkSaveLoadSystems`, the dev-only
`FrameworkDebugCommands` (plus its optional SRDebugger adapter) and the Editor-only
`FrameworkEditor`, each with its own `.asmdef`, plus `SERIALIZED_OPS_MANIFEST.md`, the input
contract for the applier.

A game extends the package from its own code, never by editing it: its own `IEvent` structs, its
own `ISaveLoadDal`, its own debug command containers, and — from `0.4.0` — its own log tags:

```csharp
// _GameFolders/Scripts/Games/Concretes/Infrastructure/GameLogTag.cs
public static class GameLogTag
{
    public static readonly LogTag Puzzle = new("Puzzle");
}

DLog.Log(GameLogTag.Puzzle, "hive docked");
```

`FrameworkSaveLoadSystems` ships two `ISaveLoadDal` backends: `LocalSaveLoadDal` (file system, atomic write) and `PlayerPrefsSaveLoadDal` (one PlayerPrefs string per key; no atomic swap, so it flushes on every save). Both share the corrupt-save contract — log, return `default`. The package is at `0.4.0` in `package.json`.

**Why it changed, measured rather than argued.** For a while both channels existed: generated
blocks inside `setup-project.md` and a hand-exported `Framework.unitypackage`. They were
compared file by file in September 2026 and **ten of twelve files differed**, in both
directions — one side had the atomic-write save path, the other had the Editor applier, one
carried four log tags belonging to a single game, and an assembly definition had been named
`FramworkLogging` for months. Nothing could have caught any of it: a `.unitypackage` is a
gzipped tar, so no content hook, no asmdef validator and no compile probe can read inside one.

Three rules follow, and all three are the point:

- **Pin a tag, never a branch.** `#framework/v0.4.0` is reproducible; a bare branch name means
  the framework changes under a project whenever this repo moves.
- **Never vendor it into `Assets/`.** A copy under `Assets/` stops receiving fixes and nothing
  reports that it has stopped — which is the failure above, reconstructed by hand. A
  project-specific change belongs in game code; a change every project needs goes into the
  package with a new tag.
- **Edit it here.** `packages/framework/` is plain `.cs` on disk, so this repo's own tooling
  can see it: `.claude/tests/setup-compile-probe/` compiles it against the generated game code
  via a `file:` reference, which is why the probe must be re-run after any change under
  `packages/framework/`.

`_Framework/Installers/IInstaller.cs` is the one file still generated into `Assets/`. It owns
no `.asmdef`, and package code without one is never compiled.

### MCP servers are frozen at session start (NON-NEGOTIABLE)

A session's tool list is fixed when the session opens. A server added **mid-session** with
`claude mcp add` starts fine and answers fine — and its `mcp__<server>__*` tools are still absent
from that session, because the list was already built. Nothing in the transcript says so; the
tools are simply not there. This is a harness property, not a Blender or Unity one, and it
applies to every server equally.

Two consequences, both load-bearing:

- **The fix is `.mcp.json`, not a restart.** A restart rescues one session; a committed
  `.mcp.json` means no session ever starts without the server. That is why the file is tracked.
- **Never reach past a missing bridge to its transport.** With `mcp__blender__*` absent it is
  trivially possible to talk to `localhost:9876` over Bash and call `bpy.ops.export_scene.fbx`
  by hand — and that skips the bridge's pre-flight checks (missing UV layer, wrong unit scale,
  non-uniform scale) in one move. Those three fail *silently* in Unity, and no content hook can
  catch them because a `.fbx` is binary. The bridge's pre-flight is the only detector. Restart
  the session instead.

### Unity stays on MCP — not a CLI wrapper

CLI wrappers such as [CLI-Anything](https://github.com/HKUDS/CLI-Anything) were evaluated on
2026-12-08 and rejected, on measurement rather than taste. There is no Unity harness, and a
generated one either runs batchmode (cannot open a project the Editor has open; a full Editor
start per command) or bridges the live Editor, which is MCP again with an extra layer.
`.claude/scripts/run-profile.py` on three downstream projects: Unity takes 30–40 % of subagent
time, almost all of it the Editor running tests (`get_test_job`, avg 27 s) and recompiling
(`refresh_unity`, avg 11.5 s) — work no transport shortens. The speed lever is test time
(PlayMode → EditMode where a test allows it). Full numbers: `docs/incidents/mcp-and-framework.md`.

`run-profile.py` counted parallel tool calls once per call until 2026-12-08 (1,295 of 1,987
word-soda subagent transcripts summed to more time than they lasted). Tool-bucket ratios taken
from it before that date are void; `module-metrics.py` was not affected.

---

## Usage Modes

| Mode | When to use |
|------|-------------|
| **New project** | Run `/setup-project` to generate the full folder structure, assembly definitions, and base classes from scratch |
| **Existing project** | Copy `.claude/` only — hooks and commands work immediately. Migrate code gradually, module by module |

---

## Adding to an Existing Project

You do **not** need to start from scratch. The `.claude/` folder is self-contained and can be dropped into any existing Unity project.

### `.claudeignore`

Copy `.claudeignore` from this repo to your project root alongside `.gitignore`. It tells Claude Code to skip Unity build artifacts, IDE temp files, and large binary assets — preventing them from being read into context and wasting tokens.

```bash
cp .claudeignore /path/to/your/project/.claudeignore
```

Key exclusions: `Library/`, `Temp/`, `Logs/`, `Build/`, `*.fbx`, `*.psd`, `*.wav`, `*.mp4`, `.claude/state/*.jsonl`.

### What works immediately (zero migration needed)

- All slash commands (`/debug-session`, `/review-code`, `/performance-audit`, etc.)
- All warning hooks — they log issues but never block writes
- Rules — Claude follows the architecture standards when writing new code

### What will block existing code

The blocking hooks enforce patterns that legacy code likely violates. Before adding this template to an existing project, decide how to handle each:

| Hook | What it blocks | Migration path |
|------|---------------|----------------|
| `check-vcontainer-singleton` | Static singletons | Migrate to VContainer registration — or temporarily disable the hook |
| `check-input-system` | `Input.GetKey` / `Input.GetAxis` | Replace with New Input System + a pure C# `InputService` |
| `check-unity-event` | `UnityEvent`, `UnityEvent<T>`, `using UnityEngine.Events` | Use `IEventBus`, `Action`/`Func`, or C# `event` keyword |
| `check-time-scale` | `Time.timeScale =` assignment | Use IEventBus + PauseService pattern |
| `check-no-monobehaviour-in-services` | `class FooService : MonoBehaviour/ScriptableObject` in `_Framework/` / `Games/Abstracts/` / `Games/Concretes/` | Make it a Provider, View, Controller, or Manager instead (needs an own `[SerializeField]` or a Unity lifecycle callback) — `using UnityEngine` for math value types (`Mathf`/`Vector3`/`Quaternion`/`Color`...) and `Debug` logging is allowed; only real engine/scene/input/time API (`SceneManager`/`Transform`/`AudioSource`/`Physics`/`Input`/`Time`) is blocked |
| `guard-editor-runtime` | Unguarded `UnityEditor` in runtime code | Wrap with `#if UNITY_EDITOR` |
| `check-domain-folder-structure` | Any write into a layer-named or catch-all first folder under `Games/Abstracts\|Concretes/` — e.g. an existing `Concretes/Core/`, `Concretes/Services/`, `Concretes/Managers/` — **and, since the rule is fail-closed, any write into a top-level folder outside `Games\|Tests\|Editors` (e.g. a legacy `Scripts/Config/`)** | **This is the hook legacy projects hit hardest**: if the folder already exists, *every* write into it is blocked, including edits to untouched files. Either split the folder into real domains (`Core/` → `Players/`, `Enemies/`, `Infrastructure/`…) before migrating, or set `DISABLE_HOOK_CHECK_DOMAIN_FOLDER_STRUCTURE=1` until you do. Note `Common/`, `Shared/`, `Utils/`, `Helpers/`, `Misc/` are deliberately **not** blocked |
| `check-architecture-doc` | Nothing at first — a domain with no `ARCHITECTURE.md` only warns. It blocks once a doc exists but is malformed | Write the doc when you next touch the domain, or accept the warning. To silence it project-wide: `DISABLE_HOOK_CHECK_ARCHITECTURE_DOC=1` |

### Recommended migration approach

1. **Copy `.claude/` into your project** — commands and warnings are active immediately
2. **Temporarily disable blocking hooks** you're not ready for: comment out the relevant `[[hooks]]` entry in `.claude/settings.json`
3. **Run `/check-portability` on existing modules** to see what needs to change
4. **Migrate module by module** — new code follows the template, legacy code migrates on touch
5. **Re-enable hooks** as each area of the codebase is migrated

> **Note:** If VContainer, UniTask, or the New Input System are not yet installed, add them via Package Manager before enabling the hooks that depend on them.

---

## Building a Game from Scratch

### Phase 1 — Idea & Design

| Command | How it runs | What it does |
|---------|------------|-------------|
| `/game-idea` | Manual — single step | Refines a raw idea into a GDD — surfaces assumptions, defines scope, creates a "Not Doing" list, and defines **Milestones** (mandatory Category 6: *"what do we need to SEE on screen?"* → M0 First Playable + smoke-test checklist + per-milestone evidence environment and what it cannot show + stub policy + an optional scope budget with its consequence + a dated ordering rationale) |
| `/architect` | Manual — single step | Converts the GDD into a TDD — `unity-critic` adversarially challenges the design before you review. Adds **§14 Milestone Acceptance**: the stub table (`system` / `accepted stub` / `real module that replaces it`) that `/plan-module` later reads as its scope ceiling, plus the four things that do **not** close a milestone |
| `/grill-me [plan or file]` | Manual — single step | Stress-tests a plan or decision — one pointed question at a time, recommends an answer, ends with a Decision Record. Auto-delegates to Opus (heavy tier) regardless of current session model. **Next:** if the plan changed, run `/update-plan` to reflect the decisions; skip if the plan was only confirmed. |
| `/debate <idea \| plan-file \| thesis>` | Manual — single step | Adversarial stress-test — 3 Opus agents (`debate-proposer` steelmans → `debate-critic` refutes → `debate-moderator` triages) return a rule-grounded verdict: **REFUTED / CONFIRMED / ESCALATE**. Single pass, no rebuttal loop. GROUNDED (plan/real code) or UNGROUNDED (bare idea, flagged). Read-only — prints the verdict, writes nothing. Unattended, unlike `/grill-me`. **Next:** `/grill-me` on the ESCALATE items, or `/create-plan`. |

### Phase 2 — Planning

| Command | How it runs | What it does |
|---------|------------|-------------|
| `/roadmap` | Manual — single step | Reads GDD + TDD + existing `docs/modules/` → maintains `docs/ROADMAP.md`: milestone mapping, module table, gap analysis. **Milestone-gated** — stops and asks if the GDD defines no milestones, and priority follows the open milestone rather than the bare dependency graph. **Edits the file in place, never regenerates it**: verdict lines, the `← OPEN` marker and hand-written row annotations are preserved (a verdict has no other home, so overwriting one silently reopens a closed milestone). Run once after TDD is approved, and again whenever the milestone mapping goes stale. |
| `/plan-module <n>` | Manual — single step | Just-in-time planner for a single module. ARCHITECTURE_GATE fires before spawning agents. Produces `docs/modules/<n>-<name>/spec.md`, `design.md`, and `tasks.md`. Scopes the plan to the module's **stub ceiling** — the inline `NN (minimal — …)` qualifier in the ROADMAP milestone entry plus TDD §14's stub row, both read *before* the module's full system section — and warns (never blocks) if the module sits outside the open milestone. Run immediately before you orchestrate that module. **Dependency gate:** a module whose `Depends on` entries are not all `✅ Complete` is not planned — it prints `⛔ BLOCKED` and only an explicit `go` overrides. **With no argument** it lists the modules plannable right now (no plan folder, not Frozen, dependencies Complete) and stops — each of those can be planned in its own terminal. |
| `/dry-run` | Manual — single step | *(optional)* Preview pending tasks in a `tasks.md` without executing |
| `/plan-summary <file>` | Manual — single step | *(optional)* Reads a plan file and produces a 3-section human-readable summary — what we're doing, how, and what you'll see at the end. |

### Phase 3 — Project Setup

| Command | How it runs | What it does |
|---------|------------|-------------|
| `/setup-project` | Manual — single step | Detects existing state → asks feature questions → generates folder structure, `.asmdef` files, and base framework classes |

### Phase 4 — Implementation

| Command | How it runs | What it does |
|---------|------------|-------------|
| `/orchestrate docs/modules/<n>/tasks.md` | Manual to start. **Within each task:** tester → coder → verifier → reviewer → committer run **automatically**. The per-task verifier runs the full EditMode suite but only the task's own PlayMode test classes; the full PlayMode suite runs once per checkpoint (Ralph, never skipped). **Checkpoint lines** pause for `Proceed?`. | Executes a module's `tasks.md` end-to-end; marks `- [ ]` → `- [x]`, then on completion updates the module's own `> Status:` header **and** the `ROADMAP.md` row — both are mirrors of the checkboxes, and a ROADMAP-only update is silently reverted by the next `/roadmap`. Its SCOPE_GATE prints the module's milestone and the open one, since that gate is the milestone rule's only enforcement point |
| `/continue docs/modules/<n>/tasks.md` | Manual — resumes interrupted orchestrate | Resumes an interrupted orchestration run from the EVENTS.jsonl journal |

### Phase 5 — Quality

| Command | How it runs | What it does |
|---------|------------|-------------|
| `/qa` | Manual to start. Inside: **ralph → silent-failure-hunt → validate → test-excess audit** run **automatically** | Full quality pipeline — preferred entry point for Phase 5 |
| `/validate` | Manual — single step | Verifies exit criteria for a completed phase |
| `/review-code` | Manual — single step | Deep review of specific files via `unity-reviewer` |
| `/silent-failure-hunt` | Manual — single step | Audits for swallowed exceptions, async void, event leaks |
| `/performance-audit` | Manual — single step | Hot path allocation and draw call audit |
| `/ralph` | Manual to start. Inside: compile + test → fix loop (max 10 iterations) run **automatically** | Relentless verify-fix loop — refuses to stop until the project is clean |
| `/graphics-setup <mobile\|pc>` | Manual to start. Pauses for approval before creating assets | Tune or recreate URP quality tiers after gameplay is stable |
| `/audio-clip-setup [path]` | Manual to start. Pauses for commit confirmation at the end | Audit and fix AudioClip import settings before a build |

### Phase 6 — Documentation & Learning

| Command | How it runs | What it does |
|---------|------------|-------------|
| `/learn` | Manual — single step | Extracts project-specific patterns into `.claude/skills/learned/` and updates `skills-index.md` |
| `/catch-up` | Manual — single step | Generates a human-readable codebase guide at `docs/CATCH_UP.md` |
| `/adr <decision>` | Manual — single step | Records an Architecture Decision Record to `docs/decisions/` |
| `/create-changelog` | Manual — single step | Creates or updates `CHANGELOG.md` |
| `/update-claude-md` | Manual — single step | Syncs CLAUDE.md tables with actual project state (hooks, rules, commands, agents) |
| `/smart-commit` | Manual to start. Inside: analyze → group → commit run **automatically** | Groups dirty working tree into logical commits |
| `/smart-commit-selected` | Manual to start. Inside: analyze → plan groups → **multiSelect checklist** → commit selected only | Commit only chosen groups from dirty working tree |

### Full Flow

Every command is **manually triggered** — there is no automatic chaining between phases.

```
/game-idea → /architect → /roadmap → /setup-project
                                           ↓
                              /plan-module 1 → /orchestrate docs/modules/1-*/tasks.md
                              /plan-module 2 → /orchestrate docs/modules/2-*/tasks.md
                                          …
                              /plan-module N → /orchestrate docs/modules/N-*/tasks.md
                                           ↓
                                /qa → /review-code → /performance-audit
                                           ↓
                                  /learn → /smart-commit
```

The module loop is **milestone-ordered, not dependency-ordered.** `/roadmap` maps every
module to a milestone and marks exactly one `← OPEN`; you plan and orchestrate that
milestone's modules first, and a polish or decor module does not jump ahead of a
loop-closing one. The milestone then closes on a **human verdict** — you play the M0 smoke
checklist on the target device and write one dated line in `docs/ROADMAP.md`. A green test
suite does not close it. See `.claude/rules/roadmap-milestones.md`.

#### When to run `/qa`

Run `/qa` after any implementation work outside of `/orchestrate` — e.g. after `/implement`, `/fix`, or any multi-file change. It is your pre-commit quality gate.

Skip `/qa` if you're inside an active `/orchestrate` run — the phase gate already covers it.

### Incremental Development (existing project or single feature)

| Command | How it runs | When to use |
|---------|------------|-------------|
| `/implement` | Manual to start. Inside: flag detection (`--heavy`/`--lite`) → complexity score → test-type-router → [tester if not NoTest] → coder (sonnet; opus if `--heavy`, haiku if `--lite`) → verifier → reviewer → silent failure audit → committer run **automatically** | Implement a feature or task with full TDD pipeline |
| `/fix` | Manual to start. Inside: flag detection (`--heavy`/`--lite`) → unity-fixer + unity-scout → test-type-router → [tester (regression) if not NoTest] → coder (sonnet; opus if `--heavy`, haiku if `--lite`) → verifier → reviewer → silent failure audit → committer run **automatically** | Bug fix when stack trace clearly points to root cause |
| `/fix-deep` | Manual to start. Inside: log intake → hypothesis → debug injection → evidence gate → fix (only if proven) → committer run **automatically**. **Refuses to fix if root cause is unproven** | Logic bugs, intermittent issues, or any uncertain root cause |
| `/fix-codex` | Manual to start. Inside: **Codex Analysis** (fresh eyes) → **Human Gate** → **Codex Implementation** → **Claude Review** → loop back to Codex if NEEDS REVISION (max 2x) → committer | Legacy/large codebase (2000+ line files) or stuck 30+ min — Codex analyzes and implements, Claude reviews |
| `/new-module` | Manual — single step | Scaffold a 5-file module (Interface, Service, Config, Installer, Events) |

> **`/implement` flags:** Use `--lite` (haiku tier) for trivial single-file changes where speed matters. Use `--heavy` (opus tier) for unusually complex tasks. Default is sonnet tier. `/implement` and `/fix` auto-suggest the right flag from the complexity score — `--lite` on Simple (< 0.3), `--heavy` on Complex (≥ 0.7); the suggestion is non-blocking and you choose whether to re-run with it.

> **`/fix` vs `/fix-deep` vs `/fix-codex`:** Use `/fix` when the stack trace points to root cause (add `--lite` for obvious one-liners). Use `/fix-deep` for logic bugs or intermittent issues. Use `/fix-codex` for legacy/large codebases or when stuck 30+ minutes — Codex analyzes and implements with fresh eyes, Claude reviews the result.

---

## Hooks — Auto-Enforced on Every Write

Hooks run silently in the background every time Claude writes or edits a C# file.

### Hook Profiles

Control which hooks are active via `UNITY_HOOK_PROFILE`:

| Profile | What runs | When to use |
|---------|-----------|-------------|
| `minimal` | Only the critical safety hooks (`block-git-push`, `check-write-via-bash`, `block-scene-edit`, `block-projectsettings`, `check-config-protection`, `guard-critical-files`) | Prototypes, game jams, legacy migration |
| `standard` | All hooks except strict-only enforcement hooks (default) | Regular development |
| `strict` | All hooks, including heavy enforcement (gate guards, skill enforcer, codex review order) | Team projects, CI, shared repos |

```bash
# Set for one session
UNITY_HOOK_PROFILE=minimal claude

# Disable all hooks entirely (kill switch)
DISABLE_UNITY_HOOKS=1 claude

# Downgrade a single blocking hook to warn mode
UNITY_HOOK_MODE=warn claude

# Disable one specific hook
DISABLE_HOOK_CHECK_PURE_CSHARP=1 claude
```

Full profile documentation: `.claude/docs/hook-profiles.md`

### Self-Tests — several layers, each measuring a different thing

Do not read a green run in one layer as evidence about another. Measured 2026-08-21: two
edits to the reviewer criteria passed all 417 hook tests, every cited line number and a
symmetric gate inventory while making the reviewer measurably worse. Hook tests cannot see a
prompt; that is not a gap in them, it is the boundary of what they measure.

| Layer | Where | Measures | Deterministic? |
|---|---|---|---|
| Hook behaviour | `.claude/hooks/tests/` | a hook's exit code for a given input | **Yes** — same input, same result |
| Reviewer prompts | `.claude/tests/reviewer-fixtures/` | which criteria fire against planted defects, and whether a `GAP` verdict has a real violation behind it | No — LLM output varies |
| Pipeline sequencing | `.claude/tests/pipeline-dry-run/` | gate order, and whether a pipeline creates its state file at the right step and removes it at the end | No — LLM output varies |
| Rule loading | `.claude/tests/rule-awareness-probe/` | which rules a fresh session actually plans by | No — LLM output varies |
| Generated project compile | `.claude/tests/setup-compile-probe/` | the framework package and generated asmdefs compile against game code | **Yes** — real Unity compile |
| Hook pipe safety | `.claude/tests/hook-sigpipe-probe/` | a hook under `pipefail` still judges a file larger than the pipe buffer (~64KB) correctly; no `echo "$VAR" \| grep -q` left in hooks | **Yes** — no model in the loop |
| Binary asset contract | `.claude/tests/blender-fbx-probe/` | an exported `.fbx` after a real Unity import — world size, root scale, root euler, mesh/material/bone counts | **Yes** — real Blender + `Unity -batchmode`, no model in the loop |

```bash
# Layer 1 — hook self-tests (requires bats-core)
./.claude/hooks/tests/run-tests.sh
brew install bats-core   # macOS
npm install -g bats      # Linux

# Layer 2 — reviewer fixture (generates defective .cs into a temp dir)
FIXTURE_DIR="$(.claude/tests/reviewer-fixtures/make-fixture.sh)"

# Layer 3 — pipeline dry run (generates a fake Unity project into a temp dir)
SB="$(.claude/tests/pipeline-dry-run/make-sandbox.sh)"

# Hook pipe safety — run after editing any hook that pipes a variable into grep
.claude/tests/hook-sigpipe-probe/run-probe.sh

# Layer 4 — Blender -> FBX -> Unity probe (needs Blender + MCP add-on on an empty file,
# and a Unity 6 Editor). Exit 0 = green. Run after changing the FBX export contract.
.claude/tests/blender-fbx-probe/run-probe.sh
```

Layer 4 is the only one besides the hook tests that is deterministic, and the only one that
opens Unity. It exists because a `.fbx` is binary — no content hook can read it, so the
pre-flight checks inside the export tool are the entire enforcement surface, and this harness
is what verifies they are pointed at the right thing. Measured 2026-08-22: the export shipped
with `apply_scale_options="FBX_SCALE_NONE"` and a size-only assertion; **all four** values of
that flag pass a size-only check, including the two that import with a `scale=100` root and a
`270.020°` rotation. On its first run the harness then disproved a claim in the skill it tests.
Still covered by no layer: `TD-COMPILE` against real project code, PlayMode, prefab/scene work.

**56 bats files / 732 tests** cover every blocking hook with happy path, blocking trigger,
profile skip, and warn-mode scenarios — and all six `guard-*.sh` are covered there *and*
verified as registered in `settings.json`.

Layers 2 and 3 each cost an agent invocation and are **not** CI-able; run them when a
reviewer prompt or a pipeline's step order changes. Both are generators rather than committed
fixtures, for the same reason: their inputs are deliberately rule-violating C# and
deliberately artificial gate state, and committing either would mean either defeating the
content hooks that correctly block such files, or leaving a stale `gate-cleared` that locks
the next real run out. Each directory's `README.md` carries its answer key, its pass
conditions, its recorded runs and its limits.

Not covered by any of the three: `TD-COMPILE`, PlayMode tests, prefab/scene work — all three
need the Unity Editor and MCP. Nothing here compiles anything.

### Blocking (exit 2 — stops the write)

| Hook | What it blocks |
|------|---------------|
| `block-git-push` | `git push` — Claude cannot push; user always pushes manually |
| `check-write-via-bash` | Writing a project file through Bash (`>`, `>>`, `tee`, `sed -i`, `cp`/`mv`). The content hooks all match `Edit\|Write` and never see a Bash command — this closes that bypass. `/tmp` is exempt |
| `check-unity-cli` | The Unity CLI's live-Editor code channel in a Bash call: every named `unity command` (incl. `eval`/`eval_file`), `unity run --command`, `unity shell`, bare `unity mcp` and `unity mcp configure` (except `--list`/`--dry-run`), `unity pipeline install\|upgrade`. Quote-aware judge in `.claude/scripts/check-unity-cli.py`; `unity test`/`build`/`status` pass. Not airtight — accepted gaps in `docs/incidents/mcp-and-framework.md` |
| `block-scene-edit` | Direct editing of `.unity`, `.prefab`, `.asset` YAML |
| `guard-editor-runtime` | `UnityEditor` namespace in runtime code without `#if UNITY_EDITOR` |
| `check-no-monobehaviour-in-services` | `class FooHandler : MonoBehaviour` and `class FooModule : ScriptableObject` blocked by inheritance (always). For `using UnityEngine` in service/domain files: legitimacy is judged **structurally** — a class satisfying Card 0 (own `[SerializeField]` field and/or a Unity lifecycle callback) passes regardless of name (covers `*Provider`/`*View`/`*Controller`/`*Manager`); name-exempt for structurally-undetectable pure-C# categories (`*Handler`, `*Loader`/`*Dal`/`*Client`, `*Extensions`, `*Installer`/`*Scope`), `*Events` files, and ScriptableObject configs (`*Configuration`/`*Config`/`*Catalog`/`*Definition`). Interface-only files named `I*Controller`/`I*Manager` are also exempt (the contract of a MonoBehaviour may name `Transform` etc.; a `class`/`struct` in the file, `I*View`, `I*Service` and `I*Provider` still block). Even without Card 0 structure, a file whose only `UnityEngine` surface is math value types (`Mathf`/`Vector3`/`Quaternion`/`Color`...) or `Debug` logging passes; only real engine/scene/asset/input/time API is blocked. Path-based Editor/third-party/test exclusion via `should_skip_path()` |
| `check-input-system` | Legacy `Input.GetKey` / `Input.GetAxis` API |
| `check-unity-event` | `UnityEvent`, `UnityEvent<T>`, `using UnityEngine.Events` |
| `check-time-scale` | `Time.timeScale =` assignment |
| `check-vcontainer-singleton` | Static singleton patterns outside of `EventBusAccessor` |
| `guard-critical-files` | Edits to `AppScope`, `InputService`, `*Installer`, `EventBus`, `AppModules`, `ConfigCatalog`, `.asmdef` — released outright when a Director Gate is open and a task in the plan names that file (`unity_plan_covers`). Otherwise a deny-then-allow gate: first edit attempt per file blocks and demands investigation, the Director's retry passes; inside a subagent it blocks every time. Creating a brand-new file is never blocked |
| `check-config-protection` | Modifications to `.asmdef`, `.claude/settings.json`, `.inputactions`, `manifest.json` — exceptions: test assemblies, and creating a new `.asmdef`. An existing `.asmdef` edit is released when the open plan covers it, otherwise it blocks once and passes on the Director's retry; inside a subagent it blocks every time. `settings.json` / `manifest.json` / `.inputactions` stay hard-blocked on every attempt, plan coverage or not |
| `guard-gate-cleared` (PreToolUse Agent) | Spawning a pipeline agent (`tester`, `coder`, `unity-coder`, `unity-fixer`, `committer`, `migrator`, `unity-migrator`, `unity-setup`) unless **this session's** `.claude/state/gate-cleared.<session_id>` exists and is under the 45-min TTL. Another session's gate never counts (2026-12-08) |
| `gateguard` (PreToolUse) | Stage 1 = the unread-file check above; Guard 2 = the fact gate. Guard 2 is released when the open plan covers the file; the Claude Code session scratchpad (`/tmp/claude-*/scratchpad/*`) is exempt outright — a probe `.cs` there never compiles into the game and no plan can cover it. The fact demands themselves live at plan time now: `.claude/scripts/validate-plan-facts.sh` runs BLOCKING in `/create-plan`, `/plan-module` and `/orchestrate` (see Plan-Time Validation for where in each — the plan must be on disk first), sharing `hooks/lib-gateguard-facts.sh` with this hook — one library, two callers, no cache and no receipt file. This is what makes the `strict` profile usable inside `/orchestrate`; before it, `guard-pipeline-direct-work` blocked the Director while this blocked the subagent, so with a gate open nobody could write a `.cs` at all. For `_GameFolders/Scripts/**.cs` the block message deliberately does **not** offer the deny-then-allow retry: that branch is Director-only, and `guard-pipeline-direct-work` stops the Director first, so it is unreachable there (this hook is strict-level, so it is the `strict` profile — and `/orchestrate` — that this describes; under `standard` gateguard does not run at all) — it names the two doors that do exist (declare the path in a `tasks.md` task, or spawn the pipeline agent) instead. Outside that path pattern the retry is real and is still offered |
| `guard-pipeline-direct-work` (PreToolUse Edit\|MultiEdit\|Write\|Bash) | Blocks direct `Edit`/`Write` to `_GameFolders/Scripts/**/*.cs` and direct `git commit` while **this session's** Director Gate is open (`gate-cleared.<session_id>`) and the call comes from the main session — closes the "gate was shown but pipeline agent was never spawned" loophole. **2026-12-08 (current design):** two sessions in one folder blocked each other through the shared state files, and background agents were blocked as the Director. Now a subagent is recognised by `agent_id` in the hook payload (`unity_caller_depth`; the counter below is only a fallback for payloads without `session_id`), approvals are per-session files, and the override `pipeline-override.<session_id>` is consumed only by a call that would otherwise be blocked. History of the counter, kept for context: the depth counter can still leak (an agent interrupted, erroring, or still running when the session ends never gets its matching decrement — see `agent-start-log`), so a count untouched for 15 min is read as 0 (fails toward enforcing). **2026-08-29 (partial fix):** the increment/decrement itself was a read-modify-write race — parallel `Agent` spawns could all read the same stale value and lose updates (4 parallel spawns measured landing at depth `1` instead of `4`). Fixed with an `mkdir`-based lock (`unity_subagent_depth_lock`/`_unlock` in `hooks/_lib.sh`) around both writers. **This did not fix real coder/tester subagents getting blocked during `/orchestrate`** — their Start/Stop log entries were sequential, not overlapping, so no race was involved. **2026-08-29 (root cause #1):** `_lib.sh`'s `_resolve_state_dir()` resolved the state directory via `git rev-parse --show-toplevel`, which depends on the caller's cwd. A subagent's own tool-execution context isn't guaranteed to run from the repo root; when it doesn't, `git rev-parse` there resolves elsewhere (or fails) and the function silently falls back to `/tmp/unity-claude-hooks` — an always-fresh, always-zero directory the main session never touches. Fixed by preferring `$CLAUDE_PROJECT_DIR` and falling back to `git rev-parse` only when it's unset. **2026-08-29 (root cause #2, found after #1 was already fixed):** `PostToolUse:Agent` (which decrements depth) fires on the Agent tool's *async dispatch acknowledgement* in this harness, not on the subagent's actual completion — measured `duration_approx_s` of 1-3s against a real `usage.duration_ms` of 45-54s for the same calls. The decrement was happening ~50 seconds before the subagent actually finished, including through the moment it called `Write`. Fixed by deferring the decrement: `agent-stop-log.sh` now calls `unity_subagent_schedule_decrement()` with a `not_before` epoch anchored on the matched Start timestamp plus `UNITY_SUBAGENT_STOP_GRACE_SECONDS` (default 180s), and `unity_subagent_depth()` applies any matured pending decrement lazily on read (`unity_subagent_apply_pending_decrements()`) — there's no background timer in a stateless hook system. A heuristic, not an exact signal (no reliable "subagent truly finished" event exists here — native Stop is unreliable, `TaskCompleted` tracks todo items, not `Agent` dispatches), but it fails in the safe direction for this hook: a late decrement only over-permits a bounded window after real completion, never under-permits mid-run. **2026-11-19 (superseded the 180s timer):** anchored on Start, it read depth 0 for every subagent running longer than 3 minutes and blocked its writes (word-soda module 04). Now `agent-start-log` queues a fallback decrement at Start + 1800s, `subagent-stop-settle` (native `SubagentStop`) consumes it and decrements at once, and the 15-minute staleness downgrade is skipped while any fallback is still open. Escape valve: `.claude/state/pipeline-override.$CLAUDE_CODE_SESSION_ID` for explicit user-approved bypasses |
| `guard-main-unity-tests` (PreToolUse `mcp__UnityMCP__run_tests\|mcp__UnityMCP__get_test_job`) | Blocks the main session from running or polling tests while a Director Gate is open — `unity-verifier` does it in its own small context. Subagents (payload `agent_id`; the depth counter only for payloads without `session_id`) pass; no gate of this session → untouched. Escape valve: `pipeline-override.<session_id>`. |
| `guard-reviewer-order` (PreToolUse) | `unity-reviewer` spawn when the Codex CLI is installed and `codex:codex-rescue` has not reviewed this pass in **this session** (`codex-reviewed.<session_id>`) — or its receipt is older than `UNITY_GATE_TTL` (45 min), or predates this session's current `gate-cleared` |
| `check-no-runtime-instantiate` | `new GameObject()` — blocked everywhere in runtime code; use `Instantiate(prefab)` or `Addressables.InstantiateAsync()` |
| `check-enum-byte-base` | `enum` without `: byte` base inside `IComponentData` or `IEvent` structs — use `: ushort` if 255+ values needed. Feature-gated on `ecs`; the gate file path is resolved via `$CLAUDE_PROJECT_DIR` first (2026-08-29 fix — a bare `git rev-parse` there mis-resolved inside a subagent's cwd and silently no-op'd this check even when ECS was genuinely enabled) |
| `check-duplicate-symbol` | New file's top-level symbol already exists elsewhere in the graph. Feature-gated on `graph` + a present `graph.json`; both gate-file paths use the same `$CLAUDE_PROJECT_DIR`-first fix as `check-enum-byte-base` (2026-08-29) |
| `graph-nudge` (PreToolUse Read\|Grep\|Bash\|mcp graph) | Soft hint only, never blocks: whole-file C# reads under the indexed roots → try `graph-traversal.py what/where`. 5 per agent, quiet 30 min after the agent's own graph query. Gated on `graph: true`; log `.claude/state/graph-nudge.log` |
| `block-graph-direct-read` (PreToolUse Read) | Direct `Read` of `graph.json`, `scenes.json`, or `prefabs.json` when `hybrid_graph: true` — use `/knowledge-graph` subcommands or `mcp__graph_mcp__*` tools instead. **2026-08-29:** `PROJECT_ROOT` resolution now prefers `$CLAUDE_PROJECT_DIR` — a bare `git rev-parse` came back empty inside a subagent's cwd and exited this guard entirely, silently allowing the direct Read it exists to block |
| `check-domain-folder-structure` (PreToolUse Edit\|Write) | **Fail-closed, all file types** (an `.asmdef` is how an illegal folder is born). Any first segment under `Scripts/` outside `Games\|Tests\|Editors`; any first segment under `Scripts/Games/` outside `Abstracts\|Concretes\|Ecs`; a file at the root of `Scripts/`; layer names (`Service(s)/`, `Provider(s)/`, `Controller(s)/`, `View(s)/`, `Manager(s)/`, `Interface(s)/`, `Config(s)/`) and catch-alls (`Core/`, `General(s)/`) as the **first** folder under `Games/Abstracts\|Concretes/`; a `.cs` file with no domain folder at all. Never inspects below the domain — `Players/Services/` is legal. Rule logic lives in `hooks/lib-path-rules.sh`, shared with the plan-time `scripts/validate-plan-paths.sh`; exceptions are declared in `.claude/path-allowlist.txt`. `Tests/`, `Editor/` are out of scope. **2026-08-29:** `lib-path-rules.sh`'s allowlist-file lookup now prefers `$CLAUDE_PROJECT_DIR` over a bare `git rev-parse` — the latter fell back to `.` inside a subagent's cwd, silently un-matching a real, reviewed `path-allowlist.txt` entry |
| `check-no-throwaway-editor-script` (PreToolUse Edit\|Write) | One-shot Editor C# scripts: a `.cs` path under `Editor/(Temp\|Tmp\|Scratch\|OneShot\|Throwaway)/`, or content marked disposable (`delete this file once…`, `throwaway`, `temporary wiring helper`, `EditorTemp`). Do the work through MCP (`manage_gameobject`, `manage_components`, `manage_asset`) instead. Genuine bulk `AssetImporter` work belongs in a **permanent** tool under `Assets/Editor/`. Escape valve: one-line reason in `.claude/state/editor-script-override` |
| `check-architecture-doc` (PostToolUse Edit\|Write) | A **malformed** `Concretes/<Domain>/ARCHITECTURE.md`: over 40 lines, missing/reordered/extra `##` headings against `## Purpose` / `## Boundary` / `## How to extend` / `## Gotchas`, no H1, any class-name symbol (`Module` suffix exempt), or the file placed under `Abstracts/` or directly under `Concretes/`. **PostToolUse — the file is already on disk; exit 2 is corrective feedback, not prevention.** The *missing*-doc case only warns, see below |

### Warnings (exit 0 — logged to stderr, does not block)

| Hook | What it warns |
|------|--------------|
| `check-no-linq-hotpath` | LINQ inside `Update` / `FixedUpdate` / `LateUpdate` |
| `check-no-hotpath-expensive-calls` | `GetComponent`, `Camera.main`, `FindObjectOfType`, bare `transform.`, `tag ==`, `SendMessage` in hot paths |
| `check-getcomponent-in-awake` | `GetComponent`/`GetComponentInChildren` in `Awake` — prefer `[SerializeField]` Inspector assignment |
| `check-no-runtime-instantiate` (Destroy) | `Destroy()` outside Pool/Manager/Spawner files — use `pool.Return()` / `SetActive(false)` instead; Pool/Manager/Spawner may call `Destroy()` for capacity trim or manager shutdown |
| `warn-serialization` | Renamed `[SerializeField]` without `[FormerlySerializedAs]` |
| `check-ecs-structural-changes` | `EntityManager.AddComponent/DestroyEntity` inside ECS system (use ECB) |
| `check-async-void` | `async void` outside Unity lifecycle methods (swallows exceptions) |
| `check-unitask-cancellation` | `async UniTask` methods missing `CancellationToken` parameter |
| `check-null-propagation` | `?.` or `is null` on Unity objects (bypasses destroyed-object detection) |
| `check-test-scene-exists` (PostToolUse) | PlayMode test file references a scene not found in `_Scenes/TestScenes/` — suggests `/create-test` |
| `check-mono-justification` (PostToolUse) | Two checks on `_GameFolders/Scripts/Games/` MonoBehaviours: (1) Card 0 — no own `[SerializeField]` **and** no Unity lifecycle callback, so the class probably should not be a MonoBehaviour; (2) shell over 150 lines — extract logic to a Handler. This is the hook `solid-oop.md` refers to as "warns at 150 lines" |
| `check-architecture-doc` (PostToolUse) | A `.cs` file written into a `Concretes/<Domain>/` that has no `ARCHITECTURE.md`. No domain is exempt, `Infrastructure/` included. `/new-module` writes the doc at Step 4.5, so this warning normally never fires in that flow. Same script also **blocks** a malformed doc, see above |
| `track-read` (PostToolUse Read) | Records every `Read` tool call into `gateguard-reads.txt` — required for `gateguard.sh` Stage 1 (`unity_was_read()`) to pass. Without this, every edit is blocked even after reading the file. |
| `track-codex-review` (PostToolUse) | Creates `.claude/state/codex-reviewed` when `codex:codex-rescue` completes; reviews run through `.claude/scripts/codex-review.sh`, which writes the receipt itself |
| `track-skill-invocations` (PostToolUse Skill) | Records every `Skill` tool invocation to `skills-invoked.txt` — required by `enforce-skill-for-keywords.sh` to know which skills are already loaded this session. Also injects `additionalContext` after every invocation to force Claude to read and follow the skill content before proceeding. |
| `auto-load-skills` (PostToolUse) | Adds a `` - `path` — description `` line to `.claude/docs/auto-loaded-skills.md` whenever a skill is written to `third-party/`, `plugins/`, `learned/`, or `platform/`. A plain list, not an `@`-import — `session-restore.sh` injects it at SessionStart |
| `enforce-skill-for-keywords` (UserPromptSubmit, strict) | Detects third-party package keywords in the prompt. A skill at `.claude/skills/<name>/SKILL.md` gets a Skill-tool demand (skipped once invoked this session); a nested reference skill (`third-party/…`, `plugins/…`) gets a Read pointer, because the Skill tool cannot invoke it. Ignores text inside pasted blocks |
| `inject-rule-pointers` (UserPromptSubmit, standard) | Names the path-scoped rule to Read when a prompt keyword matches (save, screen, async/UniTask, prefab, scene, milestone… incl. Turkish, also typed without Turkish letters). Testing needs a test word **and** an action word ("write a test", "testleri yaz"), so "did the tests pass" stays silent. Ignores text inside pasted blocks; never injects a rule body |
| `instinct-capture` (PostToolUse) | Captures tool-use observations for later distillation into instincts |
| `cost-tracker` (PostToolUse) | Logs every tool call with timestamp for cost auditing |
| `instinct-distill` (Stop) | Distills captured observations into confidence-scored instincts |
| `session-restore` (SessionStart) | Restores session state from `.claude/state/` on session start. Also resets `subagent-depth` to 0 (the counter can still leak on an interrupted/errored agent, and a stale count silently disables `guard-pipeline-direct-work`), expires every deny-then-allow grant file so a gate is one-per-session rather than one-per-lifetime, and self-heals any hook missing its exec bit. **Reads the payload's `source` and keeps `gate-cleared`/`sparc-approved` when it is `compact`** — a compaction is not a session boundary, and clearing there silently revoked an approved gate mid-pipeline (measured twice in one `/orchestrate` run); `startup`/`resume`/`clear` still clear, and an unparseable payload fails closed |
| `session-save` (Stop) | Saves current session state to `.claude/state/` on stop. Also **auto-expires per-turn scratch state** (`graph-empty-warned`, `plan-state.json`, …) so it never leaks into the next session. **`gate-cleared`, `sparc-approved` and `codex-reviewed` are deliberately excluded** — Stop fires after *every* turn, so expiring a human-approved gate here deletes it between the agents of one pipeline and forces re-approval every turn (measured in a real project for `sparc-approved`). `codex-reviewed` is excluded for a different reason with the same shape: the Agent tool dispatches asynchronously, so a Codex agent's result always lands in a later turn than the marker — deleting at Stop meant `guard-reviewer-order.sh` blocked `unity-reviewer` every single time, and the `Codex → unity-reviewer` chain could never reach its second link. All three are bounded by their TTL and by `session-restore.sh` instead. Subagent counters are read only when log files exist — prevents `0\n0` jq parse error on sessions without subagents |
| `stop-verify` (Stop) | Drains the edit accumulator at session end — runs batch verifiers (shell syntax, JSON validity, one `dotnet build` for all `.cs` files written this session). ECC pattern: catches subagent writes whose PostToolUse hooks never fired in the main session. Must be listed after `session-save` in the Stop array. |
| `notify` (Notification) | OS-level notification when Claude finishes a task — macOS via `osascript`, Linux via `notify-send`. Persists last notification to `.claude/state/last-notify.json` for `/catch-up` |
| `pre-compact` (PreCompact) | Snapshots branch, recent commits, and edited files to `.claude/state/precompact-state.md` before `/compact` discards conversation history — consumed by `session-restore.sh` and `/catch-up`. Deliberately does **not** touch gate state: it runs *before* the `SessionStart` that compaction fires, so it cannot prevent a deletion there, and re-writing a gate afterwards would resurrect one a pipeline had legitimately torn down — that fix belongs in `session-restore.sh` |
| `block-projectsettings` (PreToolUse Edit\|Write) | Blocks direct edits to `ProjectSettings/*.asset`, `Packages/manifest.json`, and `packages-lock.json` — these files must be changed through the Unity Editor or Package Manager, not raw text edits |
| `check-ls-grep` (PreToolUse Bash) | Blocks `ls \| grep/awk/sed` patterns used for directory listing — forces use of `tree` instead |
| `graph-auto-update` (PostToolUse Write\|Edit) | Incremental graph rebuild in background on file change — never blocks. Warns once per session when `scanned_files == 0` (empty graph). One rebuild at a time (lock); a write arriving mid-rebuild is logged and skipped, and the run's stderr is kept in `.claude/state/graph-rebuild.err` |
| `verify-after-write` (PostToolUse Write\|Edit) | Runs `dotnet build` after each `.cs` write — prints WARNING to stderr if compile errors found; never blocks (exit 0). Reads `unity_project_folder` from `project-features.json` to locate `.sln`. MCP unavailable in bash hooks — dotnet CLI only. |
| `agent-start-log` (SubagentStart) | Appends spawn record to `.claude/state/subagent-log.jsonl` — `agent_type`, `description`, `session_id`, `started_at`, `is_retry`. Advisory only (exit 2 not honoured on SubagentStart). **Retry dedup:** if an unmatched (no `SubagentStop` yet) Start already exists for the same `session_id`+`description`, this Start is logged with `is_retry:true` and does **not** increment `subagent-depth` — measured cause of the dominant depth-leak pattern: the Agent tool's internal retry-on-transient-error path fires a new `PreToolUse/Agent` per attempt but only ever resolves to one `PostToolUse` Stop (N Starts, 1 Stop, same description, seconds-to-minutes apart). **Parallel-dispatch race (fixed 2026-08-29):** the increment itself (`read subagent-depth → +1 → write`) was not atomic — concurrent `Agent` spawns could all read the same value before any write landed, losing updates. `agent-start-log.sh` and `agent-stop-log.sh` now wrap their read-modify-write in an `mkdir`-based mutex (`unity_subagent_depth_lock`/`_unlock`, `hooks/_lib.sh`); verified in isolation with 4 parallel spawns landing at depth `4` (previously `1`) and 4 parallel stops returning to `0`. **This lock did not fix real `/orchestrate` subagents being blocked** — that symptom's own Start/Stop entries were sequential, so no race applied; see `_resolve_state_dir()` fix below and in `guard-pipeline-direct-work` above for the actual cause (cwd-dependent `git rev-parse` sending a subagent's hook invocation to a different/`/tmp` state directory than the main session's). |
| `agent-stop-log` (PostToolUse `Agent`) | Appends stop record with approximate duration to `.claude/state/subagent-log.jsonl`. Duration computed from matching SubagentStart timestamp; `-1` when no match. No `exit_code` in payload — pure audit trail. **Touches no depth state** (2026-11-19): this event fires on the Agent tool's async dispatch ack, not real completion, so neither an immediate nor a Start + 180s decrement from here is correct — see `subagent-stop-settle`. |
| `subagent-stop-settle` (SubagentStop — **you add it to `settings.json`**) | The depth counter's completion signal: removes one open fallback entry (`unity_subagent_settle_one`, matching `agent_type` first) and decrements `subagent-depth` at once; logs `SubagentFinished` with `payload_keys`. If it never fires, the fallback `agent-start-log` queued at Start + `UNITY_SUBAGENT_STOP_GRACE_SECONDS` (1800s) decrements instead. **Under measurement** — earlier notes say native `SubagentStop` did not fire consistently; compare `SubagentFinished` vs `SubagentStart` counts after one `/orchestrate` run. Always exit 0. |
| `task-completed-log` (TaskCompleted) | Appends success record to `.claude/state/task-log.jsonl` — `task_id`, `task_title`, `task_subject`, `team_name`. Fires on success only (no `status` field). |

Neither writer caps its own file — `agent-stop-log` reads it backwards to find the matching `SubagentStart` line, and trimming there could drop that line out from under an in-flight agent. `session-restore.sh` trims both `subagent-log.jsonl` and `task-log.jsonl` to the newest 500 lines once, at SessionStart, when nothing is in flight — same `tail -n 500` pattern as `instinct-capture.sh`.

### Subagent Audit Trail

`agent-start-log`, `agent-stop-log`, and `task-completed-log` together give visibility into multi-agent pipeline runs (`/implement`, `/fix`, `/orchestrate`). Queries below only see the newest 500 lines once a log has ever exceeded that threshold (SessionStart trim, above):

```bash
# Which agents ran this session
jq -rs '[.[] | select(.event=="SubagentStart") | .agent_type] | unique[]' .claude/state/subagent-log.jsonl

# Slow agents (> 120 s)
jq -s '[.[] | select(.event=="SubagentStop" and .duration_approx_s > 120)]' .claude/state/subagent-log.jsonl

# Completed tasks
jq -rs '[.[] | "\(.task_title) [\(.task_subject)]"] | .[]' .claude/state/task-log.jsonl
```

`session-save.sh` embeds totals into `session.json` on every Stop:
```json
"subagent_summary": { "spawned": 12, "stopped": 11, "tasks_completed": 5 }
```

Both JSONL files are persistent (not auto-expired) and gitignored. See `.claude/docs/hooks-warning.md → Subagent Audit Trail` for full field reference.

---

## Slash Commands

### Knowledge Graph

| Command | How it runs | Description |
|---------|------------|-------------|
| `/build-knowledge-graph [flags]` | Manual or auto (hook + git) | Build the knowledge graph; `--full` rebuilds from scratch; `--validate-with-codex` cross-checks accuracy |
| `/knowledge-graph <sub> [args]` | Manual | Query the knowledge graph: `summary`, `implementers`, `publishers`, `subscribers`, `registrations`, `scope-tree`, `prefab`, `violations`, `diff` |

### First-time project setup

| Command | How it runs | Description |
|---------|------------|-------------|
| `/setup-project` | Manual — single step | Detect existing state → ask feature questions → generate assembly definitions, base classes, and manual setup checklist |
| `/create-prefab-scene` | Manual — single step | **Legacy migration:** scan existing scenes for bare GameObjects, build a prefab inventory, create proper prefabs via MCP |

### Design

| Command | How it runs | Description |
|---------|------------|-------------|
| `/game-idea` | Manual — single step | Refine a raw idea into a GDD (assumption surfacing + "Not Doing" list) |
| `/architect` | Manual — single step | Create a Technical Design Document from a GDD (`unity-critic` adversarial challenge included) |
| `/grill-me [plan or file]` | Manual — single step | Stress-test a plan or decision — one pointed question at a time, produces a Decision Record on `/done`. Auto-delegates to Opus (heavy tier) regardless of current session model. **Next:** if the plan changed, run `/update-plan` to reflect the decisions; skip if the plan was only confirmed. |
| `/debate <idea \| plan-file \| thesis>` | Manual — single step | Adversarial stress-test — `debate-proposer` steelmans → `debate-critic` refutes → `debate-moderator` triages into **REFUTED / CONFIRMED / ESCALATE** (rule-grounded, single pass). Runs unattended (unlike `/grill-me`); debates any thesis (unlike `unity-critic`, which reviews a Unity impl-plan). Read-only. **Next:** `/grill-me` on the ESCALATE items. |
| `/refine-gdd` | Manual — single step | Iterate on an existing GDD |
| `/refine-tdd` | Manual — single step | Iterate on an existing TDD |
| `/roadmap` | Manual — single step | Read GDD + TDD + existing modules → produce `docs/ROADMAP.md` module table with gap analysis. Run once after TDD is approved. |
| `/plan-module <n>` | Manual — single step | Just-in-time module planner: ARCHITECTURE_GATE → `general-purpose` planner (Opus; not `Plan`, which has no Write tool and would hand the text back to be generated twice) writes `docs/modules/<n>-<name>/spec.md`, `design.md`, `tasks.md` itself → both plan validators once → reviewer reads the files from disk (QUALITY_GATE on CHANGES NEEDED; fixes are in-place edits) → validators re-run BLOCKING at SAVE → updates ROADMAP.md. Run immediately before orchestrating that module. Blocks on unfinished dependencies (`go` overrides); no argument lists the plannable modules. Plans cite code by symbol, never by bare line number. |

### Pipelines (multi-agent)

All pipeline commands are **manually triggered**. Once started, internal steps run automatically until done or blocked.

| Command | How it runs | Description |
|---------|------------|-------------|
| `/implement <task>` | Manual to start → flag detection (`--heavy`/`--lite`) → complexity score → test-type-router → [tester if not NoTest] → coder (sonnet by default) → verifier → reviewer → silent failure audit → committer | TDD implementation pipeline. `--lite` forces haiku, `--heavy` forces opus. |
| `/fix <bug>` | Manual to start → flag detection (`--heavy`/`--lite`) → unity-fixer + unity-scout → test-type-router → [tester (regression) if not NoTest] → coder (sonnet by default) → verifier → reviewer → committer | Bug fix pipeline. `--lite` for trivial one-liners, `--heavy` for complex root causes. |
| `/fix-deep <bug>` | Manual to start → log intake → hypothesis → debug injection → evidence gate → fix (only if proven) → committer. **Refuses to fix if root cause is unproven** | Evidence-first bug fix — use for logic bugs or intermittent issues |
| `/fix-codex [--files f1,f2] <bug>` | Manual to start → **Codex Analysis** (fresh eyes, no hypotheses) → Human Gate → **Codex Implementation** → **Claude Review** → loop back to Codex if NEEDS REVISION (max 2x) → committer | Legacy/large codebase or when stuck 30+ min — Codex analyzes and implements, Claude reviews |
| `/migrate <pattern> in <scope>` | Manual to start → test guard → migrator → reviewer → committer | Legacy pattern migration (coroutine→UniTask, singleton→VContainer, etc.) |
| `/scene-setup <description>` | Manual to start → coder + unity-setup → verifier → reviewer → committer | Scene and prefab wiring pipeline |
| `/create-plan <file> <what>` | Manual to start → researcher (reads existing Modify files + scene/prefab pre-scan via graph) → planner (Opus) → reviewer loop (BREAKING revisions pause for user) → save → optional implementer | Create a phased plan from a spec |
| `/create-plan --lean <file> <what>` | Manual to start → researcher → **lean-planner** (Sonnet) → reviewer → save. No implementer auto-spawn. | Compact 3-5 task table plan — faster for small tasks. |
| `/update-plan <file> <change>` | Manual to start → analyzer → planner (Opus) → reviewer loop → save → optional implementer | Update an existing plan — the analyzer runs a **drift check** (`git log <baseline>..HEAD` per file, re-resolved by symbol) and reports `DRIFT:` lines |
| `/update-plan --lean <file> <change>` | analyzer → **lean-planner** (Sonnet) → reviewer → save. No implementer auto-spawn. | Small plan changes — task add/remove, file path fix. |
| `/smart-commit` | Manual to start → analyze dirty tree → group commits → commit | Group working tree changes into logical semantic commits |
| `/smart-commit-selected` | Manual to start → analyze → plan groups → multiSelect checklist → commit selected | Commit only user-selected groups from working tree |
| `/orchestrate docs/modules/<n>/tasks.md` | Manual to start. **Within each task:** tester → coder → verifier (compile + assembly error check + full EditMode + the task's own PlayMode classes + Play Mode entry + VContainerException scan — **blocking**) → reviewer → committer. **Checkpoint lines** run the full PlayMode suite (Ralph), then pause for `Proceed?` | Execute a module's `tasks.md` end-to-end; marks checkboxes and updates ROADMAP.md on completion |

> Reviewer priority across all pipelines: Codex → unity-reviewer (falls back if Codex is unavailable). Review loops: CHANGES NEEDED → coder fixes → reviewer re-checks → repeat (max 3 passes).
>
> **Tester isolation:** The `tester` step in `/implement`, `/fix`, `/orchestrate`, and `/migrate` runs as an isolated `claude` subagent. It receives a clean context window and reads `tester.md` + `testing.md` directly — preventing implementation context from leaking into test decisions. The `committer` step in these pipelines runs inline for the opposite reason: a subagent would see the diff but not the conversation, and a commit body worth reading explains *why* — which lives in the conversation, not the diff. (`/create-plan` and `/update-plan` do spawn it as a subagent — there the plan file already carries that context.)

### Development

| Command | How it runs | Description |
|---------|------------|-------------|
| `/new-module` | Manual — single step | Generate the 5-file module structure (Interface, Service, Config, Installer, Events) |

### Quality

| Command | How it runs | Description |
|---------|------------|-------------|
| `/qa` | Manual to start → ralph → silent-failure-hunt → validate → test-excess audit (report-only) | Full quality pipeline — run after any implementation or before push |
| `/ralph` | Manual to start → compile + test → fix loop (max 10 iterations) | Relentless verify-fix loop — refuses to stop until green or stuck |
| `/validate` | Manual — single step | Validate a completed phase via unity-verifier |
| `/review-code` | Manual — single step | Deep code review on specific files via unity-reviewer |
| `/silent-failure-hunt` | Manual — single step | Audit files for swallowed exceptions and silent error patterns |
| `/performance-audit` | Manual — single step | Hot path allocation and draw call audit |
| `/debug-session` | Manual to start → root cause analysis → unity-fixer → learner skill | Structured root cause analysis session |
| `/clean-slop` | Manual — single step | Remove AI-generated bloat (dead code, useless abstractions) |
| `/check-portability` | Manual — single step | Audit a module for copy-paste portability to another project |
| `/learn` | Manual — single step | Extract project-specific patterns into `.claude/skills/learned/` and update `skills-index.md` |
| `/generate-tests` | Manual — single step | Write missing tests for an existing class |
| `/create-test <FeatureName>` | Manual — single step | Unified test generator — EditMode unit test, PlayMode-ECS, PlayMode-Programmatic (`new GameObject().AddComponent<>()`, no scene), or PlayMode-Scene (TestScope + TestInstaller + stub + scene via MCP + auto-adds scene to Build Settings) |
| `/graphics-setup <mobile\|pc>` | Manual to start. Pauses for approval before creating assets | Show tier plan, create URP Pipeline Assets + Renderer Data + URPQualityConfiguration via MCP |
| `/audio-clip-setup [path]` | Manual to start. Pauses for commit confirmation at the end | Scan AudioClip assets, categorize, apply optimized import settings via MCP |
| `/discover [--dry-run\|--write] [--only <pkg>]` | Manual — single step (`--dry-run` default) | Walk `Packages/manifest.json`, classify packages, write skill drafts, detect compliance violations; `--write` also updates `skills-index.md` |
| `/update-scene-hierarchy [scene]` | Manual — single step | Reorganize scene containers — moves misplaced GOs into correct `[Setup]`/`[Services]`/`[UI]`/`[Environment]`/`[Characters]`/`[VFX]` containers |
| `/unity-scene-update [scene]` | Manual — single step | Full scene audit — reorganizes containers AND converts bare GameObjects to prefabs |

### Session & Context

| Command | How it runs | Description |
|---------|------------|-------------|
| `/caveman` | Manual — mode toggle | Ultra-compressed communication mode (~75% fewer tokens). Exit with `/normal` |
| `/checkpoint` | Manual — saves file, then you run `/clear` | Save conversation summary to `.claude/state/checkpoint.md` for the next session |
| `/context-prime` | Manual — single step | Brief Claude on project context at the start of a session |
| `/search <query>` | Manual to start → Explore + unity-scout → reviewer loop (max 5) → findings → action router | Codebase investigation pipeline — presents findings and recommends a next command |
| `/dump` | Manual — single step | Save current session notes and decisions to `.claude/logs/` |
| `/five` | Manual — single step | 5 Whys root cause analysis |
| `/continue docs/modules/<n>/tasks.md` | Manual — resumes orchestrate | Resume an interrupted `/orchestrate` run from the EVENTS.jsonl journal |
| `/status` | Manual — single step | Report current pipeline stage: GDD → TDD → ROADMAP → module plans → checkbox progress |
| `/dry-run docs/modules/<n>/tasks.md` | Manual — single step | Preview pending tasks in a `tasks.md` without executing |
| `/instincts` | Manual — single step | Manage instinct library: status, list, evolve, promote, export, import |

### Documentation

| Command | How it runs | Description |
|---------|------------|-------------|
| `/catch-up` | Manual — single step | Generate a human-readable codebase guide at `docs/CATCH_UP.md` |
| `/adr <decision>` | Manual — single step | Record an Architecture Decision — e.g. `/adr why VContainer over Zenject`; writes to `docs/decisions/NNN-topic.md` |
| `/create-changelog` | Manual — single step | Create or update `CHANGELOG.md` from recent git commits |
| `/mermaid` | Manual — single step | Generate a Mermaid architecture diagram for a module or system |
| `/update-claude-md [--section]` | Manual — single step | Sync CLAUDE.md tables with actual project state — hooks, rules, commands, agents. Shows diff before writing |

---

## Agents

Specialized AI roles invoked automatically by commands or directly by name.

| Agent | Role |
|-------|------|
| `coder` | **Pure C# only — no Unity API.** Used for `_Framework/`, `Games/Abstracts/`, and pure C# targets in `Games/Concretes/` in complexity-scored pipelines. |
| `tester` | NUnit + NSubstitute test writer — AAA pattern, interface-only mocks. Spawned as an isolated `claude` subagent (clean context window) so test writing is not polluted by implementation context. |
| `reviewer` | Principal-level code review — architecture, naming, performance. Verdict carries a mandatory `What I Did Not Verify` section, and an unmet acceptance criterion is checked against the rule it invokes before being reported as a defect |
| `unity-developer` | Unity 6 specialist — second reviewer for complex tasks; checks hot paths, draw calls, ECS safety, Addressables lifecycle, prefab structure |
| `committer` | Smart phase commit manager — semantic git commits. Runs **inline** in the nine commit-capable pipelines (a subagent would see the diff but not the conversation, and the commit body has to explain *why*); spawned as a real `sonnet` subagent by `/create-plan`, `/update-plan`, and `audio-clip-agent`, where the plan file already carries that context. |
| `unity-setup` | Scene, prefab, ScriptableObject configuration via Unity MCP — enforces prefab rules |
| `debugger` | Root cause analysis — VContainer, ECS, UniTask, Input bug patterns |
| `migrator` | Legacy pattern migration — coroutine→UniTask, singleton→VContainer, legacy input |
| `silent-failure-hunter` | Swallowed exception audit — empty catch, `.Forget()` without handler, dangerous fallbacks |
| `package-analyzer` | Read-only analyst — walks `Packages/manifest.json` and resolved package directories, emits multi-file skill drafts under `.claude/skills/third-party/<pkg>/`. Detects prefabs, maps them to `_GameFolders/Prefabs/<Category>/` destinations, and scans for architecture violations. For singletons (all variants: `Instance`, `_instance`, `Current`/`Shared`/`Main`/`Default`, `GetInstance()`, `DontDestroyOnLoad`), generates Adapter pattern boilerplate + NSubstitute mock lines instead of generic fix notes. |
| `lean-planner` | Compact 3-5 task plan writer (Sonnet) — used by `/create-plan --lean` and `/update-plan --lean` |
| `unity-critic` | Opus adversarial plan challenger — stress-tests architecture decisions before implementation |
| `debate-proposer` | Opus debate advocate — builds the strongest steelman case FOR a thesis/idea/plan (used by `/debate`) |
| `debate-critic` | Opus debate adversary — refutes a thesis, tagging each objection FACT/OPINION (used by `/debate`; distinct from `unity-critic`, which one-pass-reviews a Unity implementation plan) |
| `debate-moderator` | Opus debate judge — triages each objection into REFUTED / CONFIRMED / ESCALATE in a single pass, settling verifiable clashes with its own tools (used by `/debate`) |
| `unity-shader-dev` | URP shader authoring — complexity router: simple effects use HLSL (.shader), complex/visual effects use ShaderGraph (.shadergraph JSON output + material assigned via MCP) |
| `unity-ui-builder` | Runtime UGUI specialist — Canvas hierarchy via MCP, MonoBehaviour view scripts, TextMeshPro, safe area, responsive layout, Canvas split strategy. All runtime UI below Unity 6; on Unity 6+ the world-anchored and Animator/Timeline-driven screens |
| `unity-ui-toolkit-builder` | UI Toolkit specialist — Editor tools (UXML/USS, custom inspectors, EditorWindows, SerializedObject binding) on any version; runtime game menus on Unity 6 (6000.0)+ only, per `rules/ui-toolkit-runtime.md` |
| `unity-optimizer` | Runtime performance — allocations, draw calls, ECS hot paths, profiler-guided fixes |
| `unity-scene-builder` | Scene composition via MCP — hierarchy, lighting, camera, volumes |
| `graphics-setup-agent` | Creates URP Pipeline Assets (Low/Medium/High) for mobile or PC, configures Renderer Data, wires Quality Settings via MCP |
| `audio-clip-agent` | Scans AudioClip assets, categorizes them, applies optimized import settings via temp Editor script + MCP |
| `blender-modeler` | Models, UV-unwraps and exports 3D assets in a live Blender via the Blender MCP bridge. Runs on Fable |
| `ui-mockup-designer` | Designs and revises UI/UX mockups as USS-portable HTML/CSS, lints and renders them before you review. Game screens follow `game-ui-playbook.md` (piece recipe, screen layouts, look check), and you get a small review page instead of the full sheet. Runs on Fable |
| `unity-particle-designer` | VFX specialist — creates ParticleSystem prefabs, URP particle materials, pooled VFX services, and wires event-driven playback via MCP |
| `unity-linter` | Static analysis pass — naming, regions, hook-rule compliance |
| `unity-security-reviewer` | Security audit — data exposure, serialization risks, network surface |
| `unity-build-runner` | CI/build pipeline — platform flags, build profiles, Addressables baking |
| `unity-coder` | Unity coder for all complexity levels (sonnet tier by default; use `--heavy` for opus, `--lite` for haiku). Full Unity C# — MonoBehaviours, providers, installers, scene wiring. |
| `unity-fixer` | Bug fixer with full context — reads surrounding code before patching (sonnet tier by default; use `--heavy`/`--lite` flags on `/fix`) |
| `unity-git-master` | Git workflow — branching strategy, conflict resolution, history rewrite |
| `unity-migrator` | Pattern migration specialist — coroutine→UniTask, singleton→VContainer, legacy input |
| `unity-network-dev` | Netcode for GameObjects / Unity Transport — lobby, relay, RPCs. VContainer DI integration for NetworkBehaviour via `[Inject]` method injection and `container.Inject(go)` for runtime-spawned network objects |
| `unity-prototyper` | Rapid prototype scaffolding — speed over correctness, clearly marked TODOs |
| `unity-reviewer` | Unity-specific code review (Opus — lead-tier reviewer) — full checklist including ECS, Input, Addressables |
| `unity-scout` | Codebase explorer — maps dependencies, surfaces risks, no writes |
| `unity-test-runner` | Runs Edit/Play Mode tests via MCP and reports failures with context |
| `unity-test-builder` | Builds Play Mode test scenes — creates TestScope, TestInstaller, PlayMode test stub, wires TestBootstrap in scene via MCP, and adds the test scene to Build Settings automatically; used by `/create-test` |
| `unity-verifier` | Post-implementation verification — recompile + **stale-assembly probe** + test + prefab/scene integrity. Runs with no reviewer behind it in `/qa`, `/ralph`, `/validate`, `/scene-setup`, so the probe is what stops it closing the loop on an old DLL. A test job with `total: 0` (a filter that matched nothing — Unity reports it `Passed`) counts as a failure |

---

## Model Tiers

Model selection has **three independent layers**: (1) **session model** — the alias you launch with (table below); (2) **subagent model** — each agent's `model:` frontmatter, set by role level (Lead=Opus / Worker=Sonnet / Scanner=Haiku, plus `blender-modeler` and `ui-mockup-designer`=Fable — see `.claude/docs/model-tiers.md`); (3) **skill model-tier** — skill frontmatter. The table below is layer 1 only.

Different tasks need different models. Use the right tier to balance speed and cost:

| Tier | Model | Alias | Commands |
|------|-------|-------|----------|
| **light** | Haiku | `claude-light` | `/dump`, `/five`, `/mermaid`, `/create-changelog`, `/context-prime` |
| **normal** | Sonnet | `claude-normal` | `/review-code`, `/debug-session`, `/validate`, `/generate-tests`, `/performance-audit`, `/new-module`, `/check-portability`, `/clean-slop`, `/catch-up`, `/learn`, `/search` |
| **heavy** | Opus | `claude-heavy` | `/architect`, `/roadmap`, `/plan-module`, `/game-idea`, `/grill-me`, `/refine-gdd`, `/refine-tdd` |

### Setup

Add to your `~/.zshrc` or `~/.bashrc`:

```bash
source /path/to/your-unity-project/.claude/aliases.sh
```

Or manually:

```bash
alias claude-light='claude --model haiku'
alias claude-normal='claude --model sonnet'
alias claude-heavy='claude --model opus'
```

The alias file lives at `.claude/aliases.sh`.

**These are the unversioned aliases on purpose — never pin a version here.** Layer 2 (agent frontmatter) already uses the bare `opus`/`sonnet`/`haiku`, so a pinned ID at layer 1 makes the two layers resolve to different generations inside one session. That is not hypothetical: until 2026-10-04 these three read `claude-opus-5` / `claude-sonnet-5` / `claude-haiku-4-5`, and a `claude-heavy` session ran Opus 5 while every agent it spawned ran Opus 5.5. Nothing reports the mismatch — a pinned ID and an alias look identical at the call site.

Pinning an older version is also **not** a way to make a tier cheaper. In this generation the newer model is the cheaper one: Opus 5.5 is $4/$20 per MTok against Opus 5's $5/$25, and Sonnet 5.5 costs exactly what Sonnet 5 does. A "heavy = 5.5, normal = 5" ladder would pay more for a weaker model. Tune depth with `effort` instead — `.claude/docs/model-tiers.md`.

### When a model is unavailable

There is **no automatic model fallback** — not in Claude Code, and not via the API's `fallbacks` parameter (that one fires only on safety refusals; overloads and rate limits are returned as-is). Falling back is a manual decision.

| Tier | Primary | Fallback |
|------|---------|----------|
| **heavy** | `opus` | `claude-opus-4-7` |
| **normal** | `sonnet` | `claude-sonnet-4-6` |

The fallback column stays pinned, unlike the primaries — naming one specific older generation is the whole job of a fallback, and an unversioned alias there would resolve straight back to the model that is already failing.

Use `/model <id>` **inside the running session** rather than restarting — it keeps your context and any open plan or gate state. The 5.x models draw from rate-limit buckets separate from the 4.x pool, so dropping a generation gives real headroom. Note that switching invalidates the prompt cache, so the next request pays full price for the whole prefix — switch because you're blocked, not to save money.

Full guidance, including which failures a fallback does *not* fix: `.claude/docs/model-tiers.md`.

### Claude Fable

Use Fable when the work needs it; it is just not a **default** tier. `blender-modeler` (3D modelling) and `ui-mockup-designer` (UI/UX mockups) always run on it — they exist to move that work onto Fable from a session on another model; a session already on Fable does it directly. For anything else, pick it per task: `/model fable` for a session, or `model: "fable"` when spawning an agent. Why it is not a default: it costs 2.5× Opus 5.5 and 5× Sonnet 5.5 ($10/$50 per MTok), thinking is always on, single turns can run for minutes, and it requires 30-day data retention. Its advantage is long-horizon *autonomous* work — but every code pipeline in this template stops at a Director Gate every few minutes, so that autonomy rarely gets used there. A commented-out `claude-frontier` alias is in `.claude/aliases.sh`.

---

## Recommended Plugins

These Claude Code plugins enhance the pipeline when installed. All are **optional** — every command falls back gracefully when a plugin is unavailable.

Install via `/plugin` in Claude Code:

| Plugin | Commands that use it | What it adds |
|--------|---------------------|--------------|
| `superpowers` | `/implement`, `/fix`, `/fix-deep`, `/debug-session`, `/migrate`, `/scene-setup`, `/architect`, `/orchestrate`, `/qa`, `/validate` | TDD discipline, brainstorming before complex features, systematic debugging, verification before completion |
| `skill-creator` | `/learn` | Structured skill drafting with description optimization |
| `code-simplifier` | `/clean-slop`, `/implement` (completion) | Post-implementation quality pass — reuse, efficiency, clarity |
| `claude-md-management` | `/implement`, `/fix` (completion) | Automatically updates CLAUDE.md with session learnings |
| `code-review` | `/review-code` | Additional review checklist layer on top of unity-reviewer |

**Availability check:** Each command that uses plugins prints a preflight status line before starting:
```
Plugins: superpowers:systematic-debugging [✓] | claude-md-management [✗]
```

### Unity's official plugin — useful, with three hard carve-outs

`unity@unity-agent-plugin` (Unity Technologies, 31 `unity:*` skills, **0.1.6-beta**) is worth
installing. It is not wired into any command's preflight, because it fills gaps rather than
steps in a pipeline:

| Skill | Why it earns its place here |
|---|---|
| `physics-3d-collision` | The strongest of the set. Pure PhysX diagnosis, no architectural opinion, and it carries corrections the model would otherwise get wrong from its own priors — e.g. two kinematic triggers **do** fire `OnTriggerEnter`. This template has no rule covering physics at all. |
| `optimize-audio`, `optimize-text-mesh-pro` | Two areas `rules/performance.md` does not reach. `/audio-clip-setup` already handles clip import settings; TMP atlas, fallback and SDF sizing are uncovered. |
| `unity-package-management` | Forbids hand-editing `Packages/manifest.json` and routes to `PackageManager.Client` — the correct alternative to what `check-config-protection.sh` already blocks. |
| `urp-postprocessing`, `localization`, `initialize-ai-navigation`, `2d-pixel-perfect` | Dormant until a project needs the feature. |

The carve-outs, in full, live in `.claude/CLAUDE.md` → **Unity official plugin — precedence**,
because that file is what every session actually loads. The short version:

1. **This repo's rules outrank the plugin, always.** A skill is a reference, not an authority.
2. **`unity:unity-cli`'s `unity command eval` is banned.** It runs arbitrary C# against a live
   Editor over Bash — the same failure shape as
   [reaching past a missing MCP bridge to its transport](#mcp-servers-are-frozen-at-session-start-non-negotiable):
   it skips the MCP pre-flight skill, and because it is a Bash call rather than a write, no
   content hook could see it — nothing looked at the call until `check-unity-cli.sh` (added 2026-10-15,
   registered in `settings.json` 2026-10-16; accepted gaps: `docs/incidents/mcp-and-framework.md`). The rest of that skill
   (editor install, licences, `unity build`/`test`) is fine.
3. **`unity:new-unity-project` must not front-run `/setup-project`**, and **`unity:ui-ugui`
   output must be reshaped** to `rules/scene-hierarchy.md` and `rules/unity-prefabs.md` before it
   lands — it knows the uGUI API well and this project's conventions not at all.

Its sample code targets a stock Unity project: `Debug.Log` throughout (blocked by
`check-dlog-usage.sh` in runtime paths — use `DLog`) and `Resources.Load` in a couple of
references. Copying those into game code hits a hook, which is the enforcement layer doing its
job rather than a problem to work around.
`✓` = available and will be used · `✗` = not installed, fallback active

---

## Review Modes

Control pipeline depth by editing `production/review-mode.txt`:

| Mode | Effect | When to use |
|------|--------|-------------|
| `solo` | unity-coder → Committer only — no tests, no review | Prototypes, game jams |
| `lean` | Standard pipeline (default) | Regular solo development |
| `full` | Standard pipeline + unity-developer reviewer always active | Team review, learning sessions |

Change mode: `echo "full" > production/review-mode.txt`

---

## Director Gates

Human-pause checkpoints defined in `.claude/docs/director-gates.md`. Every pipeline command stops at the relevant gate and waits for `go` before spawning any agents. The `guard-gate-cleared.sh` hook enforces this at the tool level.

### Human-Pause Gates

| Gate | Commands | When it fires | What you decide |
|------|----------|--------------|-----------------|
| `SCOPE_GATE` | `/implement`, `/fix`, `/fix-deep`, `/migrate`, `/scene-setup`, `/orchestrate`, `/create-prefab-scene` | After complexity scoring, before any agent spawns | Confirm scope matches intent — type `go` or redirect |
| `ARCHITECTURE_GATE` | `/implement`, `/scene-setup`, `/new-module` | When new module folder detected, or always in `/new-module` | Approve proposed module structure |
| `BREAKING_GATE` | `/fix` (>3 files), `/fix-deep` (>3 files), `/migrate` (>5 files) | After affected files identified | Confirm wide-blast-radius change is intentional |
| `BREAKING_REVISION_GATE` | `/create-plan`, `/update-plan` | When reviewer classifies a plan revision as BREAKING (structural change, contradicts prior decision) | `re-research` / `accept` / `stop` — prevents cascading fix cycles from bad plans |
| `QUALITY_GATE` | All pipeline commands | After reviewer returns CHANGES NEEDED, while the fix budget still has passes left | Choose: `fix` / `skip` / `stop`, plus display-only `list` |
| `EXHAUSTION_GATE` | `/implement`, `/fix`, `/fix-deep`, `/migrate`, `/scene-setup`, `/orchestrate`, `/qa`, `/create-prefab-scene`, `/create-plan`, `/update-plan` (13 sites) | A bounded retry loop spent its budget and the work still fails | Ship the known-bad state or abandon the run: `skip` / `stop`. **`fix` is deliberately absent** — the loop already spent it |
| `EVIDENCE_GATE` | `/fix-deep` | Automated reproduction produced no debug logs | Supply the evidence yourself: `retry` / `manual: <text>` / `stop` |
| `HYPOTHESIS_GATE` | `/fix-deep` | Evidence refuted the hypothesis (bound: 2 revision cycles) | Spend another investigation cycle or stop: `retry` / `stop` |
| `COMMIT_GATE` | `/implement`, `/fix`, `/fix-deep`, `/migrate`, `/scene-setup`, `/create-prefab-scene` | After all verification, immediately before committer | Final sign-off on staged files — type `go` or `stop` |

Every "budget spent" in the table above refers to one place: `.claude/docs/director-gates.md`
→ **Retry and Pass Limits** (reviewer-verdict loops max 3, compile/test-fix loops max 2). The
budgets live there and nowhere else — a loop whose call site restates a different number is a
defect even when both numbers look plausible on their own. `EXHAUSTION_GATE` is what every one
of those loops falls through to once its budget is gone, which is why it offers no `fix`.

### Hook-Enforced Gates

Automatically blocked by a PreToolUse hook — no mid-run pause, the hook exits 2 if the approval file is missing.

| Gate | Commands | When it fires | What you decide |
|------|----------|--------------|-----------------|
| `SPARC_GATE` | `/implement`, `/orchestrate`, `/fix` (complexity ≥ 0.4) | Before `coder` / `unity-coder` spawn, after SCOPE_GATE. **In `/orchestrate` it is folded into SCOPE_GATE** — one `go` approves scope and SPARC for the whole run | Approve Specification + Architecture (how it will be built — files, interfaces, data flow) |

**`/orchestrate` asks once, not per task.** The SCOPE_GATE block carries the one-sentence Specification and Architecture, and its `go` writes both `gate-cleared` and `sparc-approved`. When the 45-minute approval expires, the Director prints one line (`⏸ Approval expired … Type go to continue`) and re-stamps both files on `go` — it never re-shows the blocks, and never extends the TTL. Measured on a downstream project (Nov 2026): the per-task gate fired 20 times across 4 runs, ~26 minutes of waiting for content `/plan-module` had already approved.

State file: `.claude/state/sparc-approved` (independent of `gate-cleared`). Written after "go", **deleted at Completion together with `gate-cleared` — never when the gated coder returns.** Deleting it on coder return deadlocks the first fix pass deterministically: the validator and reviewer fix passes spawn a coder-class agent again, `guard-sparc-approved.sh` exits 2 for each while the file is absent, and none of those steps re-opens the gate. The approval is bounded without that deletion — the same 45-minute `UNITY_GATE_TTL` as `gate-cleared`, plus `session-restore.sh`'s SessionStart clear. Guard hook: `guard-sparc-approved.sh`.

### Gate TTL

`gate-cleared` expires after **45 minutes** (2700 s). If a pipeline is abandoned mid-flight (QUALITY_GATE "stop", error, user interruption), the approval remains valid until the TTL elapses — a later pipeline can still run within that window without re-showing the gate. To force-expire immediately after stopping a pipeline:

```bash
rm -f "$(git rev-parse --show-toplevel)/.claude/state/gate-cleared"
```

### Plan-Time Validation (runs while the plan is still editable, not at write time)

`/create-plan`, `/plan-module` and `/orchestrate` run two BLOCKING validators against the plan document. Both follow the same shape: one library, two callers (plan time + write time), no cached state.

**Where in the pipeline depends on who authors the plan** — a validator cannot read a document that does not exist yet:

| Command | Runs the validators at | Relative to its gate |
|---|---|---|
| `/orchestrate` | Step 0b — the plan arrived as an argument, already on disk | **before** SCOPE_GATE (0b.5) |
| `/create-plan` | Step 4 SAVE — right after writing the plan file | after the reviewer approves; this command has no gate of its own |
| `/plan-module` | Step 5 SAVE — right after writing the spec/design/tasks trio | after ARCHITECTURE_GATE (Step 2), which approves the *shape* before the plan is authored |

Pointed at a folder that does not exist yet, `validate-plan-facts.sh` prints `not found` and exits **0** — a silent green, never a block. So "run it before the gate" is only correct for `/orchestrate`; for a command that authors its own plan it would mean the gate has no teeth at all.

| Script | Shares its rules with | Rejects |
|--------|----------------------|---------|
| `.claude/scripts/validate-plan-paths.sh` | `hooks/lib-path-rules.sh` → `check-domain-folder-structure.sh` | Illegal folder structure authored in `tasks.md` — an unknown top-level folder, a layer name or catch-all as a domain, a `.cs` with no domain folder |
| `.claude/scripts/validate-plan-facts.sh` | `hooks/lib-gateguard-facts.sh` → `gateguard.sh` (Guard 2) | A task that names a file but declares no `Callers:` / `Wiring:`, or declares a source that resolves nowhere in the plan or on disk; a new `.cs` with no owning `.asmdef`; a duplicate type name; a backticked `.cs` in a task body that is neither on disk nor another task's path (every created file is its own checkbox line, full path first — the write-time gate sees only that first path, so "Also add: `A.cs`, `B.cs`" is blocked mid-run) |
| `.claude/scripts/audit-test-excess.py` | `/qa` Stage 4 (report-only, no hook) | Tests that `testing.md` calls excess and that predate or escaped the risk gate: a test on a NoTest category (ScriptableObject, `LifetimeScope`, static installer, Provider, dev-only tooling), per-index `[TestCase]` runs, private-member reflection, many tests with no `AssertEx.All`. Lists and totals lines; deletes nothing — pruning needs the user's approval |

Both take either a single file or a directory to walk, but **they do not walk the same corpus** — `validate-plan-facts.sh` collects only `tasks.md` and skips `_templates/`, while `validate-plan-paths.sh` collects every `*.md` it finds. Point them at a module plan folder (`docs/modules/NN-name/`), which is what the three commands pass; pointing the path validator at a broad root makes it read illustrative `WRONG:` paths out of prose and report them as violations.

Why `_templates/` is skipped: `docs/modules/_templates/tasks.md` is a form, and its `[Domain]` placeholders own no folder and no `.asmdef`, so walking into it would report violations for paths nobody intends to write. Naming that file explicitly still scans it — naming it is deliberate, walking into it is not. A walk that finds no `tasks.md` at all exits **1** with `no tasks.md to scan under: <path>`, which is a different condition from the one below.

For both: **`NO TASKS FOUND` is not a pass.** It means the validator recognised zero tasks in the document handed to it — verify the plan's shape by hand rather than reading exit 0 as approval. Task declaration format and the two `Callers:`/`Wiring:` forms (backticked = cross-verified and *rejected* if unresolvable; plain text or a task ID = presence-only) are in `docs/modules/_templates/tasks.md`.

A plan that passes `validate-plan-facts.sh` also unlocks the write-time gates for the files its tasks name — see `unity_plan_covers` in the hook table above. Design record: `docs/superpowers/specs/2026-08-16-plan-time-fact-gate-design.md`.

> **The plan corpus is resolved from `$CLAUDE_PROJECT_DIR`, not the caller's cwd — and it says so out loud when it cannot be resolved.** `UNITY_PLAN_ROOT` used to default to a bare relative `docs`, which resolves against whoever called the hook. A subagent's tool-execution cwd is not guaranteed to be the repo root, so `find docs -name tasks.md` matched nothing there and every path came back "no task declares this" — about a plan that was never opened. Because it depends on cwd rather than content, it fails *inconsistently*: one file passes on the first try and the next blocks three times, with the same plan and the same rules. Measured 2026-09-07 against a real downstream plan: `COVERED` from the repo root, `NOT COVERED` from anywhere else. Fixed to prefer `$CLAUDE_PROJECT_DIR/docs` (the same fix `_lib.sh` and `lib-path-rules.sh` took on 2026-08-29 — this was the third instance of that one bug class), with an explicit `UNITY_PLAN_ROOT` still winning so tests and the two scripts are unaffected. `unity_plan_root_status()` now separates the two verdicts that used to look identical: an unreachable corpus prints `PLAN ROOT NOT FOUND: <path>` and states that this is **not** a claim about the plan's contents. If you see that line, check the root before editing any `tasks.md`.
>
> **The rename detector reads a task's TITLE LINE, and an arrow is not a rename signal (fixed 2026-09-09).** The `FormerlySerializedAs:` demand — a real rule, guarding against every configured value in every scene and prefab silently resetting to default — used to be triggered by a raw `grep -qiE 'rename|…|→'` over the **whole** task body. Two independent false positives came out of that, and the second is not an edge case at all: `unity_find_task_line` captures every sub-bullet, and this project's own task template mandates a `Wiring:` field shaped ``Wiring: registered in `XModule.cs` via `Install()` → `Register<X>()…` `` — so the arrow alternative matched the template's own required field, and **every edit task written from the template against a file containing `[SerializeField]` demanded a declaration for a rename that was not happening**. The first false positive was narrower and is what surfaced it: an acceptance criterion reading *"level_1.npy temporarily renamed and Import is pressed"* describes moving a data file to exercise an error path, not renaming a C# field. Both are closed by narrowing the search to the title line and dropping `→`: a field rename is by definition what the task *does*, which is the title, and the arrow is ordinary prose punctuation throughout this repo.
>
> **Why it stayed invisible for so long, and why that matters more than the fix.** The rule fires only at `mode=edit`, and plan-time validation runs before any target exists — so at plan time every task is `new` and the branch is never reached. It fires for the first time during the fix pass, *after* the file is on disk, which means a newly created file became uneditable by its own creation: same shape as the `PreToolUse` effective-content bug documented in `CLAUDE.md`, one layer up. And the branch was **tested** — four `lib-gateguard-facts.bats` cases covered it, every one of them titled with a genuine `rename _speed to _moveSpeed`. The tests were shaped to the bug, exactly like `reg.4`'s `ProbeInstaller.cs` fixture and the 29 tests that always set `UNITY_PLAN_ROOT` explicitly. Three cases now pin the false-positive side (arrow in `Wiring:`, `renamed` in an acceptance criterion) alongside a regression guard that a real title-line rename is still blocked.
>
> Two things generalise past the fix. The default branch had **no test coverage at all** — all 29 `lib-gateguard-facts.bats` tests set `UNITY_PLAN_ROOT` explicitly — so a green suite said nothing about the path that actually ran in production; when auditing for this bug class, look for the default nobody exercises. And the failure was silent in the worst direction: coverage is the only door `gateguard.sh` leaves open to a subagent, while `guard-pipeline-direct-work.sh` simultaneously closes the Director's, so a merely-different cwd deadlocked the whole pipeline and reported it as a planning defect.

### Automated Check Gates

| Gate | Checks |
|------|--------|
| `TD-ARCHITECTURE` | VContainer DI, interface-driven, IEventBus, Provider pattern, module boundaries |
| `TD-UNITY-RISK` | Post-cutoff API risk — reads `docs/engine-reference/unity/` before any architecture decision |
| `TD-PERFORMANCE` | Zero-alloc hot paths, draw call budget, ECS ECB usage, Addressables handle lifecycle |
| `TD-COMPILE` | Unity MCP recompile + **stale-assembly probe** + Edit Mode test pass — mandatory before reviewer. A failed compile leaves the last good DLL loaded, so a clean console and a green suite are both true about the *previous* build; `unity_reflect` is asked in both directions (a deleted type must stop resolving, an added one must start) and a mismatch reports `STALE ASSEMBLY` — neither a pass nor a code defect, and never a fix pass |
| `CD-SCOPE` | YAGNI check — flags out-of-scope files, unnecessary abstractions, speculative features |

---

## Session State

### Structured State (`.claude/state/`)

| File | Contents |
|------|----------|
| `session.json` | Current branch, phase, modified files, active task, decisions |
| `learnings.jsonl` | Structured learning records accumulated across sessions |
| `instincts/` | Project-specific and global instinct library (confidence-scored patterns) |
| `gate-cleared.<session_id>`, `sparc-approved.<session_id>`, `codex-reviewed.<session_id>`, `pipeline-override.<session_id>` | Human approvals and receipts — **one file per session** (`$CLAUDE_CODE_SESSION_ID` when written, the payload's `session_id` when read; a subagent carries its parent's). Two sessions in one folder never see, consume or delete each other's. A new session id (`/clear`, a new terminal) starts with none — re-show the gate; `/compact` keeps the id |

- `session-restore.sh` (SessionStart hook) loads state at the start of every session. On a non-compact start it clears this session's approval files, the legacy shared ones and any past their TTL — never another session's fresh ones
- `session-save.sh` (Stop hook) persists state at every turn end and **auto-expires per-turn scratch** (`graph-empty-warned`, `plan-state.json`, `verify-state.json`, `agent-context.json`) — never `gate-cleared` / `sparc-approved` / `codex-reviewed`, which expire by TTL and at SessionStart instead. If you add a gate a **human** approves, or a receipt an agent writes for a **later turn** to read, it does not belong in that list — the second case is what kept `codex-reviewed` there until 2026-10-04
- Use `/instincts` to view, evolve, promote, or export instincts

### Human-Readable Checkpoint

`production/session-state/active.md` is a living checkpoint updated after each milestone.

### Context Management with /checkpoint

When context is getting full (~70-80%), use `/checkpoint` instead of losing progress:

```
Context ~70-80% full
      ↓
/checkpoint
      ↓  Claude writes summary to .claude/state/checkpoint.md
/clear
      ↓  Context fully freed
Send: "read .claude/state/checkpoint.md"
      ↓  Claude reads file, resumes from where you left off, deletes the file
```

**Why not just `/compact`?** `/compact` summarizes in-memory — context shrinks but doesn't fully clear. `/checkpoint` + `/clear` fully resets context for maximum token recovery while preserving all progress in a file.

---

## Engine Version Reference

`docs/engine-reference/unity/` contains Unity 6 LTS risk assessments:

| File | Contents |
|------|----------|
| `VERSION.md` | Risk levels per system area (ECS, UI Toolkit, Netcode, etc.) |
| `breaking-changes.md` | HIGH/MEDIUM risk API changes with migrations |
| `deprecated-apis.md` | Forbidden APIs and their replacements |
| `current-best-practices.md` | VContainer, UniTask, ECS, Input, Addressables, Rendering patterns |

`/architect` reads these automatically and stamps TDD sections that touch risky areas.

---

## Built-In Skills

Skills live under `.claude/skills/` and are loaded automatically by commands. They are read-only reference files that inform Claude's decisions — they do not execute code. The `/learn` command writes project-specific patterns to `skills/learned/` and automatically adds entries to `skills-index.md`. The `/discover --write` command writes third-party package skills to `skills/third-party/<pkg>/` and also updates `skills-index.md`.

**Auto-listing:** Skills in `third-party/`, `plugins/`, `learned/`, and `platform/` are listed with their descriptions in `.claude/docs/auto-loaded-skills.md`, which `session-restore.sh` injects at every SessionStart — minus skills whose package is not installed (see Configuration File Map → Skill list filter). The skill bodies are not loaded — Claude Reads one when its description matches the work. The `auto-load-skills.sh` PostToolUse hook keeps the list current on every skill write.

### Core (`skills/core/`)

| Skill | Covers |
|-------|--------|
| `model-routing` | Automatic model selection heuristics — file count, complexity, risk factors |
| `deep-interview` | 5-dimension ambiguity gating before implementation starts |
| `learner` | Post-debug insight extraction — writes findings to CLAUDE.md Project Learnings |
| `unity-instincts` | Instinct system for learned Unity patterns — capture, score, promote, apply |
| `source-driven-development` | Fetch official Unity docs before writing API calls — cites sources, flags deprecated APIs |
| `documentation-and-adrs` | ADR creation — `/adr` command writes to `docs/decisions/`, lifecycle management |
| `planning-and-task-breakdown` | Vertical slice decomposition + per-task acceptance criteria |
| `code-simplification` | Chesterton's Fence discipline for `/clean-slop` — understand before removing |
| `commit-trailers` | Structured commit trailers — `Scope-risk` and `Confidence` on every commit, plus `Constraint`, `Rejected`, `Not-tested` when they apply. Makes architectural decisions and known gaps searchable in git history |
| `event-systems` | IEventBus patterns — pub/sub, struct events, subscribe/unsubscribe lifecycle |
| `event-bus` | Project-specific IEventBus implementation — location, namespace, and code examples |
| `logging` | Project-specific DLog pattern — logging implementation, location, and usage |
| `save-load` | Project-specific SaveLoadSystem pattern — location, namespace, and usage |
| `tdd-nsubstitute` | Project-specific TDD pattern — assembly structure, test templates, and mock rules |
| `hud-statusline` | In-session status line rendering for pipeline progress |
| `object-pooling` | ObjectPool<T> setup, return-to-pool patterns, warm-up |
| `scriptable-objects` | ScriptableObject config authoring, CreateAssetMenu, validation |
| `serialization-safety` | FormerlySerializedAs, SerializeReference, Unity null semantics |
| `unity-mcp-patterns` | MCP tool call patterns for scene/prefab/asset operations, plus four measured Play-mode/test traps (Rule 9) — each produces a plausible wrong diagnosis, so it names the boring cause to rule out first |
| `playmode-scene-testing` | Play Mode scene test pattern — TestBootstrap prefab, TestScope, UnityTest patterns |
| `mcp-preflight` | MCP availability + active-instance check — connected (verify the instance targets this repo) / wrong-or-multiple instance / disconnected / not installed. Every MCP-driving pipeline must run it before the first write; `/orchestrate` calls it at Step 0 |
| `test-type-router` | Determines test type (EditMode / PlayMode-ECS / PlayMode-Programmatic / PlayMode-Scene / NoTest) from class name or file path; the risk gate (thin Controller / View / Manager, Provider, `*Module`, `LifetimeScope`, config, visual work, dev-only tooling → NoTest; a guard clause is not a branch) runs first |
| `unity-ugui` | Runtime UGUI implementation (all runtime UI below Unity 6; world-anchored / Animator-driven UI on 6+) — View scripts, Canvas/MCP setup, HUD, Popup/Dialog, Scroll View pool, safe area, Canvas split strategy, performance rules |
| `unity-git` | Unity git conventions — .meta hygiene, .gitattributes (YAML merge / binary), LFS patterns, conventional commits, commit grouping by dependency order; loaded by `committer` and `unity-git-master` agents |

### Platform (`skills/platform/`)

| Skill | Covers |
|-------|--------|
| `mobile` | Touch input, safe area, haptics, app lifecycle |

### Systems (`skills/systems/`)

| Skill | Covers |
|-------|--------|
| `addressables` | Loading, handle lifecycle, label groups, preload |
| `animation` | Animator parameters, state machine behaviours, blend trees |
| `audio` | AudioMixer groups, snapshots, pooled AudioSource, spatial audio, beat sync, procedural SFX |
| `audio-mixer` | AudioMixer routing, exposed parameters, send/receive buses, ducking (sidechain), snapshot transitions |
| `audio-settings` | Audio settings UI, volume persistence via PlayerPrefs, IAudioSettingsService + VContainer wiring |
| `audio-clip-settings` | AudioClip import settings — PCM/ADPCM/Vorbis format selection, load type, platform overrides |
| `cinemachine` | Virtual cameras, blends, impulse, follow targets |
| `navmesh` | NavMeshAgent setup, dynamic obstacles, off-mesh links |
| `physics` | Layer matrix, non-alloc queries, trigger vs collision |
| `shader-graph` | ShaderGraph JSON format guide — node templates, edge wiring, UUID rules, Dissolve/Rim/Scroll/Toon effect recipes, MCP integration |
| `ui-toolkit` | Runtime game UI on Unity 6 (6000.0)+ — USS, UXML, tokens, theming, `*View` pattern, MVVM with R3 (Screen With a ViewModel), ListView. Governed by `rules/ui-toolkit-runtime.md` |
| `urp-pipeline` | Renderer features, camera stacking, custom render passes, SRP Batcher, Forward+ |
| `urp-quality-settings` | URP quality tiers (Low/Medium/High/Ultra), runtime asset swap, auto-detect, adaptive performance |
| `urp-lighting-shadows` | Directional/point/spot lights, shadow cascades, bias tuning, light layers, reflection probes |
| `urp-post-processing` | Bloom, DOF, Motion Blur, SSAO, Tonemapping, Color Grading, Vignette — setup, values, runtime control |
| `audio-mixer-mcp` | AudioMixer exposed parameters, AudioSource routing — configuration via MCP execute_code |
| `srp-batcher-mcp` | SRP Batcher enable/verify, UI Raycast Target audit, post-processing Volume cleanup via MCP |
| `particle-vfx` | ParticleSystem module config, URP particle shaders, VFX pool, VContainer wiring, event-driven playback |
| `urp-volume` | URP Volume MCP skill — `manage_graphics` volume_* actions, global/local Volume setup, VolumeProfile, effect overrides |

### Tooling (`skills/web-tooling/`)

| Skill | Covers |
|-------|--------|
| `web-tooling` | Browser-based authoring/editor tools — routes to the three web-tool rule files, file skeleton, new-tool checklist |

### Third-Party (`skills/third-party/` and `skills/plugins/`)

Static pre-built skills. `skills/third-party/` holds folder-based skills (with subdirectories); `skills/plugins/` holds flat `.md` skills plus any skills generated by `/discover`.

All skills under `skills/third-party/`, `skills/plugins/`, `skills/learned/`, and `skills/platform/` are **listed in every session** (path + description) via `auto-loaded-skills.md`, injected at SessionStart (filtered to installed packages). Only the list loads, not the skill bodies — Claude Reads a skill when its description matches. The `auto-load-skills.sh` PostToolUse hook keeps the list in sync whenever `/discover` or `/learn` writes a new skill file. No manual CLAUDE.md edits needed.

**`skills/third-party/`**

| Skill | Covers |
|-------|--------|
| `dotween` | Tween creation, sequences, callbacks, memory management — includes PITFALLS (30+ traps) and LIFETIME (kill strategies) |
| `nsubstitute` | NSubstitute mock setup, argument matchers, received verification |
| `odin-inspector` | Custom attributes, validators, group drawers |
| `textmeshpro` | Font assets, rich text, SDF materials, localization |
| `unitask` | Async patterns, cancellation, `Forget()`, UniTaskVoid — includes PITFALLS (30 traps with source anchors) and CANCELLATION patterns |
| `unity-asmdef` | Assembly definition authoring, references, define constraints |
| `unity-editor-tools` | Custom Editor windows, PropertyDrawers, EditorUtility patterns |
| `unity-uitoolkit` | Editor UI Toolkit — EditorWindow, custom Inspector, PropertyDrawer, UXML/USS. Runtime game UI (Unity 6+) → `ui-toolkit` + `rules/ui-toolkit-runtime.md` |
| `netcode` | NGO 2.x — NetworkBehaviour, RPC, NetworkVariable, Spawn/Despawn, Scene management, VContainer + UniTask integration — 7 sub-docs |
| `probuilder` | In-editor mesh modeling — shape generation, face/edge/vertex ops, UV unwrapping, Boolean ops, bake-to-asset workflow — api.md + integration.md |
| `blender-mcp` | Blender → Unity asset pipeline — the official MCP add-on's raw-socket protocol, the stdio bridge, the Unity-verified FBX export contract, and the pre-flight refusals that replace the hook no binary asset can have |
| `vcontainer` | Scope hierarchy, registration patterns, `IInitializable`/`IDisposable` lifecycle, DI failure diagnosis |

**`skills/plugins/`** (flat `.md` skills + `/discover` output)

| Skill | Covers |
|-------|--------|
| `primetween` | PrimeTween setup, tween API, sequences, and UniTask integration |
| `r3` | R3 (Cysharp) Observable, Subject, ReactiveProperty, and UniTask integration |

#### Discovered Package Skills (`skills/third-party/<pkg>/`)

Generated by `/discover --write`. Each package folder contains `SKILL.md` plus optional split files for large packages. After writing, `/discover` automatically adds/updates the package row in the `## Discovered Packages` table in `skills-index.md` — so future sessions can see what was discovered without re-running the scan.

| File | Covers |
|------|--------|
| `SKILL.md` | Trigger file — When to use, Key APIs summary, links to other files |
| `api.md` | Full API reference + idiomatic code examples |
| `prefabs.md` | Complete prefab list with duplication targets |
| `integration.md` | VContainer / UniTask / IEventBus bridge patterns + Prefab setup workflow |
| `test-strategy.md` | PlayMode test requirements, minimum scene setup, mock strategy |
| `samples.md` | Demo scene analysis — real GameObject/component hierarchy |
| `compliance.md` | Rule violations in the package + recommended fixes — **only written when violations exist** |
| `test-strategy.md` | PlayMode test requirements, minimum scene setup — includes **Mock Requirements** section when singletons detected |

Small packages (< 10 prefabs) use a single `SKILL.md`. Medium packages add `prefabs.md`. Large packages (50+) use the full split.

**Compliance severities:** `MUST-FIX` (blocking hooks will fire), `SHOULD-FIX` (architecture rules), `CONSIDER` (good practice).

**Singleton detection:** `/discover` catches all common singleton variants — `Instance`/`_instance` field, `Current`/`Shared`/`Main`/`Default` static properties, `GetInstance()`, `static readonly new`, and `DontDestroyOnLoad`. Since package code cannot be modified, every singleton finding generates an **Adapter pattern** boilerplate (interface + adapter class + AppScope registration + NSubstitute mock line) rather than a generic "register as IService" note. The `test-strategy.md` `Mock Requirements` section lists exactly which interfaces to mock in PlayMode tests.

---

## Writing New Skills

When adding a new skill under `.claude/skills/`, always include `model-tier` in the frontmatter:

```markdown
---
name: my-skill
description: What this skill does
user-invocable: true
model-tier: light   # light | normal | heavy
---
```

| Tier | Model | Use when |
|------|-------|----------|
| `light` | Haiku | Read-only tasks, formatting, quick summaries |
| `normal` | Sonnet | Code generation, review, debugging |
| `heavy` | Opus | Architecture, planning, creative design |

---

## Hook Audit Log

Every hook execution is logged to `~/.claude/hook-audit.log` as newline-delimited JSON:

```jsonc
{"ts":"2026-05-04T10:22:01Z","hook":"check-vcontainer-singleton","status":"BLOCKED","file":"Games/Concretes/GameManager.cs","project":"my-game"}
{"ts":"2026-05-04T10:22:02Z","hook":"warn-serialization","status":"OK","file":"Games/Concretes/GameManager.cs","project":"my-game"}
```

**Status values:** `OK` — passed · `BLOCKED` — write was stopped (exit 2) · `WARN` — warning logged (exit 0 with output)

```bash
# See all blocked writes today
grep BLOCKED ~/.claude/hook-audit.log | tail -20

# See which hooks fired on a specific file
grep "GameManager.cs" ~/.claude/hook-audit.log

# Count blocks per hook (which rule fires most)
grep BLOCKED ~/.claude/hook-audit.log | jq -r '.hook' | sort | uniq -c | sort -rn
```

The log is capped at 500 lines and rotates automatically. It is global across all projects — the `project` field identifies which project each entry came from.

---

## Manual Setup (Required After `/setup-project`)

`/setup-project` handles most Unity Editor work automatically via MCP (`manage_scene`, `manage_gameobject`, `manage_components`, `manage_build`). Only the following steps require manual action:

**NSubstitute** _(only if Testing=yes)_
1. Download `NSubstitute.dll` from [NuGet](https://www.nuget.org/packages/NSubstitute) — rename `.nupkg` to `.zip`, extract, take `NSubstitute.dll` from `lib/`
2. Place at `Assets/Plugins/NSubstitute/NSubstitute.dll`
3. The `.asmdef` files generated by `/setup-project` already reference it via `precompiledReferences`

**New Input System — Project Settings**
1. Install via Package Manager: `com.unity.inputsystem`
2. Edit → Project Settings → Player → Active Input Handling → `Input System Package (New)` _(Unity restarts — cannot be set via MCP)_
3. Create `Assets/_GameFolders/Input/[ProjectName]Controls.inputactions`
4. Enable "Generate C# Class" in the `.inputactions` inspector

**settings.json hook entries** — Claude cannot edit `settings.json` (blocked by `check-config-protection.sh`), so any newly created hook has to be registered by hand. `settings.json` is tracked in git, so a project derived from this template inherits every registration already in it — this list only ever holds hooks that ship unregistered.

Currently pending: none.

The last entry this list carried was `check-unity-cli.sh`, registered 2026-10-16. The one before it was `check-write-via-bash.sh`, and it stayed here after being registered — found 2026-09-27, when the hook blocked a `cat > Foo.cs` in a session whose README was still calling it pending. A registration is a one-line edit; clearing this list afterwards is the step that gets skipped, and the stale entry is worse than a missing one: it tells a reader a live protection is off, so the next person to "fix" it either duplicates the entry or stops trusting the list. Verify against `settings.json` before adding a name here, and delete the name in the same change that registers it.

When this list does hold a name, it takes this shape — the hook's own block under the matcher it belongs to:

```json
{
  "type": "command",
  "command": "\"$CLAUDE_PROJECT_DIR\"/.claude/hooks/<hook>.sh",
  "timeout": 3,
  "statusMessage": "…"
}
```

`timeout` is in **seconds**, not milliseconds — `3000` would let a hung hook stall the prompt for 50 minutes.
Until that entry exists the hook sits on disk and never runs — registered is the only state in which a hook enforces anything.

To check the whole set at once, diff the hooks on disk against the ones `settings.json` names:

```bash
comm -23 \
  <(find .claude/hooks -maxdepth 1 -name '*.sh' -exec basename {} \; | sort) \
  <(grep -o '\.claude/hooks/[a-z0-9_-]*\.sh' .claude/settings.json | xargs -n1 basename | sort -u)
```

Expect exactly four names: `_lib.sh`, `lib-path-rules.sh`, `lib-gateguard-facts.sh` (libraries other hooks source) and `install-git-hooks.sh` (a setup script). Anything else is a hook that ships unregistered and therefore never fires.

> This check replaced `hook-logger.sh`, deleted 2026-09-27 — a per-hook audit log that nothing ever called, described here and in `hook-profiles.md` as if it ran. It was meant to surface silently-dead hooks, and it could not: **this repo's four recorded hook failures were all hooks that ran and answered wrongly, which an event log records as ordinary `OK` lines.** The one thing it could see — a hook that never ran at all — is what the command above answers deterministically, in one line, without 56 call sites to keep in step. A log of what happened cannot detect a wrong answer; only a test of behaviour can.

> **MCP unavailable?** If Unity Editor is not open or MCP is disconnected when `/setup-project` runs, Step 5d is skipped and a manual checklist is printed for scene creation, AppScope wiring, and Build Settings.

---

## Architecture in a Nutshell

> Full architecture diagrams (pipeline flow, agent pipeline, VContainer scope hierarchy, layer dependencies, hook flow): **[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)**

> Architecture summary (key rules at a glance): **[.claude/docs/architecture-summary.md](.claude/docs/architecture-summary.md)**

```
com.berkterek.framework                  ← UPM package, NOT under Assets/ — see "The framework is
  Events/FrameworkEvents.asmdef            a package" above. Never references game code.
  Logging/FrameworkLogging.asmdef          Each subfolder has its OWN .asmdef, never a root-level one.
  SaveLoadSystems/FrameworkSaveLoadSystems.asmdef
  Editors/FrameworkEditor.asmdef         ← Editor-only; holds the SerializedOps applier

_Framework/                              ← the only part still generated into Assets/
  Installers/IInstaller.cs                 (owns no .asmdef, so it cannot live in the package)

_GameFolders/Scripts/
  Games/
    Abstracts/               ← interfaces and abstract base classes, organized by domain
      Players/
      Enemies/
      ...
    Concretes/               ← ALL concrete classes (pure C# or MonoBehaviour), organized by domain
      Players/
      Enemies/
      Audio/
      ...
    Ecs/                     ← DOTS: Authorings, Components, Systems (if ECS enabled)
  Tests/
    [Project]EditModeTest/
    [Project]PlayModeTest/
  Editors/                   ← Editor-only tools

Arts/
  Materials/               ← all .mat files, organized by domain (never inside Prefabs/)
    Items/
    Environment/
    Characters/
    VFX/
  Shaders/                 ← all .shader and .shadergraph files
  Textures/                ← textures by domain
```

**Key rules:**
- VContainer for DI — no singletons, no service locators
- Each module is a static `[X]Module` class + `IService`, `Service`, `Configuration`, `Events` — no ScriptableObject installers
- `AppScope` never changes — add modules via one line in `AppModules.Install()`
- `AppScope` is `DontDestroyOnLoad` (its `[Setup]` root, in `Awake`); every scene swap is `LoadSceneMode.Single` through `ISceneLoader`; Bootstrap loads once at startup and app-lifetime objects are AppScope's children
- `IEventBus` for cross-module communication — no direct cross-module calls
- `EventBusAccessor` static bridge for ECS ↔ Mono communication (only approved static accessor)
- Provider pattern — Unity API stays in providers inside `Games/Concretes/<Domain>/`, never in service classes
- Every scene GO is a prefab instance; root=logic components, `Body` child=visual components
- `Games/Abstracts/` = interfaces and abstract base classes ONLY — no concrete implementations
- `Games/Concretes/` = ALL concrete classes, both pure C# (MoveHandler, DamageHandler) and MonoBehaviours — organized by domain (Players/, Enemies/, Audio/…), never by layer
- Only valid top-level folders under `Scripts/`: `Games/`, `Tests/`, `Editors/` — never create `Config/`, `GameUnity/`, `Game/` or other folders alongside `Games/`. A fourth folder is legitimate only when it needs its own `.asmdef` (assembly flags are per-assembly, so an assembly boundary is a folder boundary); it must then be declared in `.claude/path-allowlist.txt` **and** added to the table in `rules/architecture.md`. "The hook did not complain" is never a reason — the rule is fail-closed and validated at plan time by `.claude/scripts/validate-plan-paths.sh` — at Step 0b in `/orchestrate` (before SCOPE_GATE), and at the SAVE step in `/create-plan` and `/plan-module` (see Plan-Time Validation)
- Every framework subfolder has its own `.asmdef` — never a single root-level assembly covering all subfolders. Those assemblies come from the `com.berkterek.framework` package and are referenced by name; do not re-create them under `Assets/_Framework/`
- Inspector references on a prefab or ScriptableObject are assigned with the framework's **SerializedOps applier** (`Tools/Framework/Apply Serialized Ops`, driven by MCP `execute_menu_item` over a JSON manifest) — never by writing a throwaway `[InitializeOnLoad]` Editor script, which `check-no-throwaway-editor-script.sh` blocks. Contract: `packages/framework/Editors/SERIALIZED_OPS_MANIFEST.md`
- All prefabs under `_GameFolders/Prefabs/<Domain>/` (`Bootstrap/`, `CoreObjects/`, `Enemies/`, `UI/Canvases/`, `VFX/`, `Environment/`…); shared-base objects use Prefab Variants; all Canvas prefabs are Prefab Variants of `BaseCanvas`
- All material assets (.mat) under `Arts/Materials/<Domain>/` — never inside `Prefabs/`; shader files (.shader / .shadergraph) under `_GameFolders/Arts/Shaders/`; never use Built-in Standard shader in a URP project — use the `unity-shader-dev` agent for shader authoring (automatically routes to HLSL or ShaderGraph based on complexity); use the `unity-particle-designer` agent for particle VFX (`Arts/Materials/VFX/` + `_GameFolders/Prefabs/VFX/` + pooling)
- `AppScope` saved as `Prefabs/Bootstrap/AppScope.prefab`; `EventSystem` and `MainCamera` saved as `Prefabs/CoreObjects/` prefabs — same prefab instance reused across all scenes
- New Input System only — `InputService` (pure C#, pull-based, no tick of any kind) owns `PlayerControls`; per-prefab `InputHandler` routes actions
- No container-driven frame ticks — `ITickable` / `IFixedTickable` are unused; a service needing a frame update exposes `Tick(float)` and its domain's Mono shell forwards `Update`/`FixedUpdate`/`LateUpdate`
- UniTask everywhere — no coroutines, no `async void`, always pass `CancellationToken`
- Addressables for all runtime asset loading — no `Resources.Load`
- NSubstitute + AAA pattern for tests — only interfaces mocked

---

## Distribution as a Claude Code Plugin

This template ships a `.claude-plugin/plugin.json` manifest, making it installable as a Claude Code plugin:

```bash
claude plugin install github:berkterek/unity-claude-ai-template-repo
```

The manifest declares all skills, commands, hooks, and agents so Claude Code discovers them automatically on install. See `.claude-plugin/README.md` for full installation details.

---

## CI Integration — GitHub Actions

Three workflows live under `.github/workflows/` (all on `actions/checkout@v5` / `actions/setup-python@v6`, Node 24). See `.github/workflows/README.md` for full details.

### claude-pr-review.yml — automatic PR review

Runs automatic Claude code review on every pull request that touches Unity source files (`Assets/**`, `.claude/**`, `_GameFolders/**`, `_Framework/**`).

**Setup:**

1. Add your Anthropic API key as a repository secret named `ANTHROPIC_API_KEY`
2. The workflow triggers automatically on PRs — no other configuration required

The reviewer checks architecture rules (VContainer DI, no singletons, IEventBus cross-module communication), Unity-specific patterns (UniTask, New Input System, null safety), and naming conventions.

### hook-tests.yml — hook regression gate

Runs the bats-core suite (`.claude/hooks/tests/`) plus `shellcheck` on every change under `.claude/hooks/` or `.claude/scripts/` (and on changes to its own YAML; `workflow_dispatch` for manual runs). Installs bats with `sudo npm install -g bats` — the runner's `/usr/local` global prefix is not writable by the unprivileged `runner` user, so a plain `npm install -g` fails with `EACCES` (exit 243). A broken or over-broad hook turns the check red instead of silently shipping.

### graph-tests.yml — knowledge-graph harness

Runs `.claude/graph/test/verify-graphify.sh` (jq + Python 3.12 + pinned tree-sitter bindings — six harness tests assert tree-sitter-only output, so the extractor that is optional for a build is required here) on every change under `.claude/graph/` (and its own YAML; `workflow_dispatch`). The harness hard-requires a committed `graph.json` — it does not build one, and `actions/checkout` only delivers tracked files. `.claude/graph/graph.json` is therefore committed alongside `scenes.json` / `prefabs.json`, **not** gitignored.

---

## Project-Specific Files (Not in This Template)

These are generated per-project and should NOT be committed back to this template:

```
.claude/skills/learned/          ← patterns extracted from your specific project
docs/CATCH_UP.md                 ← auto-generated codebase guide (/catch-up)
docs/decisions/                  ← ADRs specific to your game
docs/GDD.md                      ← game design document (/game-idea)
docs/TDD.md                      ← technical design document (/architect)
docs/ROADMAP.md                  ← module roadmap table (/roadmap)
docs/modules/<n>-<name>/         ← per-module plans (/plan-module <n>)
  spec.md                        ← player stories + acceptance criteria
  design.md                      ← contracts, events, file map, risks
  tasks.md                       ← /orchestrate-ready task list with checkboxes
```

Note: `docs/ARCHITECTURE.md`, `docs/SETUP.md`, and `docs/engine-reference/` are part of the template and should be kept.

---

## License

Copyright (c) 2026 Berk Terek — All rights reserved.

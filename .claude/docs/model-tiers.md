# Model Tiers

Model selection happens at **three independent layers**. Don't confuse them:

| Layer | Where set | Controls |
|-------|-----------|----------|
| **1. Session model** | Shell alias (`claude-heavy` etc.) at launch | The model running the slash command / main loop |
| **2. Subagent model** | Agent `.md` frontmatter `model:` | The model a spawned subagent runs on (see Layer 2 rule below) |
| **3. Skill model-tier** | Skill frontmatter `model-tier:` + `model-routing` skill | Suggested tier for a skill's work |

---

## Layer 1 — Session Model

Start your session with the right model for the task:

| Tier | `--model` | Alias | When to use |
|------|-----------|-------|-------------|
| **light** | `haiku` | `claude-light` | Quick tasks: `/dump`, `/five`, `/mermaid`, `/create-changelog`, `/context-prime` |
| **normal** | `sonnet` | `claude-normal` | Balanced work: `/review-code`, `/debug-session`, `/validate`, `/generate-tests`, `/performance-audit`, `/new-module`, `/check-portability`, `/clean-slop`, `/catch-up`, `/learn`, `/search` |
| **heavy** | `opus` | `claude-heavy` | Deep thinking: `/architect`, `/roadmap`, `/plan-module`, `/game-idea`, `/grill-me`, `/refine-gdd`, `/refine-tdd` |

Setup aliases once in your shell profile — see `.claude/aliases.sh`.

**Layer 1 uses the same unversioned strings as Layer 2, and that is the point.** These three were pinned IDs (`claude-opus-5`, `claude-sonnet-5`, `claude-haiku-4-5`) until 2026-10-04, while agent frontmatter has always used the bare aliases. The two layers therefore resolved to **different generations in the same session** — measured: the Director running on Opus 5 while every agent it spawned ran Opus 5.5. Nothing reported this; a pinned ID and an alias look identical at the call site. Only the fallback aliases stay pinned, because naming one specific older generation is their entire job.

> **Holding back a generation is not a cost lever, and this generation inverts the assumption that it is.** Opus 5.5 is **cheaper** than Opus 5 ($4/$20 vs $5/$25 per MTok) and Sonnet 5.5 costs exactly what Sonnet 5 does ($2/$10) — so a "heavy = 5.5, normal = 5" ladder pays *more* for a *weaker* model on the Opus side and buys literally nothing on the Sonnet side. Depth within a tier is tuned with `effort` (below), never by pinning an older version. Re-check the prices before repeating this claim: it is a fact about one generation, not a rule.

### When the Current Model Is Unavailable

There is **no automatic model fallback** in Claude Code, and the API's `fallbacks` parameter does not provide one either — it fires only on safety refusals, and overloads, rate limits, and server errors are returned as-is. Falling back is a manual decision.

| Tier | Primary | Fallback | Last resort |
|------|---------|----------|-------------|
| **heavy** | `opus` | `claude-opus-4-7` | `claude-opus-4-6` |
| **normal** | `sonnet` | `claude-sonnet-4-6` | — |
| **light** | `haiku` | — | — |

**Prefer `/model <id>` inside the running session** over restarting with a fallback alias — it keeps your context, your open plan, and any gate state. Restart only if the session itself is unusable.

Two things that make this actually work:

- **Opus 5 and Sonnet 5 have rate-limit buckets separate from the 4.x pool.** Dropping a generation gives you genuinely fresh headroom; it is not the same quota under a different name.
- **A model switch invalidates the prompt cache** (caches are model-scoped). The first request after switching pays full price for the whole prefix. Switch because you're blocked, not to shave cost.

Match the failure to the fix before reaching for a fallback:

| Symptom | Fallback helps? | Actual fix |
|---|---|---|
| `529 overloaded_error`, sustained | **Yes** | Switch tier, or retry with backoff |
| `429 rate_limit_error` | **Yes** — separate bucket | Wait out `retry-after`, or switch |
| `stop_reason: "refusal"` | Sometimes | A different model has different classifiers; retry there |
| Context window exhausted | No | `/compact`, or `/checkpoint` and start fresh |
| CLI crash / hang | No | Not a model problem — check hooks and MCP connections |

### When to use Claude Fable

**Fable is allowed when the work needs it; it is not a default** (user decision, 2026-12-29). `blender-modeler` and `ui-mockup-designer` run on it permanently, by the user's choice. Their only job is to move that work onto Fable: a main session that is already on Fable does the work itself, with the same skill (`blender-mcp`, `ui-mockup`), because design is iterative and a brief loses what the conversation knows. A main session on any other model spawns the agent. For anything else, choose it per task — a hard one-off session, or an agent spawned with `model: "fable"` — when Opus is not good enough or the user asks for it. Do not make it the default of another agent or command without asking the user.

Why it is not a default tier: it costs 2.5× Opus 5.5 ($10/$50 vs $4/$20 per MTok — and 5× Sonnet 5.5), thinking is always on (the `thinking` parameter is rejected), single requests on hard tasks can run for many minutes, and it requires 30-day data retention. Its advantage is long-horizon *autonomous* execution — overnight refactors, one-shot whole-system builds, no human in the loop.

This project's code pipelines are the opposite shape: every command stops at a Director Gate (`SCOPE_GATE` → `SPARC_GATE` → `QUALITY_GATE` → `COMMIT_GATE`) every few minutes, and every subagent is a narrow, single-task worker. The autonomy Fable is priced for never gets used, and minute-long turns fight the gate rhythm.

For a whole session on Fable, use `/model fable`, or enable the commented-out alias in `.claude/aliases.sh`:

```sh
alias claude-frontier='claude --model fable'
```

---

## Layer 2 — Subagent Model (Lead / Worker / Scanner)

Each agent's `model:` frontmatter follows **role level**, not domain. Orchestration lives in commands and the session — agents do not orchestrate each other.

| Level | Role | Model | Agents |
|-------|------|-------|--------|
| **Lead** | Decides, reviews, critiques, plans architecture | **Opus** | `unity-critic`, `debugger`, `unity-developer`, `reviewer`, `unity-reviewer`, `debate-proposer`, `debate-critic`, `debate-moderator` |
| **Worker** | Executes a defined task (write code/test, build, set up, migrate, fix, lean plan) | **Sonnet** | all others, incl. `coder`, `unity-coder`, `lean-planner`, `tester`, `migrator`, … |
| **Scanner** | Mechanical read-only scan (lint, locate files, pattern-match) | **Haiku** | `unity-scout`, `unity-linter` |
| **Specialist** | Visual design: 3D modelling in Blender, UI/UX mockups | **Fable** | `blender-modeler`, `ui-mockup-designer` |

**Command spawn rule:** every agent spawned inside a command must carry an explicit `model` so it never silently inherits the session model. Pinned examples: `Plan` subagent → `opus`; `Explore` → `haiku`; `/search` action router → `haiku`. The `FORCE_HAIKU_TIER` / `FORCE_OPUS_TIER` flags in `/fix`, `/fix-deep`, `/implement`, `/orchestrate` override worker tier per run.

> Full design: `docs/superpowers/specs/2026-06-24-agent-model-tiers-design.md`. Source-of-truth agent list: `.claude/docs/agents-index.md → ## Model Tier`.

Agent frontmatter uses the aliases `opus` / `sonnet` / `haiku` / `fable`, never a pinned model ID — so Layer 2 tracks whatever those resolve to and needs no edit when Layer 1 moves.

---

## After a Layer 1 Model Bump

Two things to re-check when the aliases point at a newer model — both are prompt-side, not config:

1. **Re-tune `effort` per command.** Effort defaults carried over from a prior model rarely transfer. On Opus 5, `low` and `medium` are unusually strong; sweep down from the `high` default rather than assuming the old setting still fits.
2. **Delete verification scaffolding.** Opus 5 verifies its own work unprompted. Instructions like *"double-check your answer"* or *"add a final verification step"* in agent prompts now cause over-verification with no capability gain — removing them is a delete, not a rewrite. Note this inverts the usual "ask Claude to self-check" advice.

#!/usr/bin/env bash
# ============================================================================
# session-restore.sh — SESSION START HOOK
# Restores prior session state on conversation start. Loads branch context,
# previously modified files, and workflow phase so the agent can resume
# where it left off — especially useful after context compaction or
# across conversation boundaries.
# ============================================================================
# Trigger: SessionStart
# Exit: 0 always (advisory)
# ============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK_PROFILE_LEVEL="standard"
source "${SCRIPT_DIR}/_lib.sh"

# Initialize session start time
date +%s > "${UNITY_HOOK_STATE_DIR}/session-start-time"

# ── Self-heal hook executable bits ──────────────────────────────────────────
# Hook scripts are frequently created at 0644 — editors and the agent's Write
# tool do not set the exec bit — then committed non-executable. Hooks invoked as
# "$CLAUDE_PROJECT_DIR"/.claude/hooks/x.sh require +x, so a missing bit turns a
# blocking guard into a silent no-op (exit 126, treated as pass). Repair every
# SessionStart so enforcement can never be disabled by a lost exec bit alone.
# Idempotent: a no-op once the bits are correct (as they are when committed 100755).
for _hook in "${SCRIPT_DIR}"/*.sh; do
    { [ -f "$_hook" ] && [ ! -x "$_hook" ] && chmod +x "$_hook"; } 2>/dev/null || true
done
unset _hook

# ── Reset the subagent depth counter ────────────────────────────────────────
# A new session has no subagent running, by definition, so 0 is the only correct
# value here. The counter is incremented in agent-start-log.sh (PreToolUse/Agent)
# and decremented in agent-stop-log.sh (PostToolUse/Agent); any spawn whose Stop
# never fires — an agent that errors, is interrupted, or is still running when the
# session ends — leaves the count permanently high. It is monotonic, not
# self-healing (see agent-start-log.sh for the measurement). A leaked count makes
# guard-pipeline-direct-work.sh exit 0 forever: a blocking hook downgraded to a
# no-op with nothing on screen to say so. Resetting here bounds the leak to one
# session.
echo 0 > "${UNITY_HOOK_STATE_DIR}/subagent-depth"
rm -f "${UNITY_HOOK_STATE_DIR}/subagent-depth-pending.jsonl"

# Clear stale gateguard state from previous sessions
rm -f "$UNITY_READS_FILE" "$UNITY_EDITS_FILE" "$UNITY_COST_FILE" "$UNITY_LEARNING_FILE" \
      "${UNITY_HOOK_STATE_DIR}/session-warnings.txt" "${UNITY_HOOK_STATE_DIR}/skills-invoked.txt"

# ── Trim unbounded JSONL audit logs ──────────────────────────────────────────
# subagent-log.jsonl and task-log.jsonl are append-only with no writer-side
# trim (agent-start-log.sh / agent-stop-log.sh / task-completed-log.sh must
# not trim — see CLAUDE.md). Same tail -n 500 pattern as
# instinct-capture.sh:88-92, applied here at SessionStart instead.
_trim_state_file() {
    local f="$1" max="$2"
    [ -f "$f" ] || return 0
    local lines
    lines=$(wc -l < "$f" 2>/dev/null || echo 0)
    if [ "$lines" -gt "$max" ]; then
        tail -n "$max" "$f" > "${f}.tmp" && mv "${f}.tmp" "$f"
    fi
}

_trim_state_file "${UNITY_HOOK_STATE_DIR}/subagent-log.jsonl" 500
_trim_state_file "${UNITY_HOOK_STATE_DIR}/task-log.jsonl" 500

# ── Remove stale graph-health-warned sentinels ──────────────────────────────
# Sentinel is date-keyed (graph-health-warned-YYYY-MM-DD) and re-fires each new
# calendar day; nothing ever removed prior days' sentinels, so they accumulated
# forever. Keep only today's.
_TODAY="$(date -u +%Y-%m-%d 2>/dev/null || echo "")"
for _sentinel in "${UNITY_HOOK_STATE_DIR}"/graph-health-warned-*; do
    [ -e "$_sentinel" ] || continue
    [ "$_sentinel" = "${UNITY_HOOK_STATE_DIR}/graph-health-warned-${_TODAY}" ] && continue
    rm -f "$_sentinel"
done
unset _sentinel _TODAY

# ── Expire every deny-then-allow grant ──────────────────────────────────────
# gateguard.sh, guard-critical-files.sh and check-config-protection.sh all block
# a path once and let the retry through, recording the grant in a *-passed.txt
# file. Nothing expired those files, so a grant survived every later session:
# a file waved through once was waved through forever, and the gate silently
# became one-per-file-per-lifetime instead of one-per-session. Scope them to the
# session that granted them, exactly like gate-cleared below.
rm -f "${UNITY_HOOK_STATE_DIR}/gateguard-facts-passed.txt" \
      "${UNITY_HOOK_STATE_DIR}/gateguard-facts-denied.txt" \
      "${UNITY_HOOK_STATE_DIR}/guard-critical-passed.txt" \
      "${UNITY_HOOK_STATE_DIR}/guard-critical-denied.txt" \
      "${UNITY_HOOK_STATE_DIR}/config-asmdef-passed.txt" \
      "${UNITY_HOOK_STATE_DIR}/config-asmdef-denied.txt"

# Expire every human-approval gate from the previous session. Each is scoped to
# exactly one session: written on user approval, torn down by the pipeline step
# that opened it, bounded by its own TTL, and force-expired here at SessionStart
# as the safety net for a pipeline that was interrupted or errored out.
#
# agent-stop-log.sh does NOT delete these and must not — it once deleted
# gate-cleared when the committer stopped, which tore the gate down mid-pipeline
# in /orchestrate (it commits after every phase and then continues).
#
# sparc-approved was missing from this line. It was invisible only because
# session-save.sh deleted it on every turn-end, which was itself the bug.
#
# codex-reviewed, added 2026-10-04, is the same story a third time: hidden by the
# same per-turn deletion, in the same list, for the same reason. It is not a gate a
# human approves — it is a receipt an agent writes for a LATER turn to read — but it
# belongs here for the identical reason the two above do: the pipeline step that
# wrote it may never reach the step that tears it down.
#
# NOT ON COMPACTION. Claude Code fires SessionStart with source="compact" after
# /compact, so until 2026-09-10 every compaction silently revoked the human's gate
# approval mid-pipeline. Measured twice in one downstream /orchestrate run: the
# next agent spawn was blocked with exit 2, and that block is indistinguishable
# from "the gate was never shown" — so the session re-showed a gate the human had
# already approved. TTL was ruled out (it had expired the first time, not the
# second; guard-gate-cleared.sh rejects a stale gate rather than deleting it), and
# compaction was the only event common to both.
#
# The fix belongs HERE, not in a PreCompact hook: PreCompact runs *before* this,
# so preserving the file there cannot stop this rm, and re-writing it afterwards
# would resurrect gates a pipeline had legitimately torn down. A compaction is not
# a new session — the pipeline, the approval and the human are all still the same.
# "resume" and "clear" are deliberately still cleared: those cross a real session
# boundary, and the TTL is the bound that matters there.
_session_source=""
if [ ! -t 0 ]; then
    _hook_payload=$(cat 2>/dev/null || true)
    _session_source=$(printf '%s' "$_hook_payload" | jq -r '.source // empty' 2>/dev/null || true)
fi

if [ "$_session_source" = "compact" ]; then
    echo "  Kept: gate-cleared / sparc-approved / codex-reviewed (SessionStart source=compact — same session)" >&2
else
    # Approvals are per session: `<name>.<session_id>` (unity_approval_path). Cleared
    # here: the legacy shared `<name>`, this session's own file, and any session's
    # file past its TTL. Kept: another session's fresh file — that pipeline may still
    # be running in a parallel session, and deleting it tore it down mid-run
    # (room-sort, 2026-12-08). Every guard reads only its own session's file anyway.
    _sid=$(printf '%s' "${_hook_payload:-}" | jq -r '.session_id // empty' 2>/dev/null || true)
    # pipeline-override follows the same rule: an override the user granted in an
    # earlier session must not silently release a block in a resumed one, and an
    # unconsumed one must not lie around forever (it had no clear at all before).
    for _approval in gate-cleared sparc-approved codex-reviewed pipeline-override; do
        rm -f "${UNITY_HOOK_STATE_DIR}/${_approval}"
        [ -n "$_sid" ] && rm -f "${UNITY_HOOK_STATE_DIR}/${_approval}.${_sid}"
        for _f in "${UNITY_HOOK_STATE_DIR}/${_approval}".*; do
            [ -e "$_f" ] || continue
            _st=0
            unity_gate_cleared_valid "$_approval" "${_f##*/${_approval}.}" >/dev/null 2>&1 || _st=$?
            [ "$_st" -eq 0 ] || rm -f "$_f"
        done
    done
fi

# ── Awareness net 1 — rule + skill index ────────────────────────────────────
# Path-scoped rules (.claude/rules/*.md with `paths:`) are not in context until a
# matching file is touched, and /compact drops them again. Without this, a session
# plans against rules it does not know exist. The index (what each scoped rule and
# reference skill governs, and when to Read it) is injected on EVERY SessionStart
# source, compact included — the same shape obra/superpowers uses for its
# bootstrap. It must stay above every early `exit 0` below, or a session with no
# saved state would start without it.
# Stdout carries ONLY this JSON; everything else in this script goes to stderr.
# Spec: docs/superpowers/specs/2026-10-08-instruction-loading-design.md
RULE_INDEX_FILE="${UNITY_RULE_INDEX_FILE:-${SCRIPT_DIR}/../docs/rule-index.md}"
SKILL_INDEX_FILE="${UNITY_SKILL_INDEX_FILE:-${SCRIPT_DIR}/../docs/auto-loaded-skills.md}"

# A skill for a package this Unity project does not have is left out of the
# injected index, so a session never reads the DOTween skill in a PrimeTween
# project. The index file itself is untouched. Fail-open: no manifest (this
# template repo itself) or a skill with no package marker → the line is kept,
# because a hidden skill that was needed costs more than one extra line.
_unity_folder="$(jq -r '.unity_project_folder // "."' "${SCRIPT_DIR}/../project-features.json" 2>/dev/null || true)"
PACKAGE_MANIFEST="${UNITY_PACKAGE_MANIFEST:-${SCRIPT_DIR}/../../${_unity_folder:-.}/Packages/manifest.json}"
unset _unity_folder

# pkg:<id> = UPM id in manifest.json; dir:<path> = Asset Store import under the Unity project.
_skill_package_markers() {
    case "$1" in
        *skills/third-party/netcode/*)        echo "pkg:com.unity.netcode.gameobjects" ;;
        *skills/third-party/probuilder/*)     echo "pkg:com.unity.probuilder" ;;
        *skills/third-party/textmeshpro/*)    echo "pkg:com.unity.textmeshpro pkg:com.unity.ugui" ;;
        *skills/third-party/dotween/*)        echo "dir:Assets/Plugins/Demigiant" ;;
        *skills/third-party/odin-inspector/*) echo "dir:Assets/Plugins/Sirenix" ;;
        *skills/plugins/primetween.md*)       echo "pkg:com.kyrylokuzyk.primetween dir:Assets/Plugins/PrimeTween" ;;
        *skills/systems/urp-volume/*)         echo "pkg:com.unity.render-pipelines.universal" ;;
    esac
}

_skill_installed() {
    local marker project_root
    project_root="$(dirname "$(dirname "$PACKAGE_MANIFEST")")"
    for marker in $1; do
        case "$marker" in
            pkg:*) grep -q "\"${marker#pkg:}\"" "$PACKAGE_MANIFEST" && return 0 ;;
            dir:*) [ -d "${project_root}/${marker#dir:}" ] && return 0 ;;
        esac
    done
    return 1
}

_filter_skill_index() {
    local line markers
    if [ ! -f "$PACKAGE_MANIFEST" ]; then
        cat
        return
    fi
    while IFS= read -r line || [ -n "$line" ]; do
        markers="$(_skill_package_markers "$line")"
        if [ -z "$markers" ] || _skill_installed "$markers"; then
            printf '%s\n' "$line"
        fi
    done
}

_index_text=""
[ -f "$RULE_INDEX_FILE" ] && _index_text="$(cat "$RULE_INDEX_FILE")"
if [ -f "$SKILL_INDEX_FILE" ]; then
    _skill_text="$(_filter_skill_index < "$SKILL_INDEX_FILE")"
    # Subagents never receive this SessionStart context; they Read the list at
    # Step 0. The filtered copy is what their prompts point at.
    printf '%s\n' "$_skill_text" > "${UNITY_HOOK_STATE_DIR}/auto-loaded-skills.md"
    _index_text="${_index_text:+${_index_text}

}${_skill_text}"
    unset _skill_text
fi
if [ -n "$_index_text" ]; then
    jq -n --arg idx "$_index_text" \
        '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $idx}}'
fi
unset _index_text

# Prune stale agent worktrees from interrupted sessions.
# When a session is force-killed (Cmd+C, crash, OS kill), the Claude Code process
# never runs worktree cleanup, leaving locked worktrees with dead PIDs permanently.
# We detect these by checking if the locking PID is still alive.
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && git rev-parse --show-toplevel 2>/dev/null)" || true
if [ -n "$REPO_ROOT" ]; then
    WORKTREES_DIR="${REPO_ROOT}/.claude/worktrees"
    GIT_WORKTREES_META="${REPO_ROOT}/.git/worktrees"
    if [ -d "$WORKTREES_DIR" ]; then
        for wt_path in "${WORKTREES_DIR}"/agent-*/; do
            [ -d "$wt_path" ] || continue
            wt_name=$(basename "$wt_path")
            lock_file="${GIT_WORKTREES_META}/${wt_name}/locked"
            if [ -f "$lock_file" ]; then
                pid=$(grep -oE 'pid [0-9]+' "$lock_file" 2>/dev/null | grep -oE '[0-9]+' | head -1 || true)
                if [ -n "$pid" ] && ! kill -0 "$pid" 2>/dev/null; then
                    # >/dev/null too: `branch -D` prints "Deleted branch …" on stdout,
                    # which would corrupt the additionalContext JSON emitted above.
                    git -C "$REPO_ROOT" worktree remove -f -f "$wt_path" >/dev/null 2>&1 || true
                    git -C "$REPO_ROOT" branch -D "worktree-${wt_name}" >/dev/null 2>&1 || true
                    echo "  Pruned stale worktree: ${wt_name} (pid ${pid} dead)" >&2
                fi
            fi
        done
        git -C "$REPO_ROOT" worktree prune >/dev/null 2>&1 || true
    fi
fi

# Check if we have a saved session state
if [ ! -f "$UNITY_SESSION_FILE" ]; then
    exit 0
fi

# Check if the session file is stale using saved_at timestamp (portable, no stat)
TTL_HOURS="${UNITY_SESSION_TTL_HOURS:-4}"
TTL_SECONDS=$((TTL_HOURS * 3600))
SAVED_AT=$(jq -r '.saved_at // empty' "$UNITY_SESSION_FILE" 2>/dev/null)

if [ -n "$SAVED_AT" ]; then
    # Parse ISO8601 date to epoch seconds
    SAVED_EPOCH=$(date -j -f '%Y-%m-%dT%H:%M:%SZ' "$SAVED_AT" +%s 2>/dev/null || date -d "$SAVED_AT" +%s 2>/dev/null || echo 0)
    NOW_EPOCH=$(date +%s)
    FILE_AGE=$((NOW_EPOCH - SAVED_EPOCH))
    if [ "$FILE_AGE" -gt "$TTL_SECONDS" ]; then
        rm -f "$UNITY_SESSION_FILE"
        exit 0
    fi
fi

# Restore session context
BRANCH=$(jq -r '.branch // empty' "$UNITY_SESSION_FILE" 2>/dev/null)
WORKFLOW_PHASE=$(jq -r '.workflow_phase // empty' "$UNITY_SESSION_FILE" 2>/dev/null)
MODIFIED_FILES=$(jq -r '.modified_files // [] | join(", ")' "$UNITY_SESSION_FILE" 2>/dev/null)
LAST_COMMAND=$(jq -r '.last_command // empty' "$UNITY_SESSION_FILE" 2>/dev/null)
PLAN_DESC=$(jq -r '.plan.description // empty' "$UNITY_SESSION_FILE" 2>/dev/null)
PLAN_STEPS=$(jq -r '(.plan.steps // []) | map("\(.status): \(.name)") | join(", ")' "$UNITY_SESSION_FILE" 2>/dev/null)
VERIFY_ITER=$(jq -r '.verification.last_iteration // empty' "$UNITY_SESSION_FILE" 2>/dev/null)
LAST_AGENT=$(jq -r '.agent_context.last_agent // empty' "$UNITY_SESSION_FILE" 2>/dev/null)

CURRENT_BRANCH=$(git branch --show-current 2>/dev/null || echo "")

echo "" >&2
echo "--- Session Restored ---" >&2

if [ -n "$BRANCH" ] && [ "$BRANCH" != "$CURRENT_BRANCH" ]; then
    echo "  Previous branch: $BRANCH (current: $CURRENT_BRANCH)" >&2
elif [ -n "$BRANCH" ]; then
    echo "  Branch: $BRANCH" >&2
fi

if [ -n "$WORKFLOW_PHASE" ]; then
    echo "  Workflow phase: $WORKFLOW_PHASE" >&2
fi

if [ -n "$PLAN_DESC" ]; then
    echo "  Plan: $PLAN_DESC" >&2
fi

if [ -n "$PLAN_STEPS" ]; then
    echo "  Steps: $PLAN_STEPS" >&2
fi

if [ -n "$VERIFY_ITER" ]; then
    echo "  Verification iteration: $VERIFY_ITER" >&2
fi

if [ -n "$LAST_AGENT" ]; then
    echo "  Last agent: $LAST_AGENT" >&2
fi

if [ -n "$MODIFIED_FILES" ]; then
    echo "  Previously modified: $MODIFIED_FILES" >&2
fi

if [ -n "$LAST_COMMAND" ]; then
    echo "  Last command: $LAST_COMMAND" >&2
fi

echo "------------------------" >&2

# Check for checkpoint file (saved by /checkpoint command)
CHECKPOINT_FILE="${UNITY_HOOK_STATE_DIR}/checkpoint.md"
if [ -f "$CHECKPOINT_FILE" ]; then
    echo "" >&2
    echo "*** CHECKPOINT FOUND — Resume from saved context ***" >&2
    cat "$CHECKPOINT_FILE" >&2
    echo "****************************************************" >&2
fi

exit 0

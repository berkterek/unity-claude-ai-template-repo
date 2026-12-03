#!/usr/bin/env bash
# ============================================================================
# task-done.sh — close one /orchestrate task in ONE tool call.
#
# Ticks the task's checkbox in tasks.md and appends VERIFICATION_PASSED +
# TASK_COMPLETED to docs/EVENTS.jsonl.
#
# Why: measured on a downstream project (Nov 2026, 17 /orchestrate runs) the
# main session spent ~15 Bash turns per run appending EVENTS lines and ~15 Edit
# turns ticking tasks.md, each turn re-reading a ~440k context. One call
# replaces 2-4 turns per task.
#
# It never commits — committing stays the committer step's job (and a direct
# `git commit` at depth 0 is blocked by guard-pipeline-direct-work.sh).
#
# Usage:
#   .claude/scripts/task-done.sh <tasks.md> <task-id> [commit-hash|none] [reviewer] [clean|fixed] [note]
#   .claude/scripts/task-done.sh docs/modules/12-x/tasks.md T004 a1b2c3d Codex
#   .claude/scripts/task-done.sh docs/modules/12-x/tasks.md T004,T005,T006 none Claude
#     (comma-separated ids close a whole parallel group)
#   .claude/scripts/task-done.sh docs/modules/12-x/tasks.md T004 a1b2c3d Codex fixed "asmdef ref missing (CS0234)"
#
# Verifier result (5th arg, optional): what the unity-verifier did for this call — `clean` = VERIFIED with no
# fix, `fixed` = ISSUES FOUND and fixed. One VERIFIER_RESULT line per call (a parallel group is one verifier spawn),
# so the catch rate can be counted from EVENTS.jsonl instead of read out of transcripts. 6th arg = a short note
# naming what was fixed. Omit both when no verifier ran.
#
# Exit: 0 = done (prints one line per task) · 1 = usage / task line not found / bad verifier result
#       2 = a task skipped the tester (TESTER_SKIPPED) but is not `Test type: NoTest` — nothing is ticked
# ============================================================================
set -uo pipefail

TASKS="${1:-}"; IDS="${2:-}"; HASH="${3:-none}"; REVIEWER="${4:-}"; VERIFIER="${5:-}"; VNOTE="${6:-}"
if [ -z "$TASKS" ] || [ -z "$IDS" ] || [ ! -f "$TASKS" ]; then
    echo "usage: task-done.sh <tasks.md> <task-id[,task-id...]> [commit-hash|none] [reviewer] [clean|fixed] [note]" >&2
    exit 1
fi
case "$VERIFIER" in
    ""|clean|fixed) ;;
    *) echo "bad verifier result '$VERIFIER' — use clean or fixed" >&2; exit 1 ;;
esac

ROOT="${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"
EVENTS="$ROOT/docs/EVENTS.jsonl"
mkdir -p "$(dirname "$EVENTS")"
TS="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
RC=0

IFS=',' read -r -a ID_LIST <<< "$IDS"

# Tester-skip guard — checked for every id BEFORE anything is ticked or logged (all or nothing).
# A task may skip the tester only when its block says `Test type: NoTest` or `Agent: unity-setup`.
# A TESTER_SKIPPED line for this id after its last TASK_COMPLETED (ids repeat across modules) on a task
# that is neither means its tests were written without the tester and RED was never proven.
# Seen 2026-12-01: an EditMode test + implementation pair closed inside a "NoTest batch".
SKIP_VIOL=0
for ID in "${ID_LIST[@]}"; do
    ID="$(printf '%s' "$ID" | tr -d '[:space:]')"
    [ -z "$ID" ] && continue
    [ -f "$EVENTS" ] || break
    SKIPPED="$(jq -r --arg id "$ID" 'select(.id == $id) | .event' "$EVENTS" 2>/dev/null \
        | awk '$0=="TASK_COMPLETED"{s=0} $0=="TESTER_SKIPPED"{s=1} END{print s+0}')"
    [ "$SKIPPED" = "1" ] || continue
    BLOCK="$(awk -v id="$ID" '
        $0 ~ "^[[:space:]]*- \\[[ xX]\\] " id "([^0-9A-Za-z]|$)" { p = 1; next }
        p && ($0 ~ /^[[:space:]]*- \[[ xX]\] / || /^#/ || /^\*\*Checkpoint/) { exit }
        p { print }' "$TASKS")"
    TTYPE="$(printf '%s\n' "$BLOCK" | grep -ioE 'test type:[[:space:]]*[A-Za-z]+' | head -1 | sed -E 's/^[^:]*:[[:space:]]*//')"
    if printf '%s' "$TTYPE" | grep -qix 'notest' || printf '%s\n' "$BLOCK" | grep -qE 'Agent:[[:space:]]*unity-setup'; then
        continue
    fi
    SKIP_VIOL=$((SKIP_VIOL + 1))
    echo "BLOCKED: $ID — tester was skipped (TESTER_SKIPPED) but its Test type is '${TTYPE:-missing}', not NoTest." >&2
done
if [ "$SKIP_VIOL" -gt 0 ]; then
    echo "  Run Step 1 (tester) for these tasks and prove RED before closing them; a NoTest batch takes NoTest tasks only." >&2
    echo "  Nothing was ticked or logged." >&2
    exit 2
fi

for ID in "${ID_LIST[@]}"; do
    ID="$(printf '%s' "$ID" | tr -d '[:space:]')"
    [ -z "$ID" ] && continue
    # Checkbox line: "- [ ] T004 ..." or "- [x] T004 ..." (any indentation)
    LINE="$(grep -nE "^[[:space:]]*- \[[ xX]\] ${ID}([^0-9A-Za-z]|$)" "$TASKS" | head -1)"
    if [ -z "$LINE" ]; then
        echo "NOT FOUND: $ID has no checkbox line in $TASKS" >&2
        RC=1; continue
    fi
    NUM="${LINE%%:*}"
    TEXT="${LINE#*:}"
    # Title = text after the id, first backticked path stripped, cut at " — "
    TITLE="$(printf '%s' "$TEXT" | sed -E "s/^[[:space:]]*- \[[ xX]\] ${ID}[[:space:]]*//; s/\[[^]]*\][[:space:]]*//g; s/^\`[^\`]*\`[[:space:]]*(—[[:space:]]*)?//; s/[[:space:]]—.*$//" | cut -c1-120)"
    [ -z "$TITLE" ] && TITLE="$ID"

    # Tick (idempotent). Temp file in the same dir, then mv — no partial writes.
    TMP="$(mktemp "${TASKS}.XXXXXX")"
    awk -v n="$NUM" 'NR==n { sub(/- \[ \]/, "- [x]") } { print }' "$TASKS" > "$TMP" && mv "$TMP" "$TASKS"

    jq -cn --arg id "$ID" --arg title "$TITLE" --arg ts "$TS" \
        '{event:"VERIFICATION_PASSED", id:$id, title:$title, timestamp:$ts}' >> "$EVENTS"
    jq -cn --arg id "$ID" --arg title "$TITLE" --arg commit "$HASH" --arg reviewer "$REVIEWER" --arg ts "$TS" \
        '{event:"TASK_COMPLETED", id:$id, title:$title, commit:$commit, reviewer:$reviewer, timestamp:$ts}' >> "$EVENTS"
    echo "done: $ID — $TITLE"
done

if [ -n "$VERIFIER" ]; then
    jq -cn --arg ids "$IDS" --arg result "$VERIFIER" --arg note "$VNOTE" --arg ts "$TS" \
        '{event:"VERIFIER_RESULT", ids:($ids | split(",") | map(gsub("\\s"; ""))), result:$result, note:$note, timestamp:$ts}' >> "$EVENTS"
fi
exit "$RC"

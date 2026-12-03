#!/usr/bin/env bash
# ============================================================================
# validate-plan-executors.sh — PLAN-TIME check: who runs each task.
#
# /orchestrate's main session is the most expensive place to do anything: every
# turn re-reads its whole context (~440k tokens on average). Measured on a
# downstream project (Nov 2026): planners had invented a `[MAIN-SESSION]` tag
# for 22% of all tasks (271 / 1251) — scene, prefab and SO edits, Play Mode
# acceptance runs, "checkpoint: compile + full EditMode + PlayMode, record
# counts" and baseline tasks. The main session then did that work itself
# (Unity MCP 84 calls per run; unity-verifier spawned once in all history).
#
# Rules:
#   1. `[MAIN-SESSION]` (or `Agent: main`) is allowed only on a task whose first
#      backticked path is an `.asmdef` — check-config-protection.sh lets only
#      the Director write one. Scene / prefab / SO / asset work → `Agent:
#      unity-setup`; code → coder / unity-coder.
#   2. No checkpoint / baseline task. /orchestrate's Phase Gate already runs
#      compile + tests (unity-verifier) at each `**Checkpoint:**` line; a
#      Play Mode acceptance check belongs in that Checkpoint line's text.
#   3. A task that names a Unity MCP call (`unity_reflect`, `refresh_unity`,
#      `refresh_assets`, `manage_*`, "MCP") must declare `Agent: unity-setup` or
#      `Agent: unity-coder`. Without an Agent line /orchestrate routes by path,
#      and a pure-C# path goes to `coder`, which has no MCP tools — the step is
#      then skipped silently. Seen 2026-12-01: a name-collision `unity_reflect`
#      check written into an `Abstracts/` enum task, in the same parallel group
#      as the files it was meant to guard.
#   4. A task must not wait for the developer ("developer applies / approves",
#      "explicit approval", "ask the developer"). A subagent cannot ask; it
#      either does the work unapproved or blocks. The decision is taken at the
#      ARCHITECTURE_GATE (record it in design.md) or put in a Checkpoint line.
#
# Usage:   .claude/scripts/validate-plan-executors.sh <plan-dir-or-tasks.md> [...]
# Exit:    0 = OK (prints `checked:` receipt) · 2 = violation(s) · 1 = usage
# ============================================================================
set -uo pipefail

[ $# -ge 1 ] || { echo "usage: validate-plan-executors.sh <plan-dir-or-tasks.md> [...]" >&2; exit 1; }

FILES=()
for arg in "$@"; do
    if [ -d "$arg" ]; then
        [ -f "$arg/tasks.md" ] && FILES+=("$arg/tasks.md")
    elif [ -f "$arg" ]; then
        case "$arg" in *tasks*.md) FILES+=("$arg") ;; esac
    else
        echo "not found: $arg" >&2; exit 1
    fi
done
[ ${#FILES[@]} -gt 0 ] || { echo "no tasks.md under: $*" >&2; exit 1; }

VIOL=0; CHECKED=0
for f in "${FILES[@]}"; do
    while IFS= read -r hit; do
        n="${hit%%:*}"; line="${hit#*:}"
        CHECKED=$((CHECKED + 1))
        id="$(printf '%s' "$line" | sed -E 's/^[[:space:]]*- \[[ xX]\] ([A-Za-z]*[0-9]+[a-z]?).*/\1/')"
        first_path="$(printf '%s' "$line" | grep -oE '`[^`]+`' | head -1 | tr -d '`')"
        body="$(printf '%s' "$line" | sed -E 's/^[^`]*`[^`]*`[[:space:]]*(—|-)?[[:space:]]*//')"

        if printf '%s' "$line" | grep -qiE '\[MAIN-SESSION\]|Agent:[[:space:]]*main\b'; then
            case "$first_path" in
                *.asmdef) ;;
                *)
                    VIOL=$((VIOL + 1))
                    echo "VIOLATION [$VIOL] $f:$n $id — main-session task on '${first_path:-no path}'"
                    echo "    Only an .asmdef task may run in the main session. Scene/prefab/SO/asset →"
                    echo "    'Agent: unity-setup'; code → coder/unity-coder; a Play Mode check → the Checkpoint line."
                    ;;
            esac
        fi
        if printf '%s' "$body" | grep -qiE '^(checkpoint|baseline)\b|record (the )?counts|full (EditMode|PlayMode)'; then
            VIOL=$((VIOL + 1))
            echo "VIOLATION [$VIOL] $f:$n $id — checkpoint/baseline written as a task"
            echo "    /orchestrate's Phase Gate already compiles and runs the suite at every"
            echo "    '**Checkpoint:**' line. Delete the task; put any extra Play Mode check in the Checkpoint text."
        fi
    done < <(grep -nE '^[[:space:]]*- \[[ xX]\] [A-Za-z]*[0-9]+' "$f")

    # Rules 3 + 4 read the whole task block (checkbox line + its indented field lines), because
    # `Agent:` sits on a field line. A heading or a Checkpoint line ends the block.
    while IFS=$'\t' read -r n id kind what agent; do
        VIOL=$((VIOL + 1))
        if [ "$kind" = "MCP" ]; then
            echo "VIOLATION [$VIOL] $f:$n $id — names a Unity MCP call ('$what') but its agent is '$agent'"
            echo "    Only unity-setup / unity-coder have MCP tools; a task routed by path to 'coder' cannot make"
            echo "    the call. Add 'Agent: unity-setup' (or unity-coder), or move the MCP step to a task that has it."
        else
            echo "VIOLATION [$VIOL] $f:$n $id — waits for the developer ('$what')"
            echo "    A subagent cannot ask. Take the decision at the ARCHITECTURE_GATE and record it in design.md,"
            echo "    or put the manual step in a '**Checkpoint:**' line."
        fi
    done < <(awk '
        function scan(s,   l) {
            l = tolower(s)
            if (mcp == "" && match(l, /unity_reflect|refresh_unity|refresh_assets|manage_[a-z_]+|(^|[^a-z])mcp([^a-z]|$)/)) {
                mcp = substr(l, RSTART, RLENGTH); gsub(/[^a-z_]/, "", mcp)
            }
            if (human == "" && match(l, /developer (applies|approves|confirms|decides|must)|explicitly approve|explicit approval|asks? the (developer|user)/))
                human = substr(l, RSTART, RLENGTH)
        }
        function flush() {
            if (id == "") return
            if (mcp != "" && agent != "unity-setup" && agent != "unity-coder")
                print n "\t" id "\tMCP\t" mcp "\t" (agent == "" ? "none (routed by path)" : agent)
            if (human != "") print n "\t" id "\tHUMAN\t" human "\t-"
            id = ""
        }
        /^[[:space:]]*- \[[ xX]\] [A-Za-z]*[0-9]+/ {
            flush(); n = NR; id = $0
            sub(/^[[:space:]]*- \[[ xX]\] /, "", id); sub(/[^A-Za-z0-9].*/, "", id)
            agent = ""; mcp = ""; human = ""; scan($0); next
        }
        /^#/ || /^\*\*Checkpoint/ { flush(); next }
        id != "" {
            if (match($0, /Agent:[[:space:]]*[a-z-]+/)) { agent = substr($0, RSTART, RLENGTH); sub(/Agent:[[:space:]]*/, "", agent) }
            scan($0)
        }
        END { flush() }
    ' "$f")
done

echo ""
echo "--- Plan Executor Validation ---"
echo "files scanned : ${#FILES[@]}"
if [ "$CHECKED" -eq 0 ]; then
    echo "result        : NO TASKS FOUND — this is NOT a pass."
    exit 0
fi
if [ "$VIOL" -gt 0 ]; then
    echo "result        : $VIOL VIOLATION(S) in $CHECKED task(s)."
    exit 2
fi
echo "checked: executors — $CHECKED task(s), no main-session work outside .asmdef, no checkpoint tasks, MCP calls only on MCP agents, no task waits for the developer"
exit 0

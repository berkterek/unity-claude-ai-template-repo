#!/usr/bin/env bash
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# MUST stay at or below guard-reviewer-order.sh's level (standard). That hook
# blocks unity-reviewer until this one writes the marker, so a writer gated
# higher than its reader deadlocks the Codex → unity-reviewer sequence for
# anyone on the default profile with the codex CLI on PATH: the block runs,
# the release never does.
HOOK_PROFILE_LEVEL="standard"   # minimal | standard | strict
source "${SCRIPT_DIR}/_lib.sh"
# ============================================================================
# track-codex-review.sh — PostToolUse hook
#
# When the codex:codex-rescue agent finishes, creates the state marker
# .claude/state/codex-reviewed so guard-reviewer-order.sh allows
# unity-reviewer to run as the secondary pass.
#
# The marker is intentionally NOT auto-deleted — the pipeline committer
# or the next pipeline start should clean it up. This prevents stale state
# from accidentally blocking unity-reviewer across unrelated pipeline runs.
#
# Cleanup: add `rm -f "$(git rev-parse --show-toplevel)"/.claude/state/codex-reviewed`
# at the end of any pipeline command that uses the Codex → unity-reviewer
# review sequence. The path is absolute for the reason given at the write below.
# ============================================================================
# Trigger: PostToolUse on Agent
# Exit:    0 always (tracking only — never blocks)
# ============================================================================

set -euo pipefail

INPUT=$(cat)

TOOL_NAME=$(echo "$INPUT" | jq -r '.tool_name // empty')

if [ "$TOOL_NAME" != "Agent" ]; then
    exit 0
fi

SUBAGENT_TYPE=$(echo "$INPUT" | jq -r '.tool_input.subagent_type // empty')

if [ "$SUBAGENT_TYPE" != "codex:codex-rescue" ]; then
    exit 0
fi

# $UNITY_HOOK_STATE_DIR (resolved absolutely by _lib.sh), never a relative
# `.claude/state`. A hook's cwd is whatever the tool call ran in — for a
# subagent that is not the repo root, so a relative write drops the marker in
# some arbitrary subtree while guard-reviewer-order.sh reads the absolute path.
# The observable failure is not a stray folder: it is that Codex demonstrably
# ran and the next unity-reviewer spawn is blocked anyway, because the writer
# and the reader are looking at two different places.
# Stamped with the session, so a parallel session's reviewer is not released by it.
unity_write_approval "codex-reviewed" "$(echo "$INPUT" | jq -r '.session_id // empty')"

exit 0

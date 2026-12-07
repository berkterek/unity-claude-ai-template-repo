#!/usr/bin/env bats
# The depth counter this hook reads LEAKS (see agent-start-log.sh). These tests
# pin the resolution direction: for THIS hook a doubtful count must resolve toward
# ENFORCING, i.e. be read as 0. gateguard.sh and check-config-protection.sh pin the
# opposite direction, because there 0 is the permissive value.

setup() {
    export UNITY_HOOK_STATE_DIR="$(mktemp -d)"
    HOOK=".claude/hooks/guard-pipeline-direct-work.sh"
    cd "$BATS_TEST_DIRNAME/../../.." || exit 1
    touch "$UNITY_HOOK_STATE_DIR/gate-cleared"   # a gate is open in every test
    EDIT_PAYLOAD='{"tool_name":"Write","tool_input":{"file_path":"_GameFolders/Scripts/Games/Concretes/Players/PlayerService.cs"}}'
}

teardown() {
    rm -rf "$UNITY_HOOK_STATE_DIR"
}

@test "blocks a direct script edit while a gate is open and no agent runs" {
    echo 0 > "$UNITY_HOOK_STATE_DIR/subagent-depth"
    run bash -c "echo '$EDIT_PAYLOAD' | bash $HOOK"
    [ "$status" -eq 2 ]
}

@test "allows the edit while a subagent is genuinely running" {
    echo 1 > "$UNITY_HOOK_STATE_DIR/subagent-depth"
    run bash -c "echo '$EDIT_PAYLOAD' | bash $HOOK"
    [ "$status" -eq 0 ]
}

@test "a STALE depth count is read as 0, so the hook enforces again" {
    # A leaked count made this hook exit 0 forever — blocking downgraded to a no-op
    # with nothing on screen to say so. Measured in a derived project: the counter
    # sat at 12 while no agent ran.
    local depth="$UNITY_HOOK_STATE_DIR/subagent-depth"
    echo 12 > "$depth"
    touch -t 200001010000 "$depth"
    run bash -c "echo '$EDIT_PAYLOAD' | bash $HOOK"
    [ "$status" -eq 2 ]
}

@test "an old depth file is NOT stale while a spawn's fallback window is open" {
    # A coder running longer than 15 minutes touches no depth state; its open
    # fallback entry is what says it is still running (word-soda 04, 2026-11-19).
    local depth="$UNITY_HOOK_STATE_DIR/subagent-depth"
    echo 1 > "$depth"
    touch -t 200001010000 "$depth"
    echo "{\"not_before\":$(( $(date +%s) + 600 )),\"key\":\"S1::T053\",\"agent_type\":\"coder\"}" \
        > "$UNITY_HOOK_STATE_DIR/subagent-depth-pending.jsonl"
    run bash -c "echo '$EDIT_PAYLOAD' | bash $HOOK"
    [ "$status" -eq 0 ]
}

@test "a FRESH non-zero depth is still trusted — staleness must not block real agents" {
    local depth="$UNITY_HOOK_STATE_DIR/subagent-depth"
    echo 2 > "$depth"
    run bash -c "echo '$EDIT_PAYLOAD' | bash $HOOK"
    [ "$status" -eq 0 ]
}

@test "no open gate means nothing to guard, whatever the depth is" {
    rm -f "$UNITY_HOOK_STATE_DIR/gate-cleared"
    echo 0 > "$UNITY_HOOK_STATE_DIR/subagent-depth"
    run bash -c "echo '$EDIT_PAYLOAD' | bash $HOOK"
    [ "$status" -eq 0 ]
}

@test "blocks a direct git commit while a gate is open" {
    echo 0 > "$UNITY_HOOK_STATE_DIR/subagent-depth"
    run bash -c "echo '{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"git commit -m wip\"}}' | bash $HOOK"
    [ "$status" -eq 2 ]
}

@test "the pipeline-override valve is consumed once and then allows through" {
    echo 0 > "$UNITY_HOOK_STATE_DIR/subagent-depth"
    echo "user approved skipping the pipeline for this one-line fix" > "$UNITY_HOOK_STATE_DIR/pipeline-override"
    run bash -c "echo '$EDIT_PAYLOAD' | bash $HOOK"
    [ "$status" -eq 0 ]
    [ ! -e "$UNITY_HOOK_STATE_DIR/pipeline-override" ]   # consumed, not reusable
    run bash -c "echo '$EDIT_PAYLOAD' | bash $HOOK"
    [ "$status" -eq 2 ]
}

@test "a call carrying agent_id is a subagent's — allowed even when depth reads 0" {
    # Background agents read the leaky counter as 0 and were blocked as the Director
    # (room-sort, 2026-12-08). The payload's agent_id is the direct signal.
    echo 0 > "$UNITY_HOOK_STATE_DIR/subagent-depth"
    run bash -c "echo '{\"tool_name\":\"Write\",\"agent_id\":\"a1\",\"tool_input\":{\"file_path\":\"_GameFolders/Scripts/Games/Concretes/Players/PlayerService.cs\"}}' | bash $HOOK"
    [ "$status" -eq 0 ]
}

@test "the override is NOT consumed by a call that would not be blocked" {
    # Any Bash call (tree, git status) used to eat the one-shot override before the
    # call that actually needed it (room-sort, 2026-12-08).
    echo 0 > "$UNITY_HOOK_STATE_DIR/subagent-depth"
    echo "user approved" > "$UNITY_HOOK_STATE_DIR/pipeline-override"
    run bash -c "echo '{\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"git status\"}}' | bash $HOOK"
    [ "$status" -eq 0 ]
    run bash -c "echo '{\"tool_name\":\"Write\",\"tool_input\":{\"file_path\":\"docs/notes.md\"}}' | bash $HOOK"
    [ "$status" -eq 0 ]
    [ -e "$UNITY_HOOK_STATE_DIR/pipeline-override" ]
}

@test "another session's gate does not block this session's own commit" {
    # Two sessions in one folder: B's gate blocked A's git commit (room-sort, 2026-12-08)
    echo 0 > "$UNITY_HOOK_STATE_DIR/subagent-depth"
    rm -f "$UNITY_HOOK_STATE_DIR/gate-cleared"
    touch "$UNITY_HOOK_STATE_DIR/gate-cleared.B"
    run bash -c "echo '{\"tool_name\":\"Bash\",\"session_id\":\"A\",\"tool_input\":{\"command\":\"git commit -m x\"}}' | bash $HOOK"
    [ "$status" -eq 0 ]
}

@test "two sessions with open gates each block only their own direct commit" {
    # The later writer used to overwrite the earlier one's shared gate file
    echo 0 > "$UNITY_HOOK_STATE_DIR/subagent-depth"
    rm -f "$UNITY_HOOK_STATE_DIR/gate-cleared"
    touch "$UNITY_HOOK_STATE_DIR/gate-cleared.A" "$UNITY_HOOK_STATE_DIR/gate-cleared.B"
    run bash -c "echo '{\"tool_name\":\"Bash\",\"session_id\":\"A\",\"tool_input\":{\"command\":\"git commit -m x\"}}' | bash $HOOK"
    [ "$status" -eq 2 ]
    run bash -c "echo '{\"tool_name\":\"Bash\",\"session_id\":\"B\",\"tool_input\":{\"command\":\"git commit -m x\"}}' | bash $HOOK"
    [ "$status" -eq 2 ]
    run bash -c "echo '{\"tool_name\":\"Bash\",\"session_id\":\"C\",\"tool_input\":{\"command\":\"git commit -m x\"}}' | bash $HOOK"
    [ "$status" -eq 0 ]
}

@test "a leftover legacy shared gate does not block a session that knows its id" {
    # setup() leaves the legacy shared gate-cleared in place; no session's own gate exists
    echo 0 > "$UNITY_HOOK_STATE_DIR/subagent-depth"
    run bash -c "echo '{\"tool_name\":\"Bash\",\"session_id\":\"A\",\"tool_input\":{\"command\":\"git commit -m x\"}}' | bash $HOOK"
    [ "$status" -eq 0 ]
}

@test "this session's own gate still blocks its direct commit" {
    echo 0 > "$UNITY_HOOK_STATE_DIR/subagent-depth"
    rm -f "$UNITY_HOOK_STATE_DIR/gate-cleared"
    touch "$UNITY_HOOK_STATE_DIR/gate-cleared.A"
    run bash -c "echo '{\"tool_name\":\"Bash\",\"session_id\":\"A\",\"tool_input\":{\"command\":\"git commit -m x\"}}' | bash $HOOK"
    [ "$status" -eq 2 ]
}

@test "a session-keyed override is used only by its own session" {
    echo 0 > "$UNITY_HOOK_STATE_DIR/subagent-depth"
    rm -f "$UNITY_HOOK_STATE_DIR/gate-cleared"
    touch "$UNITY_HOOK_STATE_DIR/gate-cleared.A"
    echo "user approved" > "$UNITY_HOOK_STATE_DIR/pipeline-override.B"
    # A's blocked call must not consume B's override
    run bash -c "echo '{\"tool_name\":\"Bash\",\"session_id\":\"A\",\"tool_input\":{\"command\":\"git commit -m x\"}}' | bash $HOOK"
    [ "$status" -eq 2 ]
    [ -e "$UNITY_HOOK_STATE_DIR/pipeline-override.B" ]
    # A's own override is consumed once
    echo "user approved" > "$UNITY_HOOK_STATE_DIR/pipeline-override.A"
    run bash -c "echo '{\"tool_name\":\"Bash\",\"session_id\":\"A\",\"tool_input\":{\"command\":\"git commit -m x\"}}' | bash $HOOK"
    [ "$status" -eq 0 ]
    [ ! -e "$UNITY_HOOK_STATE_DIR/pipeline-override.A" ]
}

@test "a main-session payload ignores a depth counter raised by another session" {
    # B's running subagent raised the shared counter; A's main session must still be
    # treated as the Director — before, any depth > 0 let A's direct commit through.
    echo 3 > "$UNITY_HOOK_STATE_DIR/subagent-depth"
    rm -f "$UNITY_HOOK_STATE_DIR/gate-cleared"
    touch "$UNITY_HOOK_STATE_DIR/gate-cleared.A"
    run bash -c "echo '{\"tool_name\":\"Bash\",\"session_id\":\"A\",\"tool_input\":{\"command\":\"git commit -m x\"}}' | bash $HOOK"
    [ "$status" -eq 2 ]
}

@test "the override is NOT consumed by a subagent's call" {
    echo 1 > "$UNITY_HOOK_STATE_DIR/subagent-depth"
    echo "user approved" > "$UNITY_HOOK_STATE_DIR/pipeline-override"
    run bash -c "echo '$EDIT_PAYLOAD' | bash $HOOK"
    [ "$status" -eq 0 ]
    [ -e "$UNITY_HOOK_STATE_DIR/pipeline-override" ]
}

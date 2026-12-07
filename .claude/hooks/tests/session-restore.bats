#!/usr/bin/env bats

setup() {
    export UNITY_HOOK_STATE_DIR="$(mktemp -d)"
    HOOK=".claude/hooks/session-restore.sh"
    cd "$BATS_TEST_DIRNAME/../../.." || exit 1
}

teardown() {
    rm -rf "$UNITY_HOOK_STATE_DIR"
    # Safety net: the self-heal test intentionally strips an exec bit. If an
    # assertion fails mid-test, restore it so the working tree is never left dirty.
    chmod +x .claude/hooks/check-time-scale.sh 2>/dev/null || true
}

@test "session-restore deletes gate-cleared on session start" {
    touch "$UNITY_HOOK_STATE_DIR/gate-cleared"
    run bash $HOOK < /dev/null
    [ "$status" -eq 0 ]
    [ ! -e "$UNITY_HOOK_STATE_DIR/gate-cleared" ]
}

@test "session-restore KEEPS a fresh gate owned by another session" {
    # A parallel session's pipeline must survive this session starting (room-sort, 2026-12-08)
    touch "$UNITY_HOOK_STATE_DIR/gate-cleared.B"
    run bash $HOOK <<< '{"hook_event_name":"SessionStart","source":"startup","session_id":"A"}'
    [ "$status" -eq 0 ]
    [ -e "$UNITY_HOOK_STATE_DIR/gate-cleared.B" ]
}

@test "session-restore KEEPS another session's fresh approvals, clears its own and the legacy ones" {
    touch "$UNITY_HOOK_STATE_DIR/sparc-approved.B" "$UNITY_HOOK_STATE_DIR/codex-reviewed.B" \
          "$UNITY_HOOK_STATE_DIR/gate-cleared.A" "$UNITY_HOOK_STATE_DIR/gate-cleared"
    run bash $HOOK <<< '{"hook_event_name":"SessionStart","source":"startup","session_id":"A"}'
    [ "$status" -eq 0 ]
    [ -e "$UNITY_HOOK_STATE_DIR/sparc-approved.B" ]
    [ -e "$UNITY_HOOK_STATE_DIR/codex-reviewed.B" ]
    [ ! -e "$UNITY_HOOK_STATE_DIR/gate-cleared.A" ]
    [ ! -e "$UNITY_HOOK_STATE_DIR/gate-cleared" ]
}

@test "session-restore clears this session's and legacy overrides, keeps another session's fresh one" {
    echo "approved" > "$UNITY_HOOK_STATE_DIR/pipeline-override"
    echo "approved" > "$UNITY_HOOK_STATE_DIR/pipeline-override.A"
    echo "approved" > "$UNITY_HOOK_STATE_DIR/pipeline-override.B"
    echo "approved" > "$UNITY_HOOK_STATE_DIR/pipeline-override.C"
    touch -t 200001010000 "$UNITY_HOOK_STATE_DIR/pipeline-override.C"
    run bash $HOOK <<< '{"hook_event_name":"SessionStart","source":"resume","session_id":"A"}'
    [ "$status" -eq 0 ]
    [ ! -e "$UNITY_HOOK_STATE_DIR/pipeline-override" ]
    [ ! -e "$UNITY_HOOK_STATE_DIR/pipeline-override.A" ]
    [ -e "$UNITY_HOOK_STATE_DIR/pipeline-override.B" ]
    [ ! -e "$UNITY_HOOK_STATE_DIR/pipeline-override.C" ]
}

@test "session-restore deletes a STALE gate owned by another session" {
    touch -t 200001010000 "$UNITY_HOOK_STATE_DIR/gate-cleared.B"
    run bash $HOOK <<< '{"hook_event_name":"SessionStart","source":"startup","session_id":"A"}'
    [ "$status" -eq 0 ]
    [ ! -e "$UNITY_HOOK_STATE_DIR/gate-cleared.B" ]
}

@test "session-restore KEEPS gate-cleared when SessionStart source is compact" {
    # A compaction is not a new session — the pipeline and the human approval both
    # survive it. Deleting here revoked an approved gate mid-/orchestrate.
    touch "$UNITY_HOOK_STATE_DIR/gate-cleared" "$UNITY_HOOK_STATE_DIR/sparc-approved"
    run bash $HOOK <<< '{"hook_event_name":"SessionStart","source":"compact"}'
    [ "$status" -eq 0 ]
    [ -e "$UNITY_HOOK_STATE_DIR/gate-cleared" ]
    [ -e "$UNITY_HOOK_STATE_DIR/sparc-approved" ]
}

# codex-reviewed joined the SessionStart clear on 2026-10-04, when session-save.sh
# stopped deleting it at every turn-end. Without a clear here the marker outlives
# the session that earned it; with a clear but no TTL it would outlive the pipeline.
# Both halves are required — these two pin the SessionStart half.
@test "session-restore KEEPS codex-reviewed when SessionStart source is compact" {
    touch "$UNITY_HOOK_STATE_DIR/codex-reviewed"
    run bash $HOOK <<< '{"hook_event_name":"SessionStart","source":"compact"}'
    [ "$status" -eq 0 ]
    [ -e "$UNITY_HOOK_STATE_DIR/codex-reviewed" ]
}

@test "session-restore deletes codex-reviewed for a real session boundary" {
    for src in startup resume clear; do
        touch "$UNITY_HOOK_STATE_DIR/codex-reviewed"
        run bash $HOOK <<< "{\"source\":\"$src\"}"
        [ "$status" -eq 0 ]
        [ ! -e "$UNITY_HOOK_STATE_DIR/codex-reviewed" ]
    done
}

@test "session-restore still deletes gate-cleared for a real session boundary" {
    for src in startup resume clear; do
        touch "$UNITY_HOOK_STATE_DIR/gate-cleared"
        run bash $HOOK <<< "{\"source\":\"$src\"}"
        [ "$status" -eq 0 ]
        [ ! -e "$UNITY_HOOK_STATE_DIR/gate-cleared" ]
    done
}

@test "session-restore fails closed on a payload it cannot parse" {
    # An unreadable source must never be treated as compact — that would keep a
    # stale approval alive across a genuine session boundary.
    touch "$UNITY_HOOK_STATE_DIR/gate-cleared"
    run bash $HOOK <<< 'not json at all'
    [ "$status" -eq 0 ]
    [ ! -e "$UNITY_HOOK_STATE_DIR/gate-cleared" ]
}

@test "session-restore is safe when gate-cleared is already absent" {
    rm -f "$UNITY_HOOK_STATE_DIR/gate-cleared"
    run bash $HOOK < /dev/null
    [ "$status" -eq 0 ]
}

@test "session-restore writes session-start-time" {
    run bash $HOOK < /dev/null
    [ "$status" -eq 0 ]
    [ -f "$UNITY_HOOK_STATE_DIR/session-start-time" ]
}

@test "session-restore resets a leaked subagent-depth counter to 0" {
    # The counter is monotonic, not self-healing: any spawn whose PostToolUse Stop
    # never fires leaves it high forever, and a high count makes
    # guard-pipeline-direct-work.sh exit 0 — a blocking hook silently no-op'd.
    echo 12 > "$UNITY_HOOK_STATE_DIR/subagent-depth"
    run bash $HOOK < /dev/null
    [ "$status" -eq 0 ]
    [ "$(cat "$UNITY_HOOK_STATE_DIR/subagent-depth")" -eq 0 ]
}

@test "session-restore expires every deny-then-allow grant" {
    # Without this a file waved through once was waved through forever: the gates
    # became one-per-file-per-lifetime instead of one-per-session.
    for f in gateguard-facts-passed gateguard-facts-denied \
             guard-critical-passed guard-critical-denied \
             config-asmdef-passed config-asmdef-denied; do
        echo "/some/File.cs" > "$UNITY_HOOK_STATE_DIR/${f}.txt"
    done
    run bash $HOOK < /dev/null
    [ "$status" -eq 0 ]
    for f in gateguard-facts-passed gateguard-facts-denied \
             guard-critical-passed guard-critical-denied \
             config-asmdef-passed config-asmdef-denied; do
        [ ! -e "$UNITY_HOOK_STATE_DIR/${f}.txt" ]
    done
}

@test "session-restore self-heals a hook missing its exec bit" {
    local target=".claude/hooks/check-time-scale.sh"
    chmod 644 "$target"
    [ ! -x "$target" ]              # precondition: bit is gone
    run bash $HOOK < /dev/null
    [ "$status" -eq 0 ]
    [ -x "$target" ]               # session-restore restored it
}

# ── Unbounded state file growth (regression) ────────────────────────────────
# Several writers accumulate lines forever with no trim, unlike
# instinct-capture.sh's tail -n 500 pattern (instinct-capture.sh:88-92).
# session-restore.sh is expected to apply the same trim at SessionStart.

@test "session-restore trims subagent-log.jsonl to 500 lines" {
    for i in $(seq 1 600); do echo "line-$i"; done > "$UNITY_HOOK_STATE_DIR/subagent-log.jsonl"
    run bash $HOOK < /dev/null
    [ "$status" -eq 0 ]
    [ "$(wc -l < "$UNITY_HOOK_STATE_DIR/subagent-log.jsonl" | tr -d ' ')" -eq 500 ]
}

@test "session-restore trim on subagent-log.jsonl keeps the newest lines" {
    for i in $(seq 1 600); do echo "line-$i"; done > "$UNITY_HOOK_STATE_DIR/subagent-log.jsonl"
    run bash $HOOK < /dev/null
    [ "$status" -eq 0 ]
    [ "$(head -n 1 "$UNITY_HOOK_STATE_DIR/subagent-log.jsonl")" = "line-101" ]
    [ "$(tail -n 1 "$UNITY_HOOK_STATE_DIR/subagent-log.jsonl")" = "line-600" ]
}

@test "session-restore leaves subagent-log.jsonl under the threshold untouched" {
    for i in $(seq 1 400); do echo "line-$i"; done > "$UNITY_HOOK_STATE_DIR/subagent-log.jsonl"
    run bash $HOOK < /dev/null
    [ "$status" -eq 0 ]
    [ "$(wc -l < "$UNITY_HOOK_STATE_DIR/subagent-log.jsonl" | tr -d ' ')" -eq 400 ]
    [ "$(head -n 1 "$UNITY_HOOK_STATE_DIR/subagent-log.jsonl")" = "line-1" ]
    [ "$(tail -n 1 "$UNITY_HOOK_STATE_DIR/subagent-log.jsonl")" = "line-400" ]
}

@test "session-restore trims task-log.jsonl to 500 lines" {
    for i in $(seq 1 600); do echo "line-$i"; done > "$UNITY_HOOK_STATE_DIR/task-log.jsonl"
    run bash $HOOK < /dev/null
    [ "$status" -eq 0 ]
    [ "$(wc -l < "$UNITY_HOOK_STATE_DIR/task-log.jsonl" | tr -d ' ')" -eq 500 ]
}

@test "session-restore removes session-warnings.txt" {
    echo "some warning" > "$UNITY_HOOK_STATE_DIR/session-warnings.txt"
    run bash $HOOK < /dev/null
    [ "$status" -eq 0 ]
    [ ! -e "$UNITY_HOOK_STATE_DIR/session-warnings.txt" ]
}

@test "session-restore removes skills-invoked.txt" {
    echo "some-skill" > "$UNITY_HOOK_STATE_DIR/skills-invoked.txt"
    run bash $HOOK < /dev/null
    [ "$status" -eq 0 ]
    [ ! -e "$UNITY_HOOK_STATE_DIR/skills-invoked.txt" ]
}

@test "session-restore removes stale graph-health-warned sentinels but keeps today's" {
    touch "$UNITY_HOOK_STATE_DIR/graph-health-warned-2020-01-01"
    local today
    today="$(date -u +%Y-%m-%d)"
    touch "$UNITY_HOOK_STATE_DIR/graph-health-warned-${today}"
    run bash $HOOK < /dev/null
    [ "$status" -eq 0 ]
    [ ! -e "$UNITY_HOOK_STATE_DIR/graph-health-warned-2020-01-01" ]
    [ -e "$UNITY_HOOK_STATE_DIR/graph-health-warned-${today}" ]
}

@test "session-restore is safe when none of the trimmed/cleared files exist" {
    rm -f "$UNITY_HOOK_STATE_DIR/subagent-log.jsonl" \
          "$UNITY_HOOK_STATE_DIR/task-log.jsonl" \
          "$UNITY_HOOK_STATE_DIR/session-warnings.txt" \
          "$UNITY_HOOK_STATE_DIR/skills-invoked.txt"
    rm -f "$UNITY_HOOK_STATE_DIR"/graph-health-warned-*
    run bash $HOOK < /dev/null
    [ "$status" -eq 0 ]
}

# ── Awareness net 1: rule + skill index on every SessionStart ───────────────
# Path-scoped rules are absent before a matching file is touched and dropped at
# /compact. The index re-enters on every source, compact included.
_index_fixture() {
    export UNITY_RULE_INDEX_FILE="$UNITY_HOOK_STATE_DIR/rule-index.md"
    export UNITY_SKILL_INDEX_FILE="$UNITY_HOOK_STATE_DIR/skills.md"
    printf 'RULE-INDEX-MARKER\n' > "$UNITY_RULE_INDEX_FILE"
    printf 'SKILL-INDEX-MARKER\n' > "$UNITY_SKILL_INDEX_FILE"
}

@test "session-restore emits rule and skill index as additionalContext on startup" {
    _index_fixture
    out=$(bash $HOOK 2>/dev/null <<< '{"hook_event_name":"SessionStart","source":"startup"}')
    echo "$out" | jq -e '.hookSpecificOutput.hookEventName == "SessionStart"'
    echo "$out" | jq -e '.hookSpecificOutput.additionalContext | contains("RULE-INDEX-MARKER")'
    echo "$out" | jq -e '.hookSpecificOutput.additionalContext | contains("SKILL-INDEX-MARKER")'
}

@test "session-restore re-emits the index on compact" {
    _index_fixture
    out=$(bash $HOOK 2>/dev/null <<< '{"hook_event_name":"SessionStart","source":"compact"}')
    echo "$out" | jq -e '.hookSpecificOutput.additionalContext | contains("RULE-INDEX-MARKER")'
}

@test "session-restore stdout is a single valid JSON object (nothing else leaks)" {
    _index_fixture
    out=$(bash $HOOK 2>/dev/null <<< '{"hook_event_name":"SessionStart","source":"startup"}')
    [ "$(echo "$out" | jq -s 'length')" -eq 1 ]
}

# ── Skill index filtered by installed packages ──────────────────────────────
_package_fixture() {
    _index_fixture
    local unity="$UNITY_HOOK_STATE_DIR/unity"
    mkdir -p "$unity/Packages" "$unity/Assets/Plugins/Demigiant"
    printf '{"dependencies":{"com.unity.probuilder":"6.0.0"}}\n' > "$unity/Packages/manifest.json"
    export UNITY_PACKAGE_MANIFEST="$unity/Packages/manifest.json"
    printf '%s\n' \
        '- `.claude/skills/third-party/netcode/SKILL.md` — NETCODE-LINE' \
        '- `.claude/skills/third-party/probuilder/api.md` — PROBUILDER-LINE' \
        '- `.claude/skills/third-party/dotween/SKILL.md` — DOTWEEN-LINE' \
        '- `.claude/skills/third-party/odin-inspector/SKILL.md` — ODIN-LINE' \
        '- `.claude/skills/third-party/vcontainer.md` — VCONTAINER-LINE' \
        > "$UNITY_SKILL_INDEX_FILE"
}

@test "session-restore drops skills whose package is not installed, keeps installed and unmapped ones" {
    _package_fixture
    ctx=$(bash $HOOK 2>/dev/null <<< '{"source":"startup"}' | jq -r '.hookSpecificOutput.additionalContext')
    [[ "$ctx" == *PROBUILDER-LINE* ]]
    [[ "$ctx" == *DOTWEEN-LINE* ]]
    [[ "$ctx" == *VCONTAINER-LINE* ]]
    [[ "$ctx" != *NETCODE-LINE* ]]
    [[ "$ctx" != *ODIN-LINE* ]]
}

@test "session-restore writes the filtered skill list to the state dir for subagents" {
    _package_fixture
    bash $HOOK >/dev/null 2>&1 <<< '{"source":"startup"}'
    grep -q PROBUILDER-LINE "$UNITY_HOOK_STATE_DIR/auto-loaded-skills.md"
    ! grep -q NETCODE-LINE "$UNITY_HOOK_STATE_DIR/auto-loaded-skills.md"
}

@test "session-restore keeps every skill line when the manifest is missing" {
    _package_fixture
    export UNITY_PACKAGE_MANIFEST="$UNITY_HOOK_STATE_DIR/missing/manifest.json"
    ctx=$(bash $HOOK 2>/dev/null <<< '{"source":"startup"}' | jq -r '.hookSpecificOutput.additionalContext')
    [[ "$ctx" == *NETCODE-LINE* ]]
    [[ "$ctx" == *ODIN-LINE* ]]
}

@test "session-restore prints nothing on stdout when no index file exists" {
    export UNITY_RULE_INDEX_FILE="$UNITY_HOOK_STATE_DIR/missing.md"
    export UNITY_SKILL_INDEX_FILE="$UNITY_HOOK_STATE_DIR/missing2.md"
    out=$(bash $HOOK 2>/dev/null <<< '{"hook_event_name":"SessionStart","source":"startup"}')
    [ -z "$out" ]
}

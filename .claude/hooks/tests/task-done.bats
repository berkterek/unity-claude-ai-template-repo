#!/usr/bin/env bats
# task-done.sh — tester-skip guard (2026-12-02) plus the basic tick/log path.

setup() {
    SCRIPT="$BATS_TEST_DIRNAME/../../scripts/task-done.sh"
    export CLAUDE_PROJECT_DIR="$(mktemp -d)"
    mkdir -p "$CLAUDE_PROJECT_DIR/docs"
    EV="$CLAUDE_PROJECT_DIR/docs/EVENTS.jsonl"
    TASKS="$CLAUDE_PROJECT_DIR/tasks.md"
    cat > "$TASKS" <<'EOF'
## Phase 1
- [ ] T001 `A.cs` — interface
  - Test type: NoTest (interface)
- [ ] T002 `B.cs` — compile stub
  - Test type: NoTest (stub; behaviour tested in T003)
- [ ] T003 `BTests.cs` — tests
  - Test type: EditMode
- [ ] T004 `C.prefab` — prefab
  - Agent: unity-setup
- [ ] T005 `D.cs` — no type line
**Checkpoint:** Phase 1
EOF
}

teardown() { rm -rf "$CLAUDE_PROJECT_DIR"; }

skip_ev() { echo "{\"event\":\"TESTER_SKIPPED\",\"id\":\"$1\",\"reason\":\"NoTest\"}" >> "$EV"; }

@test "NoTest tasks with TESTER_SKIPPED close" {
    skip_ev T001; skip_ev T002
    run bash "$SCRIPT" "$TASKS" T001,T002 abc Codex
    [ "$status" -eq 0 ]
    grep -q -- '- \[x\] T001' "$TASKS"
    grep -q -- '- \[x\] T002' "$TASKS"
}

@test "EditMode task skipped in a batch is blocked and nothing is ticked" {
    skip_ev T001; skip_ev T002; skip_ev T003
    run bash "$SCRIPT" "$TASKS" T001,T002,T003 abc Codex
    [ "$status" -eq 2 ]
    [[ "$output" == *"T003"* ]]
    ! grep -q -- '- \[x\]' "$TASKS"
    ! grep -q TASK_COMPLETED "$EV"
}

@test "EditMode task without a skip closes (tester ran)" {
    run bash "$SCRIPT" "$TASKS" T003 abc Codex
    [ "$status" -eq 0 ]
}

@test "unity-setup task with a skip closes" {
    skip_ev T004
    run bash "$SCRIPT" "$TASKS" T004 none Claude
    [ "$status" -eq 0 ]
}

@test "task with no Test type line and a skip is blocked" {
    skip_ev T005
    run bash "$SCRIPT" "$TASKS" T005 none Claude
    [ "$status" -eq 2 ]
}

@test "a skip from an earlier module (before the id's last completion) is ignored" {
    skip_ev T003
    echo '{"event":"TASK_COMPLETED","id":"T003"}' >> "$EV"
    run bash "$SCRIPT" "$TASKS" T003 abc Codex
    [ "$status" -eq 0 ]
}

#!/usr/bin/env bash
# ============================================================================
# _lib.sh — Shared hook library (sourced, not executed)
# Provides kill switches, hook profiles, and shared utilities for all hooks.
#
# Environment variables:
#   DISABLE_UNITY_HOOKS=1          — bypass ALL hooks (exit 0 immediately)
#   DISABLE_HOOK_<NAME>=1          — bypass a specific hook (name uppercased, hyphens→underscores)
#   UNITY_HOOK_MODE=warn           — downgrade blocking hooks to warnings (exit 0 instead of 2)
#   UNITY_HOOK_PROFILE=standard    — hook profile: minimal|standard|strict (default: standard)
#
# Hook profiles control which hooks are active:
#   minimal  — only critical safety hooks (block scene/meta corruption)
#   standard — safety + quality warnings (default)
#   strict   — everything, including gateguard, learning, cost tracking
#
# Usage in hook scripts (add after set -euo pipefail):
#   SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
#   HOOK_PROFILE_LEVEL="standard"   # minimal|standard|strict
#   source "${SCRIPT_DIR}/_lib.sh"
# ============================================================================

# --- Profile levels (numeric for comparison) ---
_profile_to_num() {
    case "$1" in
        minimal)  echo 1 ;;
        standard) echo 2 ;;
        strict)   echo 3 ;;
        *)        echo 2 ;; # default to standard
    esac
}

_ACTIVE_PROFILE="${UNITY_HOOK_PROFILE:-standard}"
_ACTIVE_PROFILE_NUM=$(_profile_to_num "$_ACTIVE_PROFILE")

# If the hook declared a required profile level, check it
if [ -n "${HOOK_PROFILE_LEVEL:-}" ]; then
    _REQUIRED_NUM=$(_profile_to_num "$HOOK_PROFILE_LEVEL")
    if [ "$_REQUIRED_NUM" -gt "$_ACTIVE_PROFILE_NUM" ]; then
        exit 0  # hook's profile level exceeds active profile — skip silently
    fi
fi

# Global kill switch — disable all hooks
if [ "${DISABLE_UNITY_HOOKS:-}" = "1" ]; then
    exit 0
fi

# Per-hook kill switch — derive hook name from caller's filename
_HOOK_BASENAME="$(basename "${BASH_SOURCE[1]}" .sh)"
_HOOK_ENV_NAME="DISABLE_HOOK_$(echo "$_HOOK_BASENAME" | tr '[:lower:]-' '[:upper:]_')"

if [ "${!_HOOK_ENV_NAME:-}" = "1" ]; then
    exit 0
fi

# --- Shared paths ---
# Resolve project-local state directory, falling back to /tmp
#
# CLAUDE_PROJECT_DIR first, git rev-parse as fallback (fixed 2026-08-29).
# Every hook is invoked by the harness as "$CLAUDE_PROJECT_DIR"/.claude/hooks/<script>.sh
# (settings.json), so that variable is proven correct on every single invocation — including
# from inside a spawned subagent's own tool-execution context, where `pwd` is not guaranteed
# to be the repo root. `git rev-parse --show-toplevel` depends on cwd: a subagent whose tool
# calls execute from a different working directory silently resolves to a DIFFERENT git root
# (or none), and this function then falls through to /tmp/unity-claude-hooks — an
# always-fresh, always-zero directory. Every reader of subagent-depth in that subagent's
# process then reads 0 no matter what the main session already incremented it to.
# Root-caused 2026-08-29: guard-pipeline-direct-work.sh blocked real coder/tester subagent
# Writes during /orchestrate because their hook invocations were silently writing to (and
# reading from) this /tmp fallback instead of the repo's real .claude/state/.
_resolve_state_dir() {
    if [ -n "${CLAUDE_PROJECT_DIR:-}" ] && [ -d "$CLAUDE_PROJECT_DIR/.claude/state" ]; then
        echo "$CLAUDE_PROJECT_DIR/.claude/state"
        return
    fi
    local git_root
    git_root="$(git rev-parse --show-toplevel 2>/dev/null)" || true
    if [ -n "$git_root" ] && [ -d "$git_root/.claude/state" ]; then
        echo "$git_root/.claude/state"
    else
        echo "/tmp/unity-claude-hooks"
    fi
}
# Honor pre-set UNITY_HOOK_STATE_DIR (for tests and explicit overrides)
if [ -z "${UNITY_HOOK_STATE_DIR:-}" ]; then
    UNITY_HOOK_STATE_DIR="$(_resolve_state_dir)"
fi
mkdir -p "$UNITY_HOOK_STATE_DIR"

UNITY_SESSION_FILE="${UNITY_HOOK_STATE_DIR}/session.json"
UNITY_READS_FILE="${UNITY_HOOK_STATE_DIR}/gateguard-reads.txt"
UNITY_EDITS_FILE="${UNITY_HOOK_STATE_DIR}/session-edits.txt"
UNITY_COST_FILE="${UNITY_HOOK_STATE_DIR}/session-cost.jsonl"
UNITY_LEARNING_FILE="${UNITY_HOOK_STATE_DIR}/learnings.jsonl"
UNITY_WARNINGS_FILE="${UNITY_HOOK_STATE_DIR}/session-warnings.txt"
UNITY_NOTIFY_EVENT_FILE="${UNITY_HOOK_STATE_DIR}/notify-event.json"

# Instinct system paths (project-scoped, with global layer for promoted instincts)
UNITY_INSTINCTS_DIR="${UNITY_HOOK_STATE_DIR}/instincts"
UNITY_OBSERVATIONS_FILE="${UNITY_INSTINCTS_DIR}/observations.jsonl"

# unity_project_hash — stable identifier for the current project
# Prefers git remote URL (shared across clones); falls back to repo root path.
unity_project_hash() {
    local src
    src="$(git config --get remote.origin.url 2>/dev/null)" || true
    if [ -z "$src" ]; then
        src="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
    fi
    echo "$src" | shasum | awk '{print $1}' | cut -c1-12
}

# --- Shared utilities ---

# unity_hook_block — use instead of exit 2 in blocking hooks
# If UNITY_HOOK_MODE=warn, prints the message as a warning and exits 0
# Otherwise, prints the message and exits 2 (blocking)
unity_hook_block() {
    local message="$1"
    if [ "${UNITY_HOOK_MODE:-}" = "warn" ]; then
        echo "WARNING (downgraded from BLOCKED): $message" >&2
        exit 0
    else
        echo "BLOCKED: $message" >&2
        exit 2
    fi
}

# unity_hook_warn — use for warn-only hooks. Prints to stderr (the channel the
# model sees), then exits 0 (non-blocking). Mirrors unity_hook_block.
unity_hook_warn() {
    echo "WARNING: $1" >&2
    exit 0
}

# should_skip_path — returns 0 (skip the hook) when the path is non-runtime
# project code: Editor tooling, third-party packages, or test code. This is the
# single source of truth for path exclusion — hooks call it instead of
# duplicating ad-hoc `grep -qE "/Editor/"` guards.
should_skip_path() {
    case "$1" in
        */Editor/*|*/editor/*|*/Editors/*|*/editors/*) return 0 ;;
        */Plugins/*|*/ThirdParty/*|*_AssetFolders/*|*PackageCache/*) return 0 ;;
        *EditModeTest/*|*PlayModeTest/*|*Tests/*|*Test/*|*Spec/*) return 0 ;;
    esac
    return 1
}

# unity_monobehaviour_is_justified — reads ALREADY-STRIPPED C# content on stdin
# (caller runs strip_cs_noise once). Returns 0 if the class has a legitimate reason
# to be a MonoBehaviour / touch UnityEngine: a [SerializeField] field OR any Unity
# lifecycle callback. Returns 1 otherwise (Card 0 candidate — should be pure C#).
# NOTE: callback match intentionally broadens check-mono-justification.sh's historical
# exact list to OnTrigger*/OnCollision* prefixes (Enter/Stay/Exit all count) — superset,
# by design.
#
# The list must cover EVERY Unity message that justifies a MonoBehaviour, not just the
# common lifecycle six, because check-no-monobehaviour-in-services.sh uses this function
# as its early-exit escape hatch: a class this function fails to recognise falls through
# to the UnityEngine-leak check and is BLOCKED with exit 2. A missing callback name is
# therefore not stderr noise — it is a legal Controller that cannot be written. Measured
# gap before this list was extended: a Controller whose only callback was OnMouseDown,
# OnValidate, OnDrawGizmos or OnApplicationPause was blocked outright.
#
# Only Unity-OWNED prefixes are broadened (OnMouse*, OnApplication*, OnDrawGizmos*,
# OnParticle*, OnAnimator*, OnTransform*Changed, OnJointBreak*). Deliberately NOT matched:
# - bare `Reset(` — an ordinary method name (pool reset), and matching it would hand the
#   blocking hook's escape hatch to any pure-C# class with a Reset method.
# - a generic `On[A-Z]\w*(` wildcard — that would match `OnScoreChanged`/`OnPointerClick`,
#   silently exempting exactly the Card 0 candidates this function exists to catch.
unity_monobehaviour_is_justified() {
    local stripped; stripped=$(cat)
    if grep -qE "\[SerializeField\]" <<< "$stripped"; then
        return 0
    fi
    if grep -qE "\b(Awake|Start|OnEnable|OnDisable|OnDestroy|Update|FixedUpdate|LateUpdate|OnGUI|OnValidate|OnTrigger[A-Za-z]*|OnCollision[A-Za-z]*|OnMouse[A-Za-z]*|OnApplication[A-Za-z]*|OnDrawGizmos[A-Za-z]*|OnParticle[A-Za-z]*|OnAnimator[A-Za-z]*|OnTransform[A-Za-z]*Changed|OnJointBreak[A-Za-z0-9]*|OnBecame(Visible|Invisible)|OnControllerColliderHit|OnAudioFilterRead|OnPreCull|OnPreRender|OnPostRender|OnRenderObject|OnRenderImage|OnWillRenderObject|OnLevelWasLoaded)\s*\(" <<< "$stripped"; then
        return 0
    fi
    return 1
}

# UNITY_ENGINE_LEAK_RE — word-boundary regex of real Unity engine/scene/asset/input/time API
# symbols that must NOT appear in a pure-C# Tier 3 service/domain file. Presence of ANY one
# means a `using UnityEngine` import is a genuine leak (move to a Provider / *Loader / *Dal /
# *Client). Its ABSENCE means the only UnityEngine surface left is the benign allow-list that
# Tier 3 permits: math value types (Mathf, Vector2/3/4, Quaternion, Color, Rect, Bounds, Ray,
# Plane, Matrix4x4 ...) and Debug logging (solid-oop.md Tier 3 "math types allowed";
# bootstrap-pattern.md Module null-guards legitimately call Debug.LogError).
# Implemented as a forbidden block-list (not a positive allow-list) because bash cannot resolve
# whether a bare identifier belongs to UnityEngine without a compiler — absence of every
# forbidden symbol is the tractable proxy for "only math + Debug remain".
# NOTE: '\bSceneManager\b' does NOT match the namespace 'SceneManagement' (no substring), so a
# service importing 'using UnityEngine.SceneManagement;' purely for the 'Scene' handle type
# (bootstrap-pattern.md Card 6 SceneService) passes; an actual 'SceneManager.LoadScene' call
# is caught. Case-sensitive: type 'Input'/'Camera' matches, local vars 'input'/'_camera' do not.
UNITY_ENGINE_LEAK_RE='\b(SceneManager|Addressables|GameObject|MonoBehaviour|Transform|GetComponent|AddComponent|Instantiate|Destroy|DontDestroyOnLoad|FindObjectOfType|FindFirstObjectByType|FindAnyObjectByType|FindObjectsByType|Physics|Physics2D|Rigidbody|Rigidbody2D|Collider|CharacterController|Raycast|MeshRenderer|SkinnedMeshRenderer|SpriteRenderer|Renderer|Animator|Camera|Material|Shader|ParticleSystem|AudioSource|AudioClip|AudioListener|InputSystem)\b|\b(Time|Application|Screen|Input|Resources|Gizmos)\.'

# unity_subagent_depth — how many subagents are currently on the stack.
#
# Echoes a sanitized integer: 0 when the file is missing, empty, or non-numeric.
# The counter is written by agent-start-log.sh (increment + a fallback decrement
# queued at Start + grace) and subagent-stop-settle.sh (SubagentStop: consumes that
# fallback and decrements at once — see unity_subagent_settle_one)
# and it LEAKS (see agent-start-log.sh for the measurement) — treat the value
# as a hint, never as fact.
#
# Deliberately does NOT apply a staleness rule, because the safe direction is not
# the same for every caller:
#   * A caller that ALLOWS on depth > 0 (guard-pipeline-direct-work.sh) must
#     downgrade a stale count to 0 — that makes it enforce.
#   * A caller that BLOCKS on depth > 0 (gateguard.sh, check-config-protection.sh)
#     must NOT downgrade — doing so would hand a long-running subagent the exact
#     retry-bypass those gates exist to prevent. Nothing touches the depth file
#     while an agent merely runs, so any agent outliving the timeout would look
#     like the Director.
# Each caller layers its own direction on top of this value.
unity_subagent_depth() {
    unity_subagent_apply_pending_decrements
    local depth
    depth=$(cat "${UNITY_HOOK_STATE_DIR}/subagent-depth" 2>/dev/null || echo 0)
    case "$depth" in
        ''|*[!0-9]*) depth=0 ;;
    esac
    echo "$depth"
}

# unity_caller_depth <hook-payload-json> — is THIS tool call running inside a subagent?
# Echoes 1 (subagent) or 0 (main session); use it instead of unity_subagent_depth
# wherever the question is about the caller.
#
# The payload answers it directly: a subagent's tool call carries `agent_id`, the main
# session's does not, and every current payload carries `session_id`. Evidence
# (room-sort, 2026-12-08): graph-nudge-<session>-<agent>.count files are written from
# these two fields — the main session's end in "-main", the background testers that
# guard-pipeline-direct-work.sh had blocked carry their agent ids.
#
# The shared subagent-depth counter is the fallback ONLY for a payload without
# session_id (older runtime, hand-built test payload). It is shared by every session
# in the project and reset by every SessionStart, so as the primary signal it let one
# session's subagents decide another session's checks.
unity_caller_depth() {
    local input="${1:-}" field
    field=$(printf '%s' "$input" | jq -r '.agent_id // empty' 2>/dev/null) || field=""
    if [ -n "$field" ]; then echo 1; return 0; fi
    field=$(printf '%s' "$input" | jq -r '.session_id // empty' 2>/dev/null) || field=""
    if [ -n "$field" ]; then echo 0; return 0; fi
    unity_subagent_depth
}

# unity_write_approval <name> <session_id> — writes this session's approval file
# `<name>.<session_id>` (legacy `<name>` when the session is unknown). Readers use only
# its mtime (unity_gate_cleared_valid) — the content is informational.
unity_write_approval() {
    local f="${UNITY_HOOK_STATE_DIR}/${1}"
    [ -n "${2:-}" ] && f="${f}.${2}"
    mkdir -p "$UNITY_HOOK_STATE_DIR"
    jq -nc --arg s "${2:-}" '{session:$s}' > "$f"
}

# UNITY_SUBAGENT_STOP_GRACE_SECONDS — the FALLBACK window: how long after its Start a
# spawn's decrement applies on its own if no SubagentStop ever arrives for it.
#
# History. 2026-08-29: PostToolUse:Agent was found to fire on the Agent tool's async
# dispatch acknowledgement, not on completion (measured 1-3s vs real 45-54s), so the
# decrement was deferred to Start + 180s. That turned the bug into a timer: every
# subagent running longer than 3 minutes read as depth 0 mid-run and
# guard-pipeline-direct-work.sh blocked its writes (word-soda module 04, 2026-11-19 —
# coders blocked, pipeline-override written per task to get through).
#
# 2026-11-19: the real completion signal is SubagentStop (subagent-stop-settle.sh),
# which consumes this spawn's fallback entry and decrements at once. The fallback only
# matters when SubagentStop does not fire, so it is long: 30 minutes of a possibly
# over-permissive count beats blocking a real coder at minute 4. Tests set 0.
UNITY_SUBAGENT_STOP_GRACE_SECONDS="${UNITY_SUBAGENT_STOP_GRACE_SECONDS:-1800}"

# unity_subagent_schedule_fallback <key> <agent_type> — called by agent-start-log.sh
# right after it increments. Queues this spawn's decrement at now + grace, tagged with
# the spawn's key (session_id::description) so a denial can find it and with its
# agent_type so subagent-stop-settle.sh can prefer the matching spawn.
#
# Skipped when a denial for the same key is already queued (the guard ran before
# this hook): that denial entry is this spawn's decrement, a fallback would be a
# second one. Order-independence is the property worth keeping — hook order inside a
# PreToolUse group is not a contract.
unity_subagent_schedule_fallback() {
    local key="${1:-unknown}" agent_type="${2:-unknown}"
    local pending="${UNITY_HOOK_STATE_DIR}/subagent-depth-pending.jsonl"
    local not_before=$(( $(date +%s) + UNITY_SUBAGENT_STOP_GRACE_SECONDS ))

    unity_subagent_depth_lock
    [ -f "$pending" ] || : > "$pending"
    local denied
    denied=$(jq -rs --arg k "$key" '[.[] | select(.denied_key == $k)] | length' "$pending" 2>/dev/null || echo 0)
    case "$denied" in ''|*[!0-9]*) denied=0 ;; esac
    if [ "$denied" -eq 0 ]; then
        jq -nc --argjson not_before "$not_before" --arg k "$key" --arg t "$agent_type" \
            '{not_before:$not_before, key:$k, agent_type:$t}' >> "$pending"
    fi
    unity_subagent_depth_unlock
}

# unity_subagent_settle_one <agent_type> — called by subagent-stop-settle.sh when a
# subagent really finishes. Removes ONE not-yet-due fallback entry and decrements
# depth immediately. Prefers the oldest entry with the same agent_type, else the
# oldest of any type — the counter is a count, so which spawn's entry is consumed only
# matters for when the leftovers mature, not for the value.
#
# Due entries are left alone: the next unity_subagent_depth() read applies them, and
# consuming one here as well would decrement twice. No entry at all (a SendMessage-
# resumed agent was never counted) → nothing to settle, return 1 so the caller logs it.
#
# Known limit: with no agent id in the queue, a subagent that outlives its own
# fallback window and then stops while another spawn is open consumes THAT spawn's
# entry — the other agent then reads as finished early. Needs a >30-minute subagent
# plus a parallel one; the agent_type preference narrows it further. Keying entries
# on the SubagentStop payload's agent id would close it once the measurement shows
# the field exists.
unity_subagent_settle_one() {
    local agent_type="${1:-unknown}"
    local depth_file="${UNITY_HOOK_STATE_DIR}/subagent-depth"
    local pending="${UNITY_HOOK_STATE_DIR}/subagent-depth-pending.jsonl"
    [ -s "$pending" ] || return 1

    local now idx rest current new
    now=$(date +%s)
    unity_subagent_depth_lock
    idx=$(jq -s --argjson now "$now" --arg t "$agent_type" '
        [to_entries[] | select(.value.key != null and .value.denied_key == null and .value.not_before > $now)]
        | (map(select(.value.agent_type == $t)) + .) | first | .key // empty
    ' "$pending" 2>/dev/null || true)
    if [ -z "$idx" ]; then
        unity_subagent_depth_unlock
        return 1
    fi
    rest=$(jq -c -s --argjson i "$idx" 'del(.[$i]) | .[]' "$pending" 2>/dev/null)
    if [ -n "$rest" ]; then
        printf '%s\n' "$rest" > "$pending"
    else
        : > "$pending"
    fi
    current=$(cat "$depth_file" 2>/dev/null || echo 0)
    case "$current" in ''|*[!0-9]*) current=0 ;; esac
    new=$(( current - 1 ))
    [ "$new" -lt 0 ] && new=0
    echo "$new" > "$depth_file"
    unity_subagent_depth_unlock
    return 0
}

# unity_subagent_fallback_open — true while any spawn's fallback window is still open,
# i.e. a counted subagent has neither reported SubagentStop nor timed out.
# guard-pipeline-direct-work.sh uses it to skip its mtime staleness downgrade: the
# depth file is not touched while an agent merely runs, so a 20-minute coder looked
# stale and got blocked even though its own fallback entry said it was still running.
unity_subagent_fallback_open() {
    local pending="${UNITY_HOOK_STATE_DIR}/subagent-depth-pending.jsonl"
    [ -s "$pending" ] || return 1
    local open
    open=$(jq -s --argjson now "$(date +%s)" \
        '[.[] | select(.key != null and .denied_key == null and .not_before > $now)] | length' \
        "$pending" 2>/dev/null || echo 0)
    case "$open" in ''|*[!0-9]*) open=0 ;; esac
    [ "$open" -gt 0 ]
}

# unity_subagent_note_spawn_denied <session_id> <description> — called by a
# PreToolUse/Agent hook immediately before it exits 2.
#
# Root cause (found 2026-10-04): THIS HARNESS RUNS EVERY HOOK IN A PreToolUse
# GROUP EVEN AFTER ONE EXITS 2. Measured directly — a unity-reviewer spawn
# blocked by guard-reviewer-order.sh still produced a SubagentStart record and
# still took the counter from 2 to 3, with no agent running. So a denied spawn
# leaks +1 forever: agent-start-log.sh increments, and no PostToolUse Stop ever
# arrives to match it, because the Agent tool never ran.
#
# Registration order does not help. agent-start-log.sh is already registered
# last, after all three guards, and still runs. There is also no way for it to
# decide for itself: a PreToolUse hook cannot know whether another hook in its
# group has blocked, or is about to.
#
# So the retraction is scheduled by whoever actually blocked, through the
# existing pending queue, which makes it ORDER-INDEPENDENT — the one property
# worth having here, since hook execution order inside a group is not a
# contract. agent-start-log.sh writes the depth file directly and never calls
# unity_subagent_depth(), so it cannot consume this entry before incrementing;
# the first consumer to ask for the depth applies it, and
# unity_subagent_apply_pending_decrements() floors the result at 0.
#
# Deduplicated on session_id + description — the same pair agent-start-log.sh
# keys retry detection on, deliberately, so the two cannot drift. Two guards
# blocking the SAME spawn (no gate-cleared and no codex receipt, say) must
# retract one increment, not two; without the key they would cancel a
# legitimately running sibling agent's increment instead.
unity_subagent_note_spawn_denied() {
    local sid="${1:-unknown}" desc="${2:-unknown}"
    local pending="${UNITY_HOOK_STATE_DIR}/subagent-depth-pending.jsonl"
    local key="${sid}::${desc}"

    unity_subagent_depth_lock
    [ -f "$pending" ] || : > "$pending"
    local already now
    now=$(date +%s)
    already=$(jq -rs --arg k "$key" '[.[] | select(.denied_key == $k)] | length' "$pending" 2>/dev/null || echo 0)
    case "$already" in ''|*[!0-9]*) already=0 ;; esac
    if [ "$already" -eq 0 ]; then
        # agent-start-log.sh already ran for this spawn → its fallback entry IS the
        # decrement to retract: make the newest one with this key due now and mark it
        # denied. Otherwise queue a denial entry; agent-start-log.sh sees it and skips
        # its fallback. Either order nets exactly one decrement.
        local idx
        idx=$(jq -s --arg k "$key" \
            '[to_entries[] | select(.value.key == $k and .value.denied_key == null)] | last | .key // empty' \
            "$pending" 2>/dev/null || true)
        if [ -n "$idx" ]; then
            local rewritten
            rewritten=$(jq -c -s --argjson i "$idx" --argjson now "$now" --arg k "$key" \
                '.[$i].not_before = $now | .[$i].denied_key = $k | .[]' "$pending" 2>/dev/null)
            [ -n "$rewritten" ] && printf '%s\n' "$rewritten" > "$pending"
        else
            jq -nc --argjson not_before "$now" --arg k "$key" \
                '{not_before:$not_before, denied_key:$k}' >> "$pending"
        fi
    fi
    unity_subagent_depth_unlock
}

# unity_subagent_apply_pending_decrements — applies every scheduled decrement
# whose grace window has elapsed, then drops those entries from the pending
# file. Called lazily by unity_subagent_depth() on every read — there is no
# background timer in a stateless hook system, so "later" means "the next time
# anything asks what the depth is".
#
# Entries are read for .not_before only, so a denial retraction scheduled by
# unity_subagent_note_spawn_denied() (not_before = now, applies on the next
# read) travels the same path as a Stop's deferred decrement. Keep it that way:
# a second queue would need its own locking and its own floor.
unity_subagent_apply_pending_decrements() {
    local depth_file="${UNITY_HOOK_STATE_DIR}/subagent-depth"
    local pending="${UNITY_HOOK_STATE_DIR}/subagent-depth-pending.jsonl"
    [ -s "$pending" ] || return 0

    local now due remaining
    now=$(date +%s)

    unity_subagent_depth_lock
    due=$(jq -c --argjson now "$now" 'select(.not_before <= $now)' "$pending" 2>/dev/null | wc -l | tr -d ' ')
    if [ "${due:-0}" -gt 0 ] 2>/dev/null; then
        remaining=$(jq -c --argjson now "$now" 'select(.not_before > $now)' "$pending" 2>/dev/null)
        local current new
        current=$(cat "$depth_file" 2>/dev/null || echo 0)
        case "$current" in ''|*[!0-9]*) current=0 ;; esac
        new=$(( current - due ))
        [ "$new" -lt 0 ] && new=0
        echo "$new" > "$depth_file"
        # Guard the empty case explicitly. `printf '%s\n' ""` writes a lone
        # newline, so the file stays 1 byte, `[ -s ]` stays true, and the queue
        # never reads as empty again — `wc -l` then reports one pending
        # decrement forever when there are none. Cosmetic for the arithmetic
        # (a blank line parses to nothing and `due` computes 0) but actively
        # misleading while debugging the counter, which is the one thing anyone
        # opens this file to do.
        if [ -n "$remaining" ]; then
            printf '%s\n' "$remaining" > "$pending"
        else
            : > "$pending"
        fi
    fi
    unity_subagent_depth_unlock
}

# unity_subagent_depth_lock / _unlock — mutual exclusion around the
# read-modify-write on subagent-depth.
#
# Root cause fixed here: agent-start-log.sh and agent-stop-log.sh each did
# `read current -> add/subtract 1 -> write` with no atomicity. Two PreToolUse
# hooks firing for a parallel Agent dispatch (or a Start racing a Stop) could
# both read the same value before either write landed — a classic lost-update.
# Measured 2026-08-29: 4 parallel Agent spawns left the counter at 1 instead
# of 4, and guard-pipeline-direct-work.sh subsequently treated a genuinely
# running subagent's first Write as if no subagent existed.
#
# mkdir is atomic on every POSIX filesystem this project targets (single
# syscall, exactly one caller wins) — used here as a lock, not a marker-per-
# agent scheme, to keep the on-disk shape (one scalar file) and every existing
# reader/remediation string ("echo 0 > .../subagent-depth") unchanged.
# Bounded to ~5s (50 * 0.1s) so a crashed holder can't wedge every future
# Agent spawn — on timeout the caller proceeds unlocked, which reintroduces
# the race only in that pathological case instead of hanging the pipeline.
unity_subagent_depth_lock() {
    local lockdir="${UNITY_HOOK_STATE_DIR}/subagent-depth.lock"
    local tries=0
    while ! mkdir "$lockdir" 2>/dev/null; do
        tries=$((tries + 1))
        [ "$tries" -ge 50 ] && break
        sleep 0.1
    done
}

unity_subagent_depth_unlock() {
    rmdir "${UNITY_HOOK_STATE_DIR}/subagent-depth.lock" 2>/dev/null || true
}

# unity_track_edit — record a file edit for session tracking
unity_track_edit() {
    local file_path="$1"
    if [ -n "$file_path" ]; then
        echo "$file_path" >> "$UNITY_EDITS_FILE"
    fi
}

# unity_track_read — record a file read for gateguard tracking
unity_track_read() {
    local file_path="$1"
    if [ -n "$file_path" ]; then
        echo "$file_path" >> "$UNITY_READS_FILE"
    fi
}

# unity_was_read — check if a file was previously read
unity_was_read() {
    local file_path="$1"
    [ -f "$UNITY_READS_FILE" ] && grep -qxF "$file_path" "$UNITY_READS_FILE" 2>/dev/null
}

# unity_state_read — read a top-level key from session.json
# Usage: unity_state_read "branch" -> prints the value
unity_state_read() {
    local key="$1"
    if [ -f "$UNITY_SESSION_FILE" ]; then
        jq -r ".$key // empty" "$UNITY_SESSION_FILE" 2>/dev/null
    fi
}

# unity_state_write — write a top-level key to session.json
# Usage: unity_state_write "workflow_phase" '"Execute"'
unity_state_write() {
    local key="$1"
    local value="$2"
    if [ -f "$UNITY_SESSION_FILE" ]; then
        local tmp="${UNITY_SESSION_FILE}.tmp"
        jq --argjson val "$value" ".$key = \$val" "$UNITY_SESSION_FILE" > "$tmp" 2>/dev/null && mv "$tmp" "$UNITY_SESSION_FILE"
    fi
}

# unity_state_plan_update — update a plan step status in session.json
# Usage: unity_state_plan_update "Write DamageSystem" "done"
unity_state_plan_update() {
    local step_name="$1"
    local new_status="$2"
    if [ -f "$UNITY_SESSION_FILE" ]; then
        local tmp="${UNITY_SESSION_FILE}.tmp"
        jq --arg name "$step_name" --arg status "$new_status" \
            '(.plan.steps // [])[] | select(.name == $name) |= (.status = $status)' \
            "$UNITY_SESSION_FILE" > "$tmp" 2>/dev/null && mv "$tmp" "$UNITY_SESSION_FILE"
    fi
}

# unity_track_warning — record a hook warning for session analytics
unity_track_warning() {
    local hook_name="$1"
    local message="$2"
    if [ -n "$hook_name" ]; then
        echo "${hook_name}: ${message}" >> "$UNITY_WARNINGS_FILE"
    fi
}

# strip_cs_noise <file_path> — strip C# string literals, // line comments, and /* */ block comments.
# Uses python3 (required hook dependency). Replaces BSD-incompatible GNU sed ':a;N;$!ba' pipelines.
# The Python helper is cached in /tmp on first call to avoid per-invocation overhead.
strip_cs_noise() {
    local src="$1"
    local _helper="/tmp/_unity_strip_cs_noise.py"
    if [ ! -f "$_helper" ]; then
        cat > "$_helper" << 'PYEOF'
import sys

def strip_noise(text):
    result = []; i = 0; n = len(text)
    in_str = in_lc = in_bc = False
    while i < n:
        c = text[i]
        if in_bc:
            if c == '*' and i + 1 < n and text[i + 1] == '/':
                in_bc = False; i += 2; continue
            if c == '\n': result.append('\n')
            i += 1; continue
        if in_lc:
            if c == '\n': in_lc = False; result.append('\n')
            i += 1; continue
        if in_str:
            if c == '\\' and i + 1 < n: i += 2; continue
            if c == '"': in_str = False
            i += 1; continue
        if c == '"': in_str = True; i += 1; continue
        if c == '/' and i + 1 < n:
            if text[i + 1] == '/': in_lc = True; i += 2; continue
            if text[i + 1] == '*': in_bc = True; i += 2; continue
        result.append(c); i += 1
    return ''.join(result)

src = sys.argv[1] if len(sys.argv) > 1 else '-'
text = sys.stdin.read() if src == '-' else open(src, errors='replace').read()
sys.stdout.write(strip_noise(text))
PYEOF
    fi
    python3 "$_helper" "$src"
}

# unity_gate_cleared_valid — is a Director Gate open and still within its TTL?
#
# Echoes the gate's age in seconds (empty when indeterminate) and returns:
#   0 = present and fresh    1 = absent
#   2 = age indeterminate    3 = stale
#
# Four states, not two, because callers need OPPOSITE directions on state 2 —
# the same split unity_subagent_depth documents. guard-gate-cleared.sh treats 2
# as valid (its historical behaviour: a failed age computation defaulted to 0).
# unity_plan_covers treats 2 as not-covered, because there a pass would release
# a gate on a stale approval.
UNITY_GATE_TTL=2700

# Takes an optional gate name so every human-approval gate shares one TTL policy
# instead of each hook inventing its own. Defaults to gate-cleared, so existing
# no-argument callers are unchanged. Added when sparc-approved turned out to have
# NO expiry at all — it was being deleted on every turn-end instead, which is a
# different bug wearing the same clothes (see session-save.sh).
#
# Optional second argument: the caller's session_id — the file read is then that
# session's own `<name>.<session_id>` (see unity_approval_path).
unity_gate_cleared_valid() {
    local gate_file
    gate_file=$(unity_approval_path "${1:-gate-cleared}" "${2:-}")
    [ -f "$gate_file" ] || return 1

    local age
    age=$(python3 -c "import os,time; print(int(time.time() - os.path.getmtime('$gate_file')))" 2>/dev/null) || return 2
    case "$age" in
        ''|*[!0-9]*) return 2 ;;
    esac

    echo "$age"
    [ "$age" -le "$UNITY_GATE_TTL" ] || return 3
    return 0
}

# unity_approval_path <name> [session_id] — the approval file (gate-cleared,
# sparc-approved, codex-reviewed) this session reads: always its own
# `<name>.<session_id>` when the caller knows its session. The legacy shared `<name>`
# is read ONLY for a payload without session_id (older runtime, hand-built test) —
# a leftover legacy file must not keep blocking (or releasing) every session in the
# folder. No template writer produces it any more; session-restore.sh deletes it.
# Echoes a path that may not exist.
#
# Why one file per session: a single shared gate-cleared made two sessions in one
# folder block each other — B's gate blocked A's own `git commit`, a new session's
# SessionStart deleted B's gate, and the later writer overwrote the earlier one's
# (room-sort, 2026-12-08). Writers use `<name>.$CLAUDE_CODE_SESSION_ID`; that env
# value equals the hook payload's session_id, and a subagent's payload carries its
# parent's session_id, so a pipeline's agents read their Director's approval.
unity_approval_path() {
    local name="${1:-gate-cleared}" sid="${2:-}"
    if [ -n "$sid" ]; then
        echo "${UNITY_HOOK_STATE_DIR}/${name}.${sid}"
    else
        echo "${UNITY_HOOK_STATE_DIR}/${name}"
    fi
}

# unity_pipeline_override_file <session_id> — echoes the override file this session may
# use: its own `pipeline-override.<session_id>` first, the shared legacy
# `pipeline-override` second. Returns 1 when neither exists. A session-keyed override
# cannot be read or consumed by another session.
unity_pipeline_override_file() {
    local sid="${1:-}" f
    if [ -n "$sid" ]; then
        f="${UNITY_HOOK_STATE_DIR}/pipeline-override.${sid}"
        [ -f "$f" ] && { echo "$f"; return 0; }
    fi
    f="${UNITY_HOOK_STATE_DIR}/pipeline-override"
    [ -f "$f" ] && { echo "$f"; return 0; }
    return 1
}

# unity_plan_covers <script-path>
#
# 0 = a human-approved plan declares this path. Non-zero = it does not.
#
# Two conditions, both required:
#   1. a Director Gate is open and fresh  (unity_gate_cleared_valid == 0)
#   2. some docs/**/tasks.md declares this path
#
# gateguard.sh layers a third check (the facts block must validate) on top.
# guard-critical-files.sh and check-config-protection.sh consult coverage only:
# their demand is "investigate and confirm the change is intentional", which a
# task declared in the plan and approved at SCOPE_GATE already satisfies.
#
# Runs in a subshell with `set +e` so that ANY failure inside — an unreadable
# plan root, a missing library, a broken awk — surfaces as non-zero rather than
# killing the calling hook with status 1, which the harness does NOT treat as
# blocking. No uncertainty may ever produce a pass.
#
# Fail-closed only in a condition context (`if unity_plan_covers "$f"`,
# `unity_plan_covers "$f" && ...`, `unity_plan_covers "$f" || ...`). A bare
# `unity_plan_covers "$f"` under `set -e` propagates the non-zero return and
# terminates the calling hook with status 1 — which is NOT blocking in this
# harness, i.e. a fail-open. Every caller (Tasks 6, 7, 8) must invoke this in
# a condition context, never bare.
#
# Optional second argument: the caller's session_id (whose gate counts).
unity_plan_covers() {
    local target="${1:-}" sid="${2:-}"
    (
        set +e
        # shellcheck source=lib-gateguard-facts.sh
        . "${UNITY_HOOK_DIR:-$(dirname "${BASH_SOURCE[0]}")}/lib-gateguard-facts.sh" 2>/dev/null || exit 1
        unity_gate_cleared_valid "gate-cleared" "$sid" >/dev/null || exit 1
        [ -n "$(unity_find_task_line "$target")" ] || exit 1
        exit 0
    )
}

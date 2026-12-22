#!/usr/bin/env zsh
# Orchestration tests for check-gate.zsh: the subtask gate, its fix loop, the
# final gate and the plan preflight, with stubbed agents and the real runner.
# Run with: zsh -f tests/check-gate.zsh
setopt pipefail
local -a failures
t_fail() { print -r -- "FAIL: $*"; failures+=("$*"); }
t_ok()   { print -r -- "ok:   $*"; }
assert_contains() { [[ "$1" == *"$2"* ]] && t_ok "$3" || t_fail "$3 — expected ${(qq)2} in: ${1[1,300]}"; }
assert_not_contains() { [[ "$1" != *"$2"* ]] && t_ok "$3" || t_fail "$3 — unexpected ${(qq)2}"; }
assert_eq() { [[ "$1" == "$2" ]] && t_ok "$3" || t_fail "$3 — expected ${(qq)2}, got ${(qq)1}"; }

repo=${0:A:h:h}      # resolve before cd: :A is relative to the current directory
root=$(mktemp -d -t prd-gate-test.XXXXXX)
trap 'rm -rf "$root"' EXIT
cd "$root"
git init -q . && git config user.email t@t && git config user.name t
print -r -- "base" > base.txt && git add . && git commit -qm base
SESSION_DIR="$root/plan/001_x"; item="$SESSION_DIR/P1M1T1S1"; mkdir -p "$item"
CHECKS_FILE="$root/.prd/checks.json"; mkdir -p "$root/.prd"
PRD_CHECKS="$repo/prd-checks"
CHECK_TIMEOUT=5 CHECK_RETRY_MAX=0 CHECK_KILL_AFTER=1 CHECK_FIX_MAX=2 CHECK_DEFER= CHECK_SHELL=
CHECKS_FILE_SET=true
PREFLIGHT=true PREFLIGHT_FIX_MAX=1 PREFLIGHT_TIMEOUT=5
MATTERMOST_WEBHOOK_URL=""   # a test never pings real chat
IMPL_AGENT=stub_impl AGENT=stub_research PREFLIGHT_AGENT=stub_preflight HANG_RESTART_MAX=1 SHUTDOWN_REQUESTED=false
CURRENT_PROCESSING_STATUS=""
typeset -A restored; restored=()
# --- stubs for everything run-prd.sh provides --------------------------------
prd_protect_snapshot() { :; }
prd_protect_enforce() { :; }
prd_pane_open() { :; }
prd_pane_close() { :; }
_agent_announce() { :; }
_agent_guard_begin() { GUARD_OUTCOME=""; }
_agent_guard_end() { GUARD_OUTCOME=""; }
_hang_resume_note() { print -r -- "resumed: $1"; }
supervisor_enabled() { [[ "$SUPERVISOR" == true ]]; }
restore_tasks_json() { restored[$1]=$(( ${restored[$1]:-0} + 1 )); CURRENT_PROCESSING_STATUS=$1; }
_item_fail_note() { ITEM_FAIL_KIND=$2; ITEM_FAIL_DETAIL=$3; ITEM_FAIL_LOG=""; }
run_with_retry() { "$@"; }                                   # research re-prompt passthrough
# The stub implementation agent: records its prompt, then follows the scenario.
stub_impl() {
    local -a args; local p="" sid=""
    while (( $# )); do case $1 in -p) p=$2; shift;; --session-id) sid=$2; shift;; esac; shift; done
    print -r -- "$p" >> "$root/impl-prompts.log"
    print -r -- "session $sid" >> "$root/impl-prompts.log"
    case "$SCENARIO" in
        fix)      print -r -- "fixed" > "$root/src.txt"; print -r -- '{"result":"success"}' ;;
        never)    print -r -- '{"result":"success"}' ;;
        blocked)  print -r -- '{"result":"issue","message":"needs the STAGING_API_TOKEN secret to run the suite"}' ;;
        hang)     GUARD_OUTCOME=abort ;;
    esac
}
# The stub preflight agent: writes the verdict the scenario asks for.
stub_preflight() {
    while (( $# )); do case $1 in --no-session) shift;; *) shift;; esac; done
    cat > /dev/null
    print -r -- "${PREFLIGHT_VERDICTS[1]}" > "${PREFLIGHT_VF:?no verdict file in the prompt}"
    (( ${#PREFLIGHT_VERDICTS} > 1 )) && PREFLIGHT_VERDICTS=("${PREFLIGHT_VERDICTS[@]:1}")
    print -r -- '{"result":"success"}'
}
stub_research() {   # the PRP correction re-prompt: amend the PRP; records the session it was asked to resume
    local sid=""; while (( $# )); do case $1 in --session-id) sid=$2; shift;; esac; shift; done
    print -r -- "$sid" >> "$root/research-sessions.log"
    if [[ "$hold_fix" == true ]]; then
        : > "$root/fixing"
        local i
        for i in {1..100}; do
            [[ -e "$root/release" ]] && break
            sleep 0.05
        done
        [[ -e "$root/release" ]] || : > "$root/timed-out"
    fi
    print -r -- "corrected" >> "$dirname/PRP.md"
    print -r -- '{"result":"success"}'
}
run_with_retry_stdin() {   # <prompt> <agent> args...   (preflight call)
    local prompt=$1; shift
    print -r -- "$prompt" > "$root/preflight-prompt.log"
    PREFLIGHT_VF=$(sed -n 's/^Write your verdict as JSON to exactly this file: //p' <<< "$prompt")
    "$@"
}
# The REAL verdict scanner from run-prd.sh (the pipeline's tolerant stdout/JSONL scan).
eval "$(sed -n '/^verify_verdict_scan() {/,/^}/p' "$repo/run-prd.sh")"
source "$repo/check-gate.zsh"

write_checks() { print -r -- "$1" > "$CHECKS_FILE"; }
# Run a command with its output captured to a file (NOT $(...): a subshell would
# lose the globals the functions set for their caller).
run_capture() { local log=$1; shift; "$@" > "$log" 2>&1; RC=$?; OUT=$(< "$log"); return $RC; }
enforce() { run_capture "$root/out.log" prd_checks_enforce P1.M1.T1.S1 "$item" stub_impl prd-impl-x; }

# --- 1. no checks configured -------------------------------------------------
SCENARIO=never; rm -f "$CHECKS_FILE"
enforce; rc=$RC
assert_eq $rc 0 "no checks configured: rc 0 (no escalation by itself)"
assert_contains "$OUT" "nothing was verified" "no checks configured: reported as not verified, not as a pass"
assert_not_contains "$OUT" "passed" "no checks configured: never printed as passed"
assert_eq "${#restored}" 0 "no checks configured: no status reset"

# --- 2. ordinary failure, fixed in the loop ----------------------------------
write_checks '{"version":1,"checks":[{"name":"unit","command":"test -f src.txt"}]}'
SCENARIO=fix
enforce; rc=$RC
assert_eq $rc 0 "failed check fixed by the agent: rc 0"
assert_contains "$OUT" "fix round 1/2" "failed check: one fix round"
assert_contains "$OUT" "1 passed" "failed check then fixed: second run passed"
assert_eq "$(jq -r '.outcome' "$CHECK_RESULT")" passed "failed check then fixed: result json = passed"
prompt=$(< "$root/impl-prompts.log")
assert_contains "$prompt" 'command: test -f src.txt' "fix prompt carries the exact command"
assert_contains "$prompt" "exit code: 1" "fix prompt carries the terminal result"
assert_contains "$prompt" "session prd-impl-x" "fix round resumes the item's own session"
assert_eq "${restored[Failed]:-0}" 0 "fixed check: never marked Failed"
assert_eq "$ITEM_FAIL_KIND" "" "fixed check: no failure note"
ledger=$(cat "$SESSION_DIR/checks/ledger.jsonl")
assert_eq "$(jq -r '.outcome' <<< "${${(f)ledger}[1]}")" failed "ledger keeps the failed record"
assert_eq "$(jq -r '.outcome' <<< "${${(f)ledger}[-1]}")" passed "ledger keeps the later pass"

# --- 3. fix budget exhausted → supervisor with exact evidence ----------------
rm -f "$root/src.txt" "$root/impl-prompts.log"; SCENARIO=never
enforce; rc=$RC
assert_eq $rc 1 "exhausted fix rounds: rc 1"
assert_eq $ITEM_FAIL_KIND check_failed "exhausted: failure kind is check_failed"
assert_contains "$OUT" "2 fix round(s)" "exhausted: reports the budget"
assert_eq "$(grep -c 'Fix round' "$root/impl-prompts.log")" 2 "exhausted: exactly CHECK_FIX_MAX fix rounds were run"
evidence=$(< "$ITEM_FAIL_CHECKS")
assert_contains "$evidence" "command: test -f src.txt" "escalation evidence: exact command"
assert_contains "$evidence" "exit code: 1" "escalation evidence: terminal result"
assert_contains "$evidence" "Remaining blocker: Required check(s) unit still fail" "escalation evidence: remaining blocker"
assert_eq "${restored[Failed]}" 1 "exhausted: item recorded Failed"

# --- 4. agent blocked (needs a credential) → no more fix rounds, supervisor --
rm -f "$root/src.txt"; SCENARIO=blocked
enforce; rc=$RC
assert_eq $rc 4 "blocked agent: rc 4 (supervisor decides)"
assert_eq $ITEM_FAIL_KIND check_blocked "blocked agent: kind check_blocked"
assert_contains "$ITEM_FAIL_DETAIL" "STAGING_API_TOKEN" "blocked agent: the blocker is in the detail"
assert_contains "$OUT" "needs a decision" "blocked agent: not treated as another fix round"
assert_eq "${restored[Failed]:-0}" 1 "blocked agent: counted once so far only (no new Failed)"

# --- 5. interrupted check is not a code failure -----------------------------
write_checks '{"version":1,"checks":[{"name":"stuck","command":"sleep 20","timeout":1}]}'
SUPERVISOR=true
enforce; rc=$RC
assert_eq $rc 4 "interrupted check with supervisor: rc 4"
assert_eq $ITEM_FAIL_KIND check_interrupted "interrupted check: kind check_interrupted, not check_failed"
assert_contains "$OUT" "NOT a code failure" "interrupted check: announced as an interruption"
SUPERVISOR=false
enforce; rc=$RC
assert_eq $rc 1 "interrupted check without supervisor: rc 1 (cannot be verified)"
assert_eq $ITEM_FAIL_KIND check_interrupted "interrupted check without supervisor: still not a code failure"
SUPERVISOR=true

# --- 6. deferred required check failing at the final gate --------------------
write_checks '{"version":1,"checks":[{"name":"unit","command":"true"},{"name":"e2e","command":"echo 2 scenarios failed >&2; exit 1","stage":"final"}]}'
rm -f "$SESSION_DIR/checks/ledger.jsonl"     # fresh session: scenario 5's interrupted check must not leak
SCENARIO=never
enforce; rc=$RC
assert_eq $rc 0 "deferred: subtask gate passes with the deferral recorded"
assert_contains "$OUT" "deferred to the final gate: e2e" "deferred: deferral is on the record"
run_capture "$root/out.log" prd_checks_final_gate test; rc=$RC
assert_eq $rc 1 "final gate: failed deferred check blocks (rc 1)"
assert_contains "$OUT" "Release BLOCKED" "final gate: release blocked"
assert_contains "$OUT" "2 scenarios failed" "final gate: the check's own output is shown"
assert_eq "$(< "$SESSION_DIR/checks/final-gate-test.md" | grep -c 'Release:\*\* blocked')" 1 "final gate: summary written"
# and the halt wrapper exits non-zero instead of returning
( prd_checks_final_gate_or_halt test keep ) >/dev/null 2>&1; rc=$?
assert_eq $rc 1 "final gate halt wrapper: exits 1"
write_checks '{"version":1,"checks":[{"name":"unit","command":"true"},{"name":"e2e","command":"true","stage":"final"}]}'
run_capture "$root/out.log" prd_checks_final_gate ok; rc=$RC
assert_eq $rc 0 "final gate: passing deferred check releases"

# --- 7. plan preflight: defects go back, then through -------------------------
print -r -- "# PRP
- file: src/does-not-exist.ts
FOLLOW pattern: lib/also-missing.py
Task 1: CREATE src/new.ts
Task 2: MODIFY api/present.ts" > "$item/PRP.md"
mkdir -p api && print -r -- "x" > api/present.ts
PREFLIGHT_VERDICTS=('{"result":"defects","defects":[{"kind":"missing_file","detail":"cites src/does-not-exist.ts","fix":"point at src/real.ts"}]}' '{"result":"ok"}')
run_capture "$root/out.log" prd_plan_preflight P1.M1.T1.S1 "$item" "Title" "Do the thing"; rc=$RC
assert_eq $rc 0 "preflight: returns 0 after a correction round"
assert_contains "$OUT" "back to research for correction (round 1/1)" "preflight: defects sent back"
assert_contains "$(< "$root/preflight-prompt.log")" "src/does-not-exist.ts" "preflight prompt: lists the missing file reference"
assert_contains "$(< "$root/preflight-prompt.log")" "lib/also-missing.py" "preflight prompt: lists the missing FOLLOW-pattern target"
assert_not_contains "$(< "$root/preflight-prompt.log")" "api/present.ts" "preflight prompt: existing paths not listed"
assert_not_contains "$(< "$root/preflight-prompt.log")" "src/new.ts" "preflight prompt: created paths not listed"
assert_contains "$(< "$item/PRP.md")" "corrected" "preflight: the research agent amended the PRP"
assert_eq "$(< "$item/.preflight.sha")" "$(sha256sum "$item/PRP.md" | cut -c1-16)" "preflight: stamped for the corrected PRP"
run_capture "$root/out.log" prd_plan_preflight P1.M1.T1.S1 "$item" "Title" "Do the thing"; rc=$RC
assert_not_contains "$OUT" "checking the plan" "preflight: skipped when the PRP is unchanged"

# defects that survive the budget are recorded for the implementer, never block
print -r -- "# PRP 2" > "$item/PRP.md"
PREFLIGHT_VERDICTS=('{"result":"defects","defects":[{"kind":"check_cannot_fail","detail":"no assertion"}]}' '{"result":"defects","defects":[{"kind":"check_cannot_fail","detail":"still no assertion"}]}')
run_capture "$root/out.log" prd_plan_preflight P1.M1.T1.S1 "$item" "Title" "Do the thing"; rc=$RC
assert_eq $rc 0 "preflight: uncorrected defects do not block"
assert_contains "$(< "$item/supervisor/preflight-defects.md")" "still no assertion" "preflight: uncorrected defects recorded"
# an unavailable preflight is a warning, not a failure
print -r -- "# PRP 3" > "$item/PRP.md"; PREFLIGHT_VERDICTS=('{"result":"success"}')
run_capture "$root/out.log" prd_plan_preflight P1.M1.T1.S1 "$item" "Title" "Do the thing"; rc=$RC
assert_eq $rc 0 "preflight: agent saying success = ok"
print -r -- "# PRP 4" > "$item/PRP.md"; PREFLIGHT_VERDICTS=('{"result":"nonsense"}')
run_capture "$root/out.log" prd_plan_preflight P1.M1.T1.S1 "$item" "Title" "Do the thing"; rc=$RC
assert_eq $rc 0 "preflight: no verdict = warning, proceeds"
assert_contains "$OUT" "no verdict" "preflight: no-verdict case announced"

# The chain passes its own research session, so the correction round resumes the
# agent that actually wrote the PRP; the default stays the main-path session.
assert_eq "$(head -1 "$root/research-sessions.log")" "prd-prp-P1M1T1S1" "preflight: default correction session is the main-path research session"
print -r -- "# PRP 5" > "$item/PRP.md"
PREFLIGHT_VERDICTS=('{"result":"defects","defects":[{"kind":"other","detail":"stale tree"}]}' '{"result":"ok"}')
run_capture "$root/out.log" prd_plan_preflight P1.M1.T1.S1 "$item" "Title" "Do the thing" prd-research-P1.M1.T1.S1; rc=$RC
assert_eq $rc 0 "preflight: chain session accepted"
assert_eq "$(tail -1 "$root/research-sessions.log")" "prd-research-P1.M1.T1.S1" "preflight: correction round resumed the chain's research session"
assert_contains "$OUT" "handled round 1" "preflight: correction round announced, not muted"
[[ -f "$item/supervisor/preflight-fix-round1.log" ]] && t_ok "preflight: correction round log written" || t_fail "preflight: correction round log missing"

# prd_preflight_settled is a worker cache check, never a readiness test.
rm -f "$item/.preflight.sha"
prd_preflight_settled "$item"; rc=$?
assert_eq $rc 1 "settled: no stamp -> not settled"
print -r -- "$(prd_prp_sha "$item")" > "$item/.preflight.sha"
prd_preflight_settled "$item"; rc=$?
assert_eq $rc 0 "settled: stamp matches the PRP -> settled"
print -r -- "# PRP 5, amended by research" > "$item/PRP.md"
prd_preflight_settled "$item"; rc=$?
assert_eq $rc 1 "settled: PRP changed after the stamp -> not settled"
PREFLIGHT=false; prd_preflight_settled "$item"; rc=$?; PREFLIGHT=true
assert_eq $rc 0 "settled: preflight off -> settled"
prd_preflight_settled "$root/no-such-item"; rc=$?
assert_eq $rc 0 "settled: no PRP -> settled"

# Speculative corrections never edit a live PRP. A completed correction is
# adopted only at handoff and only if its input has not changed.
PRD_PREFLIGHT_DIR="$root/scratch"; mkdir "$PRD_PREFLIGHT_DIR"
get_item_title() { print -r -- Title; }
get_item_description() { print -r -- Description; }
PREFLIGHT_VERDICTS=('{"result":"defects","defects":[{"detail":"fix"}]}' '{"result":"ok"}')
for scenario in timely stale late; do
    print -r -- "plan $scenario" > "$item/PRP.md"
    hold_fix=false; [[ "$scenario" == late ]] && hold_fix=true
    prd_start_preflight "$scenario" "$item" research-session 1 1 1 1 > "$root/worker.log" 2>&1
    worker=$!
    if [[ "$scenario" == late ]]; then
        for i in {1..100}; do
            [[ -e "$root/fixing" ]] && break
            sleep 0.05
        done
        [[ -e "$root/fixing" ]] || t_fail 'late: fix never started'
        prd_take_preflight_result "$scenario" "$item"
        : > "$root/release"
    fi
    wait "$worker"
    assert_eq "$(< "$item/PRP.md")" "plan $scenario" "$scenario: worker left the live plan alone"
    [[ "$scenario" == stale ]] && print -r -- edited > "$item/PRP.md"
    prd_take_preflight_result "$scenario" "$item"
    case $scenario in
        timely) assert_contains "$(< "$item/PRP.md")" corrected 'timely: completed correction adopted'
                assert_eq "$(< "$item/.preflight.sha")" "$(prd_prp_sha "$item")" 'timely: stamp matches' ;;
        stale) assert_eq "$(< "$item/PRP.md")" edited 'stale: newer plan wins' ;;
        late) assert_eq "$(< "$item/PRP.md")" 'plan late' 'late: no change even on retry'
              [[ ! -e "$root/timed-out" ]] || t_fail 'handoff waited for a fix' ;;
    esac
done

# A stalled review of a resumed PRP must not serialize research of the next
# item, or hold up a consumer of either PRP while the supervisor is alive.
eval "$(sed -n '/^run_research_supervisor() {/,/^}/p; /^wait_for_background_research() {/,/^}/p; /^rd_unset() {/p' "$repo/run-prd.sh")"
typeset -A RESEARCH_DIRNAMES
CHAIN_IDS=(one two); CHAIN_DIRNAMES=("$item" "$root/two"); CHAIN_COORDS=('1 1 1 1' '1 1 1 2')
RESEARCH_DIRNAMES["one"]="$item"; RESEARCH_DIRNAMES["two"]="$root/two"
RESEARCH_PID=stub; RESEARCH_TIMEOUT=0
kill() { [[ "$1" == -0 && "$2" == stub ]]; }
get_item_prd_selectors() { print -r -- '[]'; }
get_scope_name() { print -r -- Subtask; }
agent_register() { :; }
tsk() { :; }
tsk_update_if_pending() { print -r -- "$1 $2" >> "$root/statuses"; }
run_agent_stdin() { print -r -- '# PRP two' > "$cdir/PRP.md"; }
prd_plan_preflight() {
    local i
    for i in {1..100}; do
        [[ -e "$root/finish" ]] && return 0
        sleep 0.05
    done
    : > "$root/blocked"
}
run_research_supervisor '' ''
assert_contains "$(< "$root/statuses")" 'two Ready' 'next research proceeds during preflight'
for id in one two; do
    wait_for_background_research "$id" || t_fail "$id: a PRP must be sufficient"
done
: > "$root/finish"
wait
[[ ! -e "$root/blocked" ]] || t_fail 'preflight serialized the research chain'
assert_eq "${#RESEARCH_DIRNAMES}" 0 'both PRPs consumed without review stamps'

print -r -- ""
if (( ${#failures} )); then
    print -r -- "check-gate: ${#failures} FAILED"; exit 1
fi
print -r -- "check-gate: all tests passed"

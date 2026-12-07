#!/usr/bin/env zsh
# Regression: an open escalation never BLOCKS a pipeline restart.
#
# Runs the REAL run-prd.sh with stub agents (fake HOME) at TASK scope, the shape
# of the plan that exposed the bug (a Failed Task whose subtasks are Planned):
#   run 1  the agent reports a terminal issue; the supervisor escalates
#           (decision_1.json: escalate) -> item Failed, supervisor/ESCALATION.md
#   run 2  a plain restart while the cause is NOT fixed: the restart itself hands
#           the item back - ONE dispatch, an intentional retry whose prompt
#           carries the escalation (never the stale RESUME framing); it fails
#           again -> one supervisor round, a NEW escalation, the run-1 file kept
#           in history, and no second dispatch within that run.
#   run 2b tasks.json edited around it (a raw tsk reset): the escalation file is
#           what counts - still handed back, still ONE dispatch.
#   run 3  the maintainer writes supervisor/HUMAN_NOTES.md and hands the item back
#           with `prd task next-failed --retry`: exactly ONE dispatch, an
#           intentional retry whose prompt carries the escalation and the notes.
#   run 4  a genuine mid-flight interruption (Implementing + session history, no
#           escalation) still gets the RESUME framing.
# Needs tsk, mdsel, jq, python3 and git; skips otherwise.
# Run with: zsh -f tests/escalation-resume.zsh
setopt pipefail
export MATTERMOST_WEBHOOK_URL=""   # a test never pings real chat
for c in tsk mdsel jq python3 git; do
    (( $+commands[$c] )) || { print -r -- "escalation-resume: skipped ($c not installed)"; exit 0; }
done
repo=${0:A:h:h}
root=$(mktemp -d -t prd-escalation.XXXXXX)
[[ -n "$PRD_TEST_KEEP" ]] && print -r -- "escalation-resume: keeping $root" || trap 'rm -rf "$root"' EXIT   # PRD_TEST_KEEP=1: inspect a failure
fail() { local log=$1; shift; print -r -- "FAIL: $*"
         if [[ -n "$log" && -f "$log" ]]; then
             print -r -- "--- pipeline log (tail) ---"
             grep -v '^\s*$' "$log" | grep -v 'CONFIG\|RETRY' | tail -45 | cut -c1-200
         fi
         print -r -- "--- agent calls ---"; head -30 "$SMOKE_LOG" 2>/dev/null
         exit 1; }
ok()   { print -r -- "ok:   $*"; }

# --- fake HOME: the wrappers the pipeline will call --------------------------
mkdir -p "$root/home/.config/zsh" "$root/prompts" "$root/log"
cat > "$root/home/.config/zsh/functions.zsh" <<'STUBS'
# Stub wrappers for the test run: no model, no network; each writes what the
# pipeline expects and records that it was called.
SMOKE_LOG=${SMOKE_LOG:-/tmp/prd-escalation-log}
PROMPT_DIR=${PROMPT_DIR:-/tmp/prd-escalation-prompts}
PLAN_DIR=${PLAN_DIR:-plan}
# _agent_resolve probes every wrapper with an empty PATH (path=()) to display
# its leaf command: answer the probe without side effects.
_stub_probe() { (( ${#path} == 0 )) && { print -r -- "stub leaf: $1"; return 0; }; return 1; }
stub_breakdown() {
    _stub_probe stub_breakdown && return 0
    cat > /dev/null
    print -r -- "BREAKDOWN CALLED" >> "$SMOKE_LOG"
    print -r -- '{"result":"issue","message":"tasks.json is pre-seeded; the breakdown must not run"}'
}
stub_noop() { _stub_probe stub_noop && return 0; cat > /dev/null; print -r -- '{"result":"success"}'; }
stub_research() {
    _stub_probe stub_research && return 0
    local -a args=("$@"); local text; text=$(cat)
    if print -r -- "$text" | grep -q 'Create a PRP for'; then
        # Main path: "... Store it at <dir>/PRP.md."; background chain: "PRP file: <dir>/PRP.md."
        local dir=$(print -r -- "$text" | grep -oE '(Store it at|PRP file:) [^ ]+/PRP[.]md' | sed -E 's/^(Store it at|PRP file:) //; s#/PRP[.]md$##' | head -1)
        [[ -n "$dir" ]] || { print -r -- '{"result":"issue","message":"no PRP path in prompt"}'; return 0; }
        mkdir -p "$dir"; print -r -- "# PRP (stub)" > "$dir/PRP.md"
        print -r -- '{"result":"success"}'
    elif print -r -- "$text" | grep -q 'Delete the validation artifacts'; then
        rm -f ./validate.sh ./validation_report.md ./validation_result.json; print -r -- '{"result":"success"}'
    else
        print -r -- '{"result":"success"}'
    fi
}
stub_preflight() {
    _stub_probe stub_preflight && return 0
    local text; text=$(cat 2>/dev/null)
    local vf=$(print -r -- "$text" | sed -n 's/^Write your verdict as JSON to exactly this file: //p')
    [[ -n "$vf" ]] && print -r -- '{"result":"ok"}' > "$vf"
    print -r -- "preflight" >> "$SMOKE_LOG"
    print -r -- '{"result":"ok"}'
}
stub_val() {   # validation agent (writes the clean verdict the pipeline reads)
    _stub_probe stub_val && return 0
    cat > /dev/null
    print -r -- '{"hasIssues": false, "issueCount": 0}' > validation_result.json
    print -r -- "# Validation report (stub)" > validation_report.md
    print -r -- '{"result":"success"}'
}
stagecoach() { git commit -q -m "prd escalation test: $(git diff --cached --name-only | head -3 | tr '\n' ' ')"; return 0; }
# The implementation agent. Keyed by the SESSION id (prd-impl-<item>), which is
# the same one across every dispatch framing; keeps every prompt it receives.
#   STUB_IMPL_MODE=escalate : P1.M1.T1 reports the terminal issue and stops
#   STUB_IMPL_MODE=resolved : every item finishes its work
stub_impl() {
    _stub_probe stub_impl && return 0
    local p="" sid=""; while (( $# )); do case $1 in -p) p=$2; shift;; --session-id) sid=$2; shift;; esac; shift; done
    [[ "$p" == *[[:alnum:]]* ]] || return 0   # the pipeline's wrapper-resolution probe passes a blank prompt
    local key=${sid#prd-impl-} dir="$PWD/$PLAN_DIR/$key"
    print -r -- "impl $key $(print -r -- "$p" | head -c 70 | tr '\n' ' ')" >> "$SMOKE_LOG"
    print -r -- "$p" > "$PROMPT_DIR/$(printf '%03d' $(( $(ls "$PROMPT_DIR" 2>/dev/null | grep -c -- "-${key}[.]md$") + 1 )))-$key.md"
    if print -r -- "$p" | grep -q 'Confirm now that the work'; then
        print -r -- "confirm $key" >> "$SMOKE_LOG"; print -r -- '{"result":"success"}'; return 0
    fi
    case "$key" in
        P1M1T1)
            if [[ "$STUB_IMPL_MODE" == escalate ]]; then
                mkdir -p "$dir"
                print -r -- "run 1: gate FAILED (getaddrinfo ENOTFOUND postgres-test); run 2: exit 137 during static checks" > "$dir/gate-attempts.md"
                print -r -- '{"result":"issue","message":"Both permitted full-gate runs are already spent: run 1 could not resolve postgres-test and run 2 exited 137. A maintainer must authorize another run."}'
                return 0
            fi
            mkdir -p src; print -r -- "gate green on the protected runner" > src/gate.txt ;;
        P1M1T2) mkdir -p src; print -r -- beta > src/b.txt ;;
    esac
    print -r -- '{"result":"success"}'
}
# The failure supervisor: wakes once per round and, like the real decision that
# exposed the bug, escalates a spent gate budget to the maintainer.
stub_supervisor() {
    _stub_probe stub_supervisor && return 0
    local text; text=$(cat)
    print -r -- "$text" > "$PROMPT_DIR/supervisor.md"
    print -r -- "SUPERVISOR WOKEN" >> "$SMOKE_LOG"
    local df=$(print -r -- "$text" | grep -A1 '^## OUTPUT - write exactly this JSON' | tail -1 | sed -E 's/^ +//')
    [[ -n "$df" ]] || { print -r -- '{"result":"issue","message":"no decision path in the prompt"}'; return 0; }
    print -r -- '{"class":"environment","severity":"high","summary":"Both permitted full-gate runs are spent: run 1 failed on postgres-test DNS, run 2 was killed with exit 137 by a host-wide Docker cleanup.","root_cause":"External container removal during static checks; no gate verdict, coverage or receipt exists.","action":"escalate","agent_guidance":"","human_action":"Authorize ONE more full gate run on a protected runner.","escalation_reason":"Only a maintainer can authorize another full gate run; the supervisor cannot override the spent budget or fix it with another agent retry.","halt_pipeline":false}' > "$df"
    print -r -- '{"result":"success"}'
}
STUBS
zsh -n "$root/home/.config/zsh/functions.zsh" || { print -r -- "FAIL: stub file does not parse"; exit 1; }

# --- the projects -------------------------------------------------------------
# The smoke harness's bug-fix sub-run mode: the session dir IS the PLAN_DIR (a
# bugfix/ subdir) and already holds tasks.json, so no breakdown runs.
SESSION=plan/001_a1b2c3d4/bugfix/001_e5f6a7b8
export SMOKE_LOG="$root/log/agents.log" PROMPT_DIR="$root/prompts"
make_project() {   # <dir> <status of P1.M1.T1>
    mkdir -p "$1/.prd" "$1/$SESSION/P1M1T1" "$1/$SESSION/P1M1T2"; cd "$1"
    git init -q . && git config user.email smoke@t && git config user.name smoke
    git remote add origin git@github.com:acme/escalation.git
    print -r -- "# Escalation regression PRD" > PRD.md
    print -r -- "P1.M1.T1 verifies the release gate. P1.M1.T2 is independent work." >> PRD.md
    # No .prd/checks.json: the item's gate is the agent's own (as in the plan
    # that exposed the bug); the pipeline verifies nothing itself.
    cat > "$SESSION/tasks.json" <<JSON
{"backlog":[{"type":"Phase","id":"P1","title":"Phase 1","status":"Planned","description":"Escalation phase.","milestones":[{"type":"Milestone","id":"P1.M1","title":"M1","status":"Planned","description":"Escalation milestone.","tasks":[
{"type":"Task","id":"P1.M1.T1","title":"Verify release gates","status":"$2","description":"Run the release gate and report coverage.","prd_selectors":[],"subtasks":[{"type":"Subtask","id":"P1.M1.T1.S1","title":"s1","status":"Planned","story_points":1,"dependencies":[],"description":"d","context_scope":"","prd_selectors":[]}]},
{"type":"Task","id":"P1.M1.T2","title":"Independent work","status":"Planned","description":"Independent item; it must keep moving while T1 is held.","prd_selectors":[],"subtasks":[{"type":"Subtask","id":"P1.M1.T2.S1","title":"s1","status":"Planned","story_points":1,"dependencies":[],"description":"d","context_scope":"","prd_selectors":[]}]}]}]}]}
JSON
    git add -A && git commit -qm init
}
run_pipeline() {   # <impl mode> <log tag>   (runs the real script in the current project)
    local mode=$1 tag=$2
    : > "$SMOKE_LOG"
    HOME="$root/home" STUB_IMPL_MODE="$mode" PI_CODING_AGENT_DIR="$root/home/.pi/agent" \
    AGENT=stub_research BREAKDOWN_AGENT=stub_breakdown IMPL_AGENT=stub_impl VALIDATION_AGENT=stub_val \
    BUG_FINDER_AGENT=stub_val CLASSIFIER_AGENT=stub_val SUPERVISOR_AGENT=stub_supervisor SUPERVISOR_SUMMARY_AGENT=stub_noop \
    PREFLIGHT_AGENT=stub_preflight PLAN_DIR="$SESSION" PARALLEL_RESEARCH=true \
    MATTERMOST_WEBHOOK_URL= PRD_NOTIFY_CAPTURE="$root/log/notify-$tag.txt" \
    zsh -f "$repo/run-prd.sh" --skip-bug-finding --no-tmux-panes --no-escalate-chat -s task > "$root/log/$tag.log" 2>&1
}
status() { jq -r --arg i "$1" '[..|objects|select(.id?==$i)|.status][0]//"<missing>"' "$SESSION/tasks.json"; }
# What pi leaves behind for a session that really ran in this project.
seed_session() {   # <project-dir> <session-id>
    local s="${1#/}"; s="${s//:/-}"; s="${s//\//-}"
    local d="$root/home/.pi/agent/sessions/--$s--"; mkdir -p "$d"
    cat > "$d/20260101-000000_$2.jsonl" <<'J'
{"type":"session","id":"20260101-000000"}
{"message":{"role":"user","content":[{"type":"text","text":"Execute the PRP for task P1.M1.T1 of the PRD."}]}}
{"message":{"role":"assistant","content":[{"type":"text","text":"Running the release gate now; I will report coverage when it finishes."}]}}
J
}
last_prompt() { cat "$(ls "$PROMPT_DIR"/*-"$1".md | tail -1)"; }
log_has() { sed $'s/\x1b\\[[0-9;]*m//g' "$1" | grep -qF -- "$2"; }   # color codes stripped
n_impl() { grep -c "^impl $1 " "$SMOKE_LOG"; true }

# =============================================================================
# --- run 1: terminal issue -> the supervisor escalates -----------------------
make_project "$root/project" Planned
item="$root/project/$SESSION/P1M1T1"
run_pipeline escalate run1; rc=$?
log="$root/log/run1.log"
(( rc == 1 )) || fail "$log" "run 1: expected exit 1 (HALT gate on the Failed item), got $rc"
grep -q 'SUPERVISOR WOKEN' "$SMOKE_LOG" || fail "$log" "run 1: the terminal issue never reached the supervisor"
[[ -s "$item/supervisor/ESCALATION.md" ]] || fail "$log" "run 1: no supervisor/ESCALATION.md"
grep -q 'VERY LAST thing in your response' "$PROMPT_DIR/supervisor.md" || fail "$log" "run 1: supervisor prompt lacks the final-handoff contract"
grep -q '^"## Human handoff"' "$PROMPT_DIR/supervisor.md" || fail "$log" "run 1: supervisor prompt lacks the Human handoff response section"
[[ "$(grep '^## ' "$item/supervisor/ESCALATION.md" | tail -1)" == "## Human handoff" ]] || fail "$log" "run 1: Human handoff is not the final escalation section"
grep -q "\*\*Repository:\*\* \`$root/project\`" "$item/supervisor/ESCALATION.md" || fail "$log" "run 1: final handoff does not identify the repository"
grep -q 'Only a maintainer can authorize another full gate run' "$item/supervisor/ESCALATION.md" || fail "$log" "run 1: final handoff omits why the supervisor escalated"
sed -e '/^[[:space:]]*$/d' -e 's/^[[:space:]]*//' "$item/supervisor/ESCALATION.md" | tail -1 | grep -qF "cd $root/project && prd\`" || fail "$log" "run 1: escalation does not end with the exact resume command (a plain prd restart)"
[[ "$(jq -r '.action' "$item/supervisor/decision_1.json")" == escalate ]] || fail "$log" "run 1: decision_1.json is not an escalation"
[[ "$(status P1.M1.T1)" == Failed ]] || fail "$log" "run 1: the escalated item is $(status P1.M1.T1), expected Failed"
[[ "$(status P1.M1.T2)" == Complete ]] || fail "$log" "run 1: the independent item did not finish (status $(status P1.M1.T2))"
(( $(n_impl P1M1T1) == 1 )) || fail "$log" "run 1: expected ONE dispatch of the item, got $(n_impl P1M1T1)"
last_prompt P1M1T1 | grep -q 'cut off while you were mid-flight' && fail "$log" "run 1: a first dispatch was framed as an interruption"
ok "terminal issue -> one supervisor round -> escalate: item Failed, ESCALATION.md + decision_1.json written; independent item finished"
cp "$item/supervisor/ESCALATION.md" "$root/escalation-run1.md"
seed_session "$root/project" prd-impl-P1M1T1

# --- run 2: plain restart, the cause NOT fixed -------------------------------
run_pipeline escalate run2; rc=$?
log="$root/log/run2.log"
(( rc == 1 )) || fail "$log" "run 2: expected exit 1 (the retry failed again: HALT gate), got $rc"
(( $(n_impl P1M1T1) == 1 )) || fail "$log" "restart: expected ONE dispatch (the hand-back retry), got $(n_impl P1M1T1)"
log_has "$log" "[RETRY] P1.M1.T1: open escalation from an earlier run" || fail "$log" "restart: the log does not say the restart hands the item back"
prompt=$(last_prompt P1M1T1)
grep -q 'RETRY AFTER ESCALATION' <<< "$prompt" || fail "$log" "restart: the dispatch is not framed as an intentional retry after an escalation"
grep -q 'cut off while you were mid-flight' <<< "$prompt" && fail "$log" "restart: the dispatch reused the stale interruption prompt"
grep -q 'Both permitted full-gate runs are spent' <<< "$prompt" || fail "$log" "restart: the prompt does not carry the escalation"
grep -q 'WITHOUT written guidance' <<< "$prompt" || fail "$log" "restart: with no HUMAN_NOTES.md the prompt must say nothing beyond the PRP is authorized"
grep -q 'SUPERVISOR WOKEN' "$SMOKE_LOG" || fail "$log" "restart: the failed retry never reached the supervisor"
[[ -s "$item/supervisor/decision_2.json" ]] || fail "$log" "restart: the failed retry did not produce a new decision (decision_2.json)"
[[ -s "$item/supervisor/ESCALATION.md" ]] || fail "$log" "restart: the failed retry did not raise a new escalation"
[[ "$(jq -r '.action' "$item/supervisor/decision_2.json")" == escalate ]] || fail "$log" "restart: decision_2.json is not an escalation"
[[ "$(status P1.M1.T1)" == Failed ]] || fail "$log" "restart: the re-escalated item is $(status P1.M1.T1), expected Failed"
[[ ! -e "$item/supervisor/ESCALATION.resolved.md" ]] || fail "$log" "restart: the handed-back escalation is still pending after its retry was dispatched"
arch=("$item/supervisor/escalations/"*-dispatched-ESCALATION.md(N))
(( ${#arch} == 1 )) || fail "$log" "restart: expected the dispatched escalation archived once, got ${#arch}"
cmp -s "${arch[1]}" "$root/escalation-run1.md" || fail "$log" "restart: the archived escalation is not the run-1 text"
log_has "$log" "[HALT] Escalated in this run" || fail "$log" "restart: the HALT gate does not name the escalation as this run's"
log_has "$log" "then just run prd again" || fail "$log" "restart: the HALT gate does not say a plain restart resumes"
ok "restart with an open escalation (cause unfixed): handed back, ONE intentional retry carrying the escalation, re-escalated once; run-1 escalation archived"

# --- run 2b: tasks.json edited around it (a raw tsk reset) -------------------
# The escalation file is what hands the item back, not the status: a reset that
# did not go through `prd task next-failed --retry` changes nothing - ONE
# dispatch as the intentional retry, never a bare Failed item's RESUME.
cp "$item/supervisor/ESCALATION.md" "$root/escalation-run2.md"
(cd "$root/project" && tsk -f "$SESSION/tasks.json" update P1.M1.T1 Planned >/dev/null)
run_pipeline escalate run2b; rc=$?
log="$root/log/run2b.log"
(( $(n_impl P1M1T1) == 1 )) || fail "$log" "out-of-band reset: expected ONE dispatch (the hand-back retry), got $(n_impl P1M1T1)"
grep -q 'RETRY AFTER ESCALATION' <<< "$(last_prompt P1M1T1)" || fail "$log" "out-of-band reset: the dispatch was not the intentional retry after an escalation"
[[ -s "$item/supervisor/ESCALATION.md" ]] || fail "$log" "out-of-band reset: the failed retry did not raise a new escalation"
[[ "$(status P1.M1.T1)" == Failed ]] || fail "$log" "out-of-band reset: the re-escalated item is $(status P1.M1.T1), expected Failed"
arch=("$item/supervisor/escalations/"*-dispatched-ESCALATION.md(N))
cmp -s "${arch[-1]}" "$root/escalation-run2.md" || fail "$log" "out-of-band reset: the dispatched escalation is not the run-2 text"
ok "out-of-band status reset with an open escalation: still handed back (ONE dispatch), re-escalated, the earlier escalation archived"

# --- run 3: the maintainer resolves it and hands the item back ---------------
print -r -- "# Resolution"$'\n'$'\n'"Run 1 failed on postgres-test DNS and run 2 was killed by the Docker cleanup." \
      "You are authorized ONE additional full gate run on the protected runner \`ghost-protected\`." \
      "Record its verdict and coverage." > "$item/supervisor/HUMAN_NOTES.md"
out=$(cd "$root/project" && HOME="$root/home" MATTERMOST_WEBHOOK_URL= PLAN_DIR=plan/001_a1b2c3d4 \
      zsh -f "$repo/run-prd.sh" task next-failed --retry 2>&1); rc=$?
print -r -- "$out" | grep -q 'Reset P1.M1.T1 from Failed to Planned for retry' || fail "/dev/null" "hand-back: \`prd task next-failed --retry\` did not reset the Failed TASK (rc $rc): $out"
[[ "$(status P1.M1.T1)" == Planned ]] || fail "/dev/null" "hand-back: the item is $(status P1.M1.T1), expected Planned"
[[ ! -e "$item/supervisor/ESCALATION.md" && -s "$item/supervisor/ESCALATION.resolved.md" ]] || fail "/dev/null" "hand-back: the open escalation was not marked resolved (history kept)"
grep -q 'Both permitted full-gate runs are spent' "$item/supervisor/ESCALATION.resolved.md" || fail "/dev/null" "hand-back: the resolved escalation lost the original text"
ok "explicit hand-back resets a Failed Task at task scope and marks the escalation resolved (history kept)"

run_pipeline resolved run3; rc=$?
log="$root/log/run3.log"
(( rc == 0 )) || fail "$log" "run 3: expected exit 0, got $rc"
(( $(n_impl P1M1T1) == 1 )) || fail "$log" "resolution: expected exactly ONE retry dispatch, got $(n_impl P1M1T1)"
grep -q 'SUPERVISOR WOKEN' "$SMOKE_LOG" && fail "$log" "resolution: the supervisor was woken although the maintainer resolved the blocker"
[[ -s "$item/supervisor/decision_4.json" ]] && fail "$log" "resolution: a duplicate escalation (decision_4.json) was written"
prompt=$(last_prompt P1M1T1)
grep -q 'RETRY AFTER ESCALATION' <<< "$prompt" || fail "$log" "resolution: the retry is not framed as an intentional retry after an escalation"
grep -q 'cut off while you were mid-flight' <<< "$prompt" && fail "$log" "resolution: the retry reused the stale interruption prompt"
grep -q 'Both permitted full-gate runs are spent' <<< "$prompt" || fail "$log" "resolution: the prompt does not carry the escalation"
grep -q 'ONE additional full gate run on the protected runner' <<< "$prompt" || fail "$log" "resolution: the prompt does not carry the maintainer's resolution"
[[ "$(status P1.M1.T1)" == Complete ]] || fail "$log" "run 3: the retried item is $(status P1.M1.T1), expected Complete"
[[ ! -e "$item/supervisor/ESCALATION.md" && ! -e "$item/supervisor/ESCALATION.resolved.md" ]] || fail "$log" "resolution: a dispatched escalation is still open/pending"
(( $(ls "$item/supervisor/escalations"/*-ESCALATION.md 2>/dev/null | wc -l) == 3 )) || fail "$log" "resolution: the dispatched escalations were not all archived (expected 3)"
ok "explicit resolution -> ONE intentional retry carrying the escalation and HUMAN_NOTES.md; no supervisor, item Complete, escalation archived"

# --- run 4: a genuine mid-flight interruption still resumes ------------------
make_project "$root/project2" Implementing
print -r -- "# PRP (stub)" > "$SESSION/P1M1T1/PRP.md"
git add -A && git commit -qm "interrupted mid-item" >/dev/null
seed_session "$root/project2" prd-impl-P1M1T1
run_pipeline resolved run4; rc=$?
log="$root/log/run4.log"
(( rc == 0 )) || fail "$log" "run 4: expected exit 0, got $rc"
(( $(n_impl P1M1T1) == 1 )) || fail "$log" "interruption: expected ONE dispatch of the item, got $(n_impl P1M1T1)"
prompt=$(last_prompt P1M1T1)
grep -q 'PIPELINE ORCHESTRATOR - RESUME' <<< "$prompt" && grep -q 'cut off while you were mid-flight' <<< "$prompt" \
    || fail "$log" "interruption: an Implementing item with session history and no escalation did not get the RESUME framing"
grep -q 'RETRY AFTER ESCALATION' <<< "$prompt" && fail "$log" "interruption: a never-escalated item was framed as a retry after escalation"
[[ "$(status P1.M1.T1)" == Complete ]] || fail "$log" "run 4: the resumed item is $(status P1.M1.T1), expected Complete"
ok "genuine mid-flight interruption (no escalation): RESUME framing unchanged, item Complete"

print -r -- ""
print -r -- "escalation-resume: all tests passed"

#!/usr/bin/env zsh
# End-to-end smoke test of run-prd.sh's project checks with stub agents.
#
# Runs the REAL pipeline (breakdown -> research -> implementation
# -> orchestrator-owned checks -> commit -> final gate -> validation) in a
# temporary git repo whose "agents" are shell functions injected through a fake
# HOME (~/.config/zsh/functions.zsh is sourced by the script). Needs tsk, mdsel,
# jq, python3 and git; skips otherwise. Run with: zsh -f tests/smoke-e2e.zsh
setopt pipefail
export MATTERMOST_WEBHOOK_URL=""   # a test never pings real chat; PRD_NOTIFY_CAPTURE gets what would be posted
for c in tsk mdsel jq python3 git; do
    (( $+commands[$c] )) || { print -r -- "smoke-e2e: skipped ($c not installed)"; exit 0; }
done
repo=${0:A:h:h}
root=$(mktemp -d -t prd-smoke.XXXXXX)
trap 'rm -rf "$root"' EXIT
fail() { print -r -- "FAIL: $*"; print -r -- "--- agent calls ---"; head -30 "$SMOKE_LOG" 2>/dev/null
        print -r -- "--- pipeline log (tail) ---"; grep -v '^\s*$' "$root/log/${STUB_IMPL_MODE:-broken}.log" 2>/dev/null | grep -v 'CONFIG\|RETRY\|^exit_status' | tail -40 | cut -c1-180; exit 1; }
ok()   { print -r -- "ok:   $*"; }

# --- fake HOME: the wrappers the pipeline will call --------------------------
mkdir -p "$root/home/.config/zsh" "$root/project/.prd" "$root/log"
cat > "$root/home/.config/zsh/functions.zsh" <<'STUBS'
# Stub wrappers for the smoke run: no model, no network; each writes what the
# pipeline expects and records that it was called.
SMOKE_LOG=${SMOKE_LOG:-/tmp/prd-smoke-log}
_stub_item() { print -r -- "$1" | grep -oE 'P[0-9]+(\.M[0-9]+)?(\.T[0-9]+)?(\.S[0-9]+)?' | head -1; }
# _agent_resolve probes every wrapper with an empty PATH (path=()) to display
# its leaf command: answer the probe without side effects.
_stub_probe() { (( ${#path} == 0 )) && { print -r -- "stub leaf: $1"; return 0; }; return 1; }
stub_breakdown() {
    _stub_probe stub_breakdown && return 0
    cat > /dev/null
    cat > tasks.json <<'J'
{"backlog":[{"type":"Phase","id":"P1","title":"Phase 1","status":"Planned","description":"Smoke phase.","milestones":[{"type":"Milestone","id":"P1.M1","title":"M1","status":"Planned","description":"Smoke milestone.","tasks":[{"type":"Task","id":"P1.M1.T1","title":"T1","status":"Planned","description":"Smoke task.","prd_selectors":[],"subtasks":[{"type":"Subtask","id":"P1.M1.T1.S1","title":"Add feature A","status":"Planned","story_points":1,"dependencies":[],"description":"Create src/app.txt containing the word feature."},{"type":"Subtask","id":"P1.M1.T1.S2","title":"Feature B depends on A","status":"Planned","story_points":1,"dependencies":["P1.M1.T1.S1"],"description":"Create src/b.txt containing the word beta."}]}]}]}]}
J
    print -r -- '{"result":"success"}'
}
stub_research() {
    _stub_probe stub_research && return 0
    local -a args=("$@"); local text; text=$(cat)
    if print -r -- "$text" | grep -q 'Create a PRP for'; then
        # Main path: "... Store it at <dir>/PRP.md."; background chain: "PRP file: <dir>/PRP.md."
        local dir=$(print -r -- "$text" | grep -oE '(Store it at|PRP file:) [^ ]+/PRP[.]md' | sed -E 's/^(Store it at|PRP file:) //; s#/PRP[.]md$##' | head -1)
        [[ -n "$dir" ]] || { print -r -- '{"result":"issue","message":"no PRP path in prompt"}'; return 0; }
        mkdir -p "$dir"; print -r -- "# PRP (stub)" > "$dir/PRP.md"
        print -r -- "research ${dir:t}" >> "$SMOKE_LOG"
    fi
    print -r -- '{"result":"success"}'
}
stub_cleanup() {
    print -r -- "cleanup" >> "$SMOKE_LOG"
    rm -f ./validate.sh ./validation_report.md ./validation_result.json
    print -r -- '{"result":"success"}'
}
stub_preflight() {
    _stub_probe stub_preflight && return 0
    local text; text=$(cat 2>/dev/null)
    local vf=$(print -r -- "$text" | sed -n 's/^Write your verdict as JSON to exactly this file: //p')
    print -r -- "preflight" >> "$SMOKE_LOG"
    if [[ "$STUB_IMPL_MODE" == broken ]]; then
        # Hold the verdict until S2 actually starts. Bound the old deadlock so
        # a regression fails the test rather than hanging the suite.
        local n
        for n in {1..300}; do
            grep -q '^impl P1.M1.T1.S2 ' "$SMOKE_LOG" && break
            sleep 0.05
        done
        grep -q '^impl P1.M1.T1.S2 ' "$SMOKE_LOG" || print -r -- 'preflight timed out' >> "$SMOKE_LOG"
        print -r -- 'preflight released' >> "$SMOKE_LOG"
    fi
    [[ -n "$vf" ]] && print -r -- '{"result":"ok"}' > "$vf"
    print -r -- '{"result":"ok"}'
}
stub_impl() {
    _stub_probe stub_impl && return 0
    local p="" sid=""; while (( $# )); do case $1 in -p) p=$2; shift;; --session-id) sid=$2; shift;; esac; shift; done
    if [[ -z "$p" && ! -t 0 ]]; then p=$(cat); fi
    if print -r -- "$p" | grep -q 'The validation report found issues'; then   # the post-validation fixer
        print -r -- "fixer $sid" >> "$SMOKE_LOG"
        [[ "$STUB_FIXER_MODE" == killed ]] && { print -r -- "fixer partial edit" >> src/app.txt; return 124; }
        print -r -- "note" >> src/app.txt; print -r -- '{"result":"success"}'; return 0
    fi
    local item=$(_stub_item "$p"); mkdir -p src
    print -r -- "impl $item ${p[1,40]}" >> "$SMOKE_LOG"
    if print -r -- "$p" | grep -q 'Confirm now that the work'; then
        print -r -- "confirm $item" >> "$SMOKE_LOG"; print -r -- '{"result":"success"}'; return 0
    fi
    if print -r -- "$p" | grep -q 'REQUIRED CHECK FAILED'; then
        print -r -- "fix $item" >> "$SMOKE_LOG"
        print -r -- "$p" | grep -m1 -E 'command: ' >> "$SMOKE_LOG"   # what the agent was told
        [[ "$STUB_IMPL_MODE" == blocked ]] && { print -r -- '{"result":"issue","message":"needs the STAGING_DB_URL credential to run the suite"}'; return 0; }
        print -r -- beta > src/b.txt; print -r -- '{"result":"success"}'; return 0
    fi
    case $item in
        *S1) print -r -- feature > src/app.txt
             if [[ "$STUB_IMPL_MODE" == broken ]]; then
                 local n
                 for n in {1..100}; do
                     grep -qx preflight "$SMOKE_LOG" && break
                     sleep 0.05
                 done
             fi
             [[ "$STUB_IMPL_MODE" == issue-confirm ]] && { print -r -- '{"result":"issue","message":"the typecheck is still running in the background (bg_run); I cannot wait for it in this session"}'; return 0; } ;;
        *S2) if [[ "$STUB_IMPL_MODE" == broken || "$STUB_IMPL_MODE" == blocked ]]; then print -r -- BEAT > src/b.txt; else print -r -- beta > src/b.txt; fi ;;
    esac
    print -r -- '{"result":"success"}'
}
stub_val() {   # validation agent (writes the verdict the pipeline reads; STUB_VAL_MODE=issues -> one issue)
    _stub_probe stub_val && return 0
    local text; text=$(cat)
    print -r -- "$text" | grep -q 'validation_report[.]md' && print -r -- "validate $*" >> "$SMOKE_LOG"
    if [[ "$STUB_VAL_MODE" == issues ]]; then
        print -r -- '{"hasIssues": true, "issueCount": 1}' > validation_result.json
        print -r -- "# Validation report (stub): ISSUE-1 src/app.txt lacks a trailing note" > validation_report.md
    else
        print -r -- '{"hasIssues": false, "issueCount": 0}' > validation_result.json
        print -r -- "# Validation report (stub)" > validation_report.md
    fi
    print -r -- '{"result":"success"}'
}
stub_supervisor() {   # stand-in for the failure supervisor: records every wake-up
    _stub_probe stub_supervisor && return 0
    cat > /dev/null
    print -r -- "SUPERVISOR WOKEN: $*" >> "$SMOKE_LOG"
    print -r -- '{"result":"success","message":"stub supervisor wrote no decision file"}'; return 0; }
stagecoach() { git commit -q -m "prd smoke: $(git diff --cached --name-only | head -3 | tr '\n' ' ')"; return 0; }
STUBS
zsh -n "$root/home/.config/zsh/functions.zsh" || fail 'stub file does not parse'

# --- the projects -------------------------------------------------------------
make_project() {
    mkdir -p "$1/.prd"; cd "$1"
    git init -q . && git config user.email smoke@t && git config user.name smoke
    git remote add origin git@github.com:acme/smoke.git
    print -r -- "# Smoke PRD" > PRD.md
    print -r -- "Feature A writes src/app.txt. Feature B writes src/b.txt and depends on A." >> PRD.md
    print -r -- '{"version":1,"checks":[' > .prd/checks.json
    print -r -- '{"name":"unit","command":"grep -q feature src/app.txt"},' >> .prd/checks.json
    print -r -- '{"name":"beta","command":"grep -q beta src/b.txt","paths":["src/b.txt"]},' >> .prd/checks.json
    print -r -- '{"name":"e2e","command":"test -f src/app.txt -a -f src/b.txt","stage":"final"}]}' >> .prd/checks.json
    # --skip-bug-finding is the bug-fix sub-run mode: the session dir IS the
    # PLAN_DIR (a bugfix/ subdir) and must already hold tasks.json.
    mkdir -p "$1/plan/001_a1b2c3d4/bugfix/001_e5f6a7b8"
    print -r -- '{"backlog":[{"type":"Phase","id":"P1","title":"Phase 1","status":"Planned","description":"Smoke phase.","milestones":[{"type":"Milestone","id":"P1.M1","title":"M1","status":"Planned","description":"Smoke milestone.","tasks":[{"type":"Task","id":"P1.M1.T1","title":"T1","status":"Planned","description":"Smoke task.","prd_selectors":[],"subtasks":[{"type":"Subtask","id":"P1.M1.T1.S1","title":"Add feature A","status":"Planned","story_points":1,"dependencies":[],"description":"Create src/app.txt containing the word feature."},{"type":"Subtask","id":"P1.M1.T1.S2","title":"Feature B depends on A","status":"Planned","story_points":1,"dependencies":["P1.M1.T1.S1"],"description":"Create src/b.txt containing the word beta."}]}]}]}]}' > "$1/plan/001_a1b2c3d4/bugfix/001_e5f6a7b8/tasks.json"
    git add -A && git commit -qm init
}
SESSION=plan/001_a1b2c3d4/bugfix/001_e5f6a7b8
export SMOKE_LOG="$root/log/agents.log"
make_project "$root/project"

run_pipeline() {   # <mode> → runs the real script in the current project; log to $root/log/<mode>.log
    local mode=$1
    : > "$SMOKE_LOG"; : > "$root/log/notify-$mode.txt"
    print -r -- "project $PWD" >> "$SMOKE_LOG"
    MATTERMOST_WEBHOOK_URL= PRD_NOTIFY_CAPTURE="$root/log/notify-$mode.txt" \
    HOME="$root/home" STUB_IMPL_MODE="$mode" \
    AGENT=stub_cleanup RESEARCH_AGENT=stub_research BREAKDOWN_AGENT=stub_breakdown IMPL_AGENT=stub_impl VALIDATION_AGENT=stub_val \
    BUG_FINDER_AGENT=stub_val CLASSIFIER_AGENT=stub_val SUPERVISOR_AGENT=stub_supervisor SUPERVISOR_SUMMARY_AGENT=stub_val \
    PREFLIGHT=true PREFLIGHT_AGENT=stub_preflight PLAN_DIR="$SESSION" PARALLEL_RESEARCH=true \
    zsh -f "$repo/run-prd.sh" --skip-bug-finding --no-tmux-panes "${@:2}" > "$root/log/$mode.log" 2>&1
}

# --- run 1: broken fix + the observed issue-while-check-running failure -------
# S2 first writes the wrong content (ordinary failure → fix loop, no supervisor);
# S1 reproduces the bg_run failure: the agent reports "issue" while a check is
# "running" — the pipeline runs the checks itself and asks it to confirm.
run_pipeline broken
rc=$?
log=$(cat "$root/log/broken.log")
(( rc == 0 )) || { print -r -- "$log" | tail -40; fail "pipeline exit $rc (expected 0)"; }
ok "pipeline completed with exit 0"
grep -qx 'research P1M1T1S1' "$SMOKE_LOG" || fail 'foreground research did not use RESEARCH_AGENT'
grep -qx 'research P1M1T1S2' "$SMOKE_LOG" || fail 'parallel research did not use RESEARCH_AGENT'
grep -qx cleanup "$SMOKE_LOG" || fail 'cleanup did not use AGENT'
ok "RESEARCH_AGENT handles foreground and parallel PRPs; AGENT handles cleanup"

# HARD RULE: S2 starts with a PRP even while its preflight is stalled.
n_start=$(grep -n '^preflight$' "$SMOKE_LOG" | head -1 | cut -d: -f1)
n_impl=$(grep -n '^impl P1.M1.T1.S2 ' "$SMOKE_LOG" | head -1 | cut -d: -f1)
n_end=$(grep -n '^preflight released$' "$SMOKE_LOG" | head -1 | cut -d: -f1)
(( 0 < n_start && n_start < n_impl && n_impl < n_end )) || fail 'S2 did not start during its preflight'
grep -q '^preflight timed out' "$SMOKE_LOG" && fail 'preflight held up implementation'
c=$(grep -cx preflight "$SMOKE_LOG")
(( c == 1 )) || fail "preflight ran $c times for P1.M1.T1.S2, expected exactly one pass in the background chain"
c=$(grep -c 'PREFLIGHT.*P1.M1.T1.S1' "$root/log/broken.log")
(( c == 0 )) || fail "the main path ran a preflight for P1.M1.T1.S1 ($c line(s)) - preflight is after research or not at all"
n_exec=$(grep -n '>>> EXECUTING P1.M1.T1.S1' "$root/log/broken.log" | head -1 | cut -d: -f1)
n_launch=$(grep -n 'AGENT.*impl P1.M1.T1.S1' "$root/log/broken.log" | head -1 | cut -d: -f1)
[[ -n "$n_exec" && -n "$n_launch" ]] || fail "no EXECUTING/impl launch pair for P1.M1.T1.S1"
c=$(sed -n "${n_exec},${n_launch}p" "$root/log/broken.log" | grep -c 'PREFLIGHT')
(( c == 0 )) || fail "a [PREFLIGHT] line sits between EXECUTING P1.M1.T1.S1 and its implementation launch"
ok "plan preflight: implementation started before the background verdict, never gated by it"
grep -q 'SUPERVISOR WOKEN' "$SMOKE_LOG" && fail "the supervisor was woken for routine work"
ok "the failure supervisor was never woken"
grep -q '^fix P1.M1.T1.S2$' "$SMOKE_LOG" || fail "no fix round for the broken item"
ok "ordinary failure went to a fix round of the same agent"
grep -q 'fix round 1/3' "$root/log/broken.log" || fail "fix round line missing"
grep -qE '^[[:space:]]*command: grep -q beta src/b[.]txt$' "$SMOKE_LOG" || fail "the fix prompt did not carry the exact command"
ok "the fix round carried the exact command"
first_result=$(setopt nonomatch; ls $SESSION/P1M1T1S2/checks/subtask-*.json 2>/dev/null | head -1)
[[ -n "$first_result" ]] || fail "no per-item check result recorded: $(setopt nonomatch; ls -R $SESSION/P1M1T1S2 2>&1 | head -20)"
jq -e '.failed == ["beta"]' "$first_result" >/dev/null || fail "the first result for S2 should record beta as failed: $(cat "$first_result" | head -c 600)"
ok "the failed outcome is recorded (not retried as a pass)"
ledger=$SESSION/checks/ledger.jsonl
[[ "$(jq -r 'select(.check=="beta") | .outcome' "$ledger" | tr '\n' ' ')" == "not_run failed passed " ]] || fail "ledger for beta: $(jq -r 'select(.check=="beta") | .outcome' "$ledger" | tr '\n' ' ')"
ok "ledger: beta not applicable at S1 (path-scoped), failed then passed at S2"
grep -q 'no checks are configured' "$root/log/broken.log" && fail "checks configured but reported as none"
grep -q 'deferred to the final gate: e2e' "$root/log/broken.log" || fail "deferral not reported"
ok "deferral of e2e recorded per item"
grep -q 'Release:\*\* ok' $SESSION/checks/final-gate-pre-validation.md || fail "final gate not ok: $(head -5 $SESSION/checks/final-gate-pre-validation.md)"
jq -e '.checks[] | select(.name=="e2e") | .outcome=="passed"' $SESSION/checks/final-gate-pre-validation-*.json >/dev/null || fail "e2e did not run at the final gate"
jq -e '.checks[] | select(.name=="e2e") | .outcome=="passed"' $SESSION/checks/final-gate-post-fix-*.json >/dev/null 2>&1 && fail "post-fix gate ran although the fixer did not"
ok "deferred e2e ran at the final gate on the integrated revision and released"
[[ "$(jq -r '[.. | objects | select(.id? == "P1.M1.T1.S1" or .id? == "P1.M1.T1.S2") | .status] | join(" ")' $SESSION/tasks.json)" == "Complete Complete" ]] || fail "items not Complete: $(jq -r '[.. | objects | select(.id? == "P1.M1.T1.S1" or .id? == "P1.M1.T1.S2") | .status] | join(" ")' $SESSION/tasks.json)"
git log --oneline | grep -q 'prd smoke' || fail "no commits made"
ok "both items Complete and committed"
grep -q 'Fixer will run' "$root/log/broken.log" && fail "the fixer ran after a CLEAN validation verdict"
ok "a clean validation verdict does not start the fixer"
[[ "$(jq -r .status $SESSION/validation/checkpoint.json 2>/dev/null)" == clean ]] || fail "no clean validation checkpoint: $(cat $SESSION/validation/checkpoint.json 2>&1)"
ok "validation is checkpointed (clean) in the session dir"

# --- run 1b: same code, validate again -> the checkpoint is reused ------------
run_pipeline revalidate-same -v
rc=$?
(( rc == 0 )) || { tail -30 "$root/log/revalidate-same.log"; fail "re-validation on unchanged code: exit $rc"; }
grep -q '^validate' "$SMOKE_LOG" && fail "the validation agent ran again on unchanged code"
grep -q 'Reusing the validation checkpoint' "$root/log/revalidate-same.log" || fail "no checkpoint-reuse message"
ok "unchanged code: validation checkpoint reused, validation agent not run"
run_pipeline revalidate-forced -v --revalidate
grep -q '^validate' "$SMOKE_LOG" || fail "--revalidate did not run the validation agent"
ok "--revalidate forces a fresh validation"

# --- run 2: the observed failure — the agent reports "issue" while its own
# background check is "running" (the check died with its session). The pipeline
# runs the declared checks itself; they pass; ONE confirmation; no supervisor.
make_project "$root/project2"
run_pipeline issue-confirm
rc=$?
log=$(cat "$root/log/issue-confirm.log")
(( rc == 0 )) || { print -r -- "$log" | tail -30; fail "issue-confirm: pipeline exit $rc"; }
grep -q 'SUPERVISOR WOKEN' "$SMOKE_LOG" && fail "issue-confirm: the supervisor was woken"
[[ "$(grep -c '^confirm P1.M1.T1.S1$' "$SMOKE_LOG")" == 1 ]] || fail "issue-confirm: expected exactly one confirmation re-prompt, got $(grep -c '^confirm ' "$SMOKE_LOG")"
[[ "$(grep -c '^fix ' "$SMOKE_LOG")" == 0 ]] || fail "issue-confirm: nothing failed, so no fix round"
ok "'issue' while a check ran: declared checks ran orchestrator-side, one confirmation, item Complete — no supervisor, no fix round"
grep -q 'The declared checks pass on the current tree' "$root/log/issue-confirm.log" || fail "issue-confirm: no confirmation message"
[[ "$(jq -r '[.. | objects | select(.id? == "P1.M1.T1.S1" or .id? == "P1.M1.T1.S2") | .status] | join(" ")' $SESSION/tasks.json)" == "Complete Complete" ]] || fail "issue-confirm: items not Complete"

# --- run 2b: validation finds an issue, the fixer is killed mid-way ----------
# The re-run must NOT validate again: it reuses the checkpoint and resumes the
# fixer in its own session (on top of the partial edit); a third run skips both.
make_project "$root/project-fix"
STUB_VAL_MODE=issues STUB_FIXER_MODE=killed run_pipeline fixer-killed
grep -q '^validate' "$SMOKE_LOG" || fail "fixer-killed: validation did not run"
fix_sid=$(sed -n 's/^fixer //p' "$SMOKE_LOG" | head -1)
[[ -n "$fix_sid" ]] || { tail -30 "$root/log/fixer-killed.log"; fail "fixer-killed: the fixer did not run"; }
[[ "$(jq -r .status $SESSION/validation/checkpoint.json)" == fixing ]] || fail "fixer-killed: checkpoint status $(jq -r .status $SESSION/validation/checkpoint.json), expected fixing"
ok "a killed fixer leaves the validation checkpoint in 'fixing'"
STUB_VAL_MODE=issues run_pipeline fixer-resume -v
rc=$?
(( rc == 0 )) || { tail -30 "$root/log/fixer-resume.log"; fail "fixer-resume: exit $rc"; }
grep -q '^validate' "$SMOKE_LOG" && fail "fixer-resume: validation ran again after only the fixer failed"
[[ "$(sed -n 's/^fixer //p' "$SMOKE_LOG" | head -1)" == "$fix_sid" ]] || fail "fixer-resume: fixer did not resume session $fix_sid: $(grep '^fixer' "$SMOKE_LOG")"
[[ "$(jq -r .status $SESSION/validation/checkpoint.json)" == fixed ]] || fail "fixer-resume: checkpoint status $(jq -r .status $SESSION/validation/checkpoint.json), expected fixed"
ok "re-run after a failed fixer: no re-validation, the fixer resumes its own session, checkpoint -> fixed"
STUB_VAL_MODE=issues run_pipeline fixer-done -v
grep -qE '^(validate|fixer)' "$SMOKE_LOG" && fail "fixer-done: an agent ran again on fixed, unchanged code: $(grep -E '^(validate|fixer)' "$SMOKE_LOG")"
ok "fixed + unchanged code: neither validation nor fixer runs again"

# --- run 3: blocked agent escalates with evidence (no endless fix rounds) ----
make_project "$root/project3"
run_pipeline blocked
rc=$?
log=$(cat "$root/log/blocked.log")
(( rc == 1 )) || { print -r -- "$log" | tail -30; fail "blocked agent: expected exit 1 (HALT), got $rc"; }
grep -q 'SUPERVISOR WOKEN' "$SMOKE_LOG" || { print -r -- "$log" | tail -30; fail "a blocked agent (credential) must reach the supervisor"; }
ok "blocked agent (needs a credential) reached the supervisor after ONE fix round"
[[ "$(grep -c '^fix P1.M1.T1.S2$' "$SMOKE_LOG")" == 1 ]] || fail "more than one fix round for a blocked agent"
esc=$(ls $SESSION/P1M1T1S2/supervisor/ESCALATION.md 2>/dev/null)
[[ -n "$esc" ]] || { print -r -- "$log" | tail -30; fail "no ESCALATION.md"; }
grep -q 'command: grep -q beta src/b.txt' "$esc" || fail "escalation lacks the exact command"
grep -q 'STAGING_DB_URL' "$esc" || fail "escalation lacks the blocker"
grep -q 'Remaining blocker' "$esc" || fail "escalation lacks the remaining blocker section"
ok "escalation carries the exact command, terminal result and remaining blocker"
# The human notification names the real project: absolute root, origin, branch,
# host, full session dir and pipeline PID - never just a directory basename.
proj="$root/project3"
note="$root/log/notify-blocked.txt"
[[ -s "$note" ]] || fail "the escalation ping was not captured (PRD_NOTIFY_CAPTURE)"
br=$(git -C "$proj" branch --show-current)
grep -qF "**Project:** \`$proj\`" "$note" || fail "notification lacks the absolute project root"
grep -qF "\`github.com/acme/smoke\`" "$note" || fail "notification lacks the repo origin"
grep -qF "branch \`$br\`" "$note" || fail "notification lacks the branch"
grep -qF 'host `' "$note" || fail "notification lacks the host"
grep -qF "**Session:** \`$proj/$SESSION\`" "$note" || fail "notification lacks the full session dir"
grep -qF 'pipeline PID ' "$note" || fail "notification lacks the pipeline PID"
grep -qF "Resume: fix the cause, then run \`cd $proj && prd\` again" "$note" || fail "notification's resume line is not runnable as is"
grep -qE 'needs you\*\* — \`[^\`/]+\`' "$note" && fail "notification still leads with a bare directory basename"
ok "notification identifies the project (root, origin, branch, host, session, PID); resume line is runnable as is"
print -r -- ""
print -r -- "smoke-e2e: all tests passed"

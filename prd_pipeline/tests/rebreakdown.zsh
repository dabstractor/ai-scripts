#!/usr/bin/env zsh
# Mid-session re-breakdown (prompt choice 1 / --rebreakdown) and the task
# schema gate.
#   A. the real functions, extracted from run-prd.sh, against a temp git repo
#      with the real tsk: validator mirror, archive / canonicalise / retire
#   B. the REAL pipeline end to end with stub agents: an "Obsolete" tree is
#      repaired once (never committed), a persistent one restores the backup
#      and exits 1; prompt choice 1 and --rebreakdown both reach the breakdown
#      agent with its system prompt and restart on the new tree.
# Needs tsk, jq, python3, git (mdsel for part B); skips otherwise.
# Run with: zsh -f tests/rebreakdown.zsh
setopt pipefail
export MATTERMOST_WEBHOOK_URL=""
for c in tsk jq python3 git; do
    (( $+commands[$c] )) || { print -r -- "rebreakdown: skipped ($c not installed)"; exit 0 }
done
repo=${0:A:h:h}
src=${PRD_SCRIPT:-$repo/run-prd.sh}
root=$(mktemp -d -t prd-rebreak.XXXXXX)
trap 'rm -rf "$root"' EXIT
fail() { print -r -- "FAIL: rebreakdown: $*"; exit 1 }
ok()   { print -r -- "ok:   rebreakdown: $*" }
extract() { awk -v fn="$1" '$0 ~ "^"fn"\\(\\) \\{" {p=1} p {print} p && /^}$/ {exit}' "$src"; }

# ---------------------------------------------------------------- Part A ----
A="$root/a"; mkdir -p "$A/session" && cd "$A" || exit 1
git init -q && git config user.email t@t && git config user.name t
for f in tasks_schema_errors _rebreak_ids_removed _rebreak_ids_changed _rebreak_retire_prps canonicalize_task_ids rebreakdown_finish; do
    [[ -n "$(extract $f)" ]] || fail "$f not found in $src"
    eval "$(extract $f)"
done
export TASKS_FILE="$A/tasks.json" SESSION_DIR="$A/session"
mk() {  # mk <file> : T1{S1 Complete, S2 Planned} + T2{S1 <status>}
    jq -n --arg st "${2:-Planned}" '
def sub(id;t;st;deps): {type:"Subtask",id:id,title:t,status:st,story_points:1,dependencies:deps,context_scope:"c",prd_selectors:[]};
{backlog:[{type:"Phase",id:"P1",title:"Phase",status:"Planned",description:"d",milestones:[{type:"Milestone",id:"P1.M1",title:"M1",status:"Planned",description:"d",tasks:[
 {type:"Task",id:"P1.M1.T1",title:"T1",status:"Planned",description:"d",subtasks:[sub("P1.M1.T1.S1";"s1";"Complete";[]),sub("P1.M1.T1.S2";"s2";"Planned";["P1.M1.T1.S1"])]},
 {type:"Task",id:"P1.M1.T2",title:"Old feature",status:"Planned",description:"Old work.",subtasks:[sub("P1.M1.T2.S1";"s1";$st;[])]}]}]}]}' > "$1"
}
st() { jq -r --arg i "$1" '[..|objects|select(.id?==$i)|.status][0]' "$TASKS_FILE"; }

mk tasks.json
tasks_schema_errors tasks.json >/dev/null || fail "validator rejects a valid tree: $(tasks_schema_errors tasks.json)"
ok "tasks_schema_errors accepts a valid tree"
jq '(.. | objects | select(.id? == "P1.M1.T2.S1") | .status) |= "Obsolete"' tasks.json > bad.json
out=$(tasks_schema_errors bad.json); rc=$?
(( rc == 1 )) || fail "Obsolete tree: expected rc 1, got $rc"
[[ "$out" == *'backlog[0].milestones[0].tasks[1].subtasks[0].status: found "Obsolete", expected one of Planned'* ]] || fail "Obsolete tree: $out"
jq 'walk(if type == "object" and .id? == "P1.M1.T2" then .type = "task" elif type == "object" and .id? == "P1.M1.T2.S1" then del(.dependencies) else . end)' tasks.json > bad2.json
out=$(tasks_schema_errors bad2.json)
[[ "$out" == *'tasks[1].type: found "task", expected "Task"'* && "$out" == *'subtasks[0].dependencies: found "<missing>"'* ]] || fail "type/dependencies defects: $out"
print -r -- '{' > bad3.json; tasks_schema_errors bad3.json >/dev/null; (( $? == 2 )) || fail "unparseable file: expected rc 2"
ok "tasks_schema_errors reports status, type, missing-field and unparseable defects (tsk rules)"

# A2: T1 removed, T2 untouched but left at its old id -> T1's dir is archived
# first, T2's dir follows the renumbering and its Ready PRP is kept.
mk tasks.json; mk backup.json
for d in P1M1T1 P1M1T2; do mkdir -p "session/$d"; print -r -- "# PRP $d" > "session/$d/PRP.md"; done
jq 'del(.backlog[0].milestones[0].tasks[0]) | .backlog[0].milestones[0].tasks[0].subtasks[0].status = "Ready"' tasks.json > new.json && mv new.json tasks.json
[[ "$(_rebreak_ids_removed backup.json | tr '\n' ' ')" == "P1.M1.T1 P1.M1.T1.S1 P1.M1.T1.S2 " ]] || fail "removed ids: $(_rebreak_ids_removed backup.json | tr '\n' ' ')"
rebreakdown_finish backup.json stamp "$A/session/rebreakdown/removed-stamp" >/dev/null || fail "finish rejected a valid re-breakdown"
[[ -f session/P1M1T1/PRP.md && "$(cat session/P1M1T1/PRP.md)" == "# PRP P1M1T2" ]] || fail "the surviving item's work dir did not follow the renumbering"
[[ -f session/rebreakdown/removed-stamp/P1M1T1/PRP.md ]] || fail "removed item's work dir not archived"
[[ ! -d session/P1M1T2 ]] || fail "old dir P1M1T2 still present"
[[ "$(st P1.M1.T1.S1)" == Ready ]] || fail "untouched item lost its status: $(st P1.M1.T1.S1)"
[[ "${REBREAK_REMOVED_IDS[*]}" == "P1.M1.T1 P1.M1.T1.S1 P1.M1.T1.S2" ]] || fail "REBREAK_REMOVED_IDS='${REBREAK_REMOVED_IDS[*]}'"
(( ${#REBREAK_CHANGED_IDS} == 0 )) || fail "untouched item reported as changed: ${REBREAK_CHANGED_IDS[*]}"
ok "finish: removed item archived, surviving item renumbered with its PRP and Ready status kept"

# A3: same ids, one subtask rewritten -> its PRP is retired and it is Planned.
mk tasks.json; mk backup.json; mkdir -p session/P1M1T2S1 && print -r -- "# PRP old" > session/P1M1T2S1/PRP.md   # a subtask's PRP sits under its own id dir
tsk -f tasks.json update P1.M1.T2.S1 Ready >/dev/null
jq '.backlog[0].milestones[0].tasks[1].subtasks[0].title = "Rewritten"' tasks.json > new.json && mv new.json tasks.json
rebreakdown_finish backup.json stamp2 "$A/session/rebreakdown/removed-stamp2" >/dev/null || fail "finish rejected a rewrite"
ls session/P1M1T2S1/supervisor/PRP.superseded-stamp2.md >/dev/null 2>&1 || fail "rewritten item's PRP not retired"
[[ "$(st P1.M1.T2.S1)" == Planned ]] || fail "rewritten item not back to Planned"
[[ "${REBREAK_CHANGED_IDS[*]}" == "P1.M1.T2.S1" ]] || fail "REBREAK_CHANGED_IDS='${REBREAK_CHANGED_IDS[*]}'"
ok "finish: rewritten item's PRP retired (supervisor/PRP.superseded-<stamp>.md), status reset to Planned"

# A4: an invalid file is rejected and restored byte-for-byte.
mk backup.json; jq '(.. | objects | select(.id? == "P1.M1.T2.S1") | .status) |= "Obsolete"' backup.json > tasks.json
rebreakdown_finish backup.json s3 "$A/session/rebreakdown/removed-s3" >/dev/null && fail "finish accepted an Obsolete tree"
cmp -s backup.json tasks.json || fail "rejected file not restored"
ok "finish: an invalid tree is rejected and the previous file restored"

unset TASKS_FILE SESSION_DIR   # Part A exported them; the pipeline must resolve the session's own files

# ---------------------------------------------------------------- Part B ----
(( $+commands[mdsel] )) || { print -r -- "rebreakdown: part B skipped (mdsel not installed)"; exit 0 }
mkdir -p "$root/home/.config/zsh" "$root/log"
cat > "$root/home/.config/zsh/functions.zsh" <<'STUBS'
RB_LOG=${RB_LOG:-/tmp/prd-rebreak-log}
_stub_probe() { (( ${#path} == 0 )) && { print -r -- "stub leaf: $1"; return 0 }; return 1 }
_rb_tree() {   # writes tasks.json: T1{S1 Complete, S2 Planned} + $1 (extra subtasks); an "old feature" task is removed by a re-breakdown
jq -n --argjson extra "$1" '
def sub(id;t;st;d): {type:"Subtask",id:id,title:t,status:st,story_points:1,dependencies:[],description:d,context_scope:"",prd_selectors:[]};
{backlog:[{type:"Phase",id:"P1",title:"Phase",status:"Planned",description:"d",milestones:[{type:"Milestone",id:"P1.M1",title:"M1",status:"Planned",description:"d",tasks:[
 {type:"Task",id:"P1.M1.T1",title:"Features",status:"Planned",description:"d",subtasks:[
   sub("P1.M1.T1.S1";"Feature A";"Complete";"Create src/a.txt containing alpha."),
   sub("P1.M1.T1.S2";"Feature B";"Planned";"Create src/b.txt containing beta.")] + $extra}]}]}]}' > "${TASKS_FILE:-tasks.json}"
}
_rb_obsolete() { jq '.backlog[0].milestones[0].tasks[0].subtasks[1].status = "Obsolete"' "${TASKS_FILE:-tasks.json}" > t.tmp && mv t.tmp "${TASKS_FILE:-tasks.json}"; }
RB_N=0
stub_breakdown() {
    _stub_probe stub_breakdown && return 0
    local text; text=$(cat)
    local repair=0 brief=0
    print -r -- "$text" | grep -q 'REJECTED by the orchestrator' && repair=1
    print -r -- "$text" | grep -q 'hard left turn' && brief=1
    if (( repair )) || print -r -- "$text" | grep -q 'RE-BREAKDOWN OF AN IN-PROGRESS'; then
        RB_N=$(( RB_N + 1 ))
        print -r -- "REBREAKDOWN call=$RB_N repair=$repair brief=$brief sys=$(print -r -- "$*" | grep -c -- '--system-prompt') sid=$(print -r -- "$*" | grep -oE -- '--session-id [^ ]+' | cut -d' ' -f2) tree=$(print -r -- "$text" | grep -c '"backlog"') prd=$(print -r -- "$text" | grep -c '## The current resolved PRD')" >> "$RB_LOG"
        if [[ "$RB_MODE" == obsolete-always ]] || { [[ "$RB_MODE" == obsolete-once ]] && (( ! repair )); }; then
            _rb_tree '[]'; _rb_obsolete; print -r -- '{"result":"success"}'; return 0
        fi
        _rb_tree '[{"type":"Subtask","id":"P1.M1.T1.S3","title":"Feature C","status":"Planned","story_points":1,"dependencies":["P1.M1.T1.S2"],"description":"Create src/c.txt containing gamma.","context_scope":"","prd_selectors":[]}]'
        print -r -- '{"result":"success"}'; return 0
    fi
    print -r -- "BREAKDOWN initial sys=$(print -r -- "$*" | grep -c -- '--system-prompt')" >> "$RB_LOG"
    _rb_tree '[]'
    print -r -- '{"result":"success"}'
}
stub_research() {
    _stub_probe stub_research && return 0
    local text; text=$(cat)
    local dir=$(print -r -- "$text" | grep -oE '(Store it at|PRP file:) [^ ]+/PRP[.]md' | sed -E 's/^(Store it at|PRP file:) //; s#/PRP[.]md$##' | head -1)
    [[ -n "$dir" ]] && { mkdir -p "$dir"; print -r -- "# PRP (stub)" > "$dir/PRP.md"; }
    print -r -- '{"result":"success"}'
}
stub_preflight() {
    _stub_probe stub_preflight && return 0
    local text; text=$(cat 2>/dev/null)
    local vf=$(print -r -- "$text" | sed -n 's/^Write your verdict as JSON to exactly this file: //p')
    [[ -n "$vf" ]] && print -r -- '{"result":"ok"}' > "$vf"
    print -r -- '{"result":"ok"}'
}
stub_impl() {
    _stub_probe stub_impl && return 0
    local p="" item; while (( $# )); do case $1 in -p) p=$2; shift;; esac; shift; done
    item=$(print -r -- "$p" | grep -oE 'P[0-9]+(\.M[0-9]+)?(\.T[0-9]+)?(\.S[0-9]+)?' | head -1)
    print -r -- "$p" | grep -q 'Confirm now that the work' && { print -r -- "confirm $item" >> "$RB_LOG"; print -r -- '{"result":"success"}'; return 0; }
    print -r -- "impl $item" >> "$RB_LOG"; mkdir -p src
    case $item in *S2) print -r -- beta > src/b.txt ;; *S3) print -r -- gamma > src/c.txt ;; esac
    print -r -- '{"result":"success"}'
}
stub_val() {
    _stub_probe stub_val && return 0
    cat > /dev/null
    print -r -- '{"hasIssues": false, "issueCount": 0}' > validation_result.json
    print -r -- "# Validation report (stub)" > validation_report.md
    print -r -- '{"result":"success"}'
}
stub_bugfinder() {   # clean verdict written where the contract asks (the newest bugfix/ session dir)
    _stub_probe stub_bugfinder && return 0
    cat > /dev/null
    local d; d=$(ls -d plan/*/bugfix/[0-9]*_* 2>/dev/null | tail -1)
    [[ -n "$d" ]] && print -r -- '{ "hasBugs": false, "bugs": [], "summary": "none", "recommendations": [] }' > "$d/bug_hunt_result.json"
    print -r -- '{ "hasBugs": false, "bugs": [], "summary": "none", "recommendations": [] }'
}
stagecoach() { git commit -q -m "prd test: $(git diff --cached --name-only | head -3 | tr '\n' ' ')"; return 0; }
STUBS
zsh -n "$root/home/.config/zsh/functions.zsh" || fail "stub file does not parse"

R=$(extract resolve_prd_content); [[ -n "$R" ]] || fail "resolve_prd_content not found"
resolved() { PRD_INCLUDE_MAX_DEPTH=10 zsh -f -c "typeset -A _PRD_INCLUDE_STACK; _PRD_INCLUDE_STACK=(); $R; resolve_prd_content PRD.md"; }
mk_project() {   # <dir> <mode>: a project whose session 001 is mid-flight (S2 Planned) on an older PRD
    mkdir -p "$1/src" && cd "$1" || exit 1
    git init -q . && git config user.email t@t && git config user.name t
    git remote add origin git@github.com:acme/rb.git
    print -r -- "# Features" > PRD.md
    print -r -- "Feature A writes src/a.txt. Feature B writes src/b.txt." >> PRD.md
    print -r -- alpha > src/a.txt
    h=$(resolved | sha256sum | cut -c1-12)
    SID="plan/001_$h"; mkdir -p "$SID/P1M1T2S1"
    resolved > "$SID/prd_snapshot.md"              # exactly what write_resolved_prd writes at session start
    print -r -- "# PRP old feature" > "$SID/P1M1T2S1/PRP.md"   # the old subtask was researched before the change
    cat > "$SID/tasks.json" <<'JSON'
{"backlog":[{"type":"Phase","id":"P1","title":"Phase","status":"Planned","description":"d","milestones":[{"type":"Milestone","id":"P1.M1","title":"M1","status":"Planned","description":"d","tasks":[{"type":"Task","id":"P1.M1.T1","title":"Features","status":"Planned","description":"d","subtasks":[{"type":"Subtask","id":"P1.M1.T1.S1","title":"Feature A","status":"Complete","story_points":1,"dependencies":[],"description":"Create src/a.txt containing alpha.","context_scope":"","prd_selectors":[]},{"type":"Subtask","id":"P1.M1.T1.S2","title":"Feature B","status":"Planned","story_points":1,"dependencies":[],"description":"Create src/b.txt containing beta.","context_scope":"","prd_selectors":[]}]},{"type":"Task","id":"P1.M1.T2","title":"Old feature","status":"Planned","description":"Old work the new PRD dropped.","subtasks":[{"type":"Subtask","id":"P1.M1.T2.S1","title":"Old","status":"Ready","story_points":1,"dependencies":[],"description":"Old work.","context_scope":"","prd_selectors":[]}]}]}]}]}
JSON
    print -r -- "Feature C writes src/c.txt." >> PRD.md   # the hard left turn, after the breakdown
    git add -A && git commit -qm seed
}
export RB_LOG="$root/log/agents.log"
run_pipeline() {   # <stub mode> <stdin> [args...] → log in $root/log/<mode>.log
    local mode=$1 input=$2; shift 2
    : > "$RB_LOG"
    print -r -- "$input" | HOME="$root/home" RB_MODE="$mode" \
        AGENT=stub_research BREAKDOWN_AGENT=stub_breakdown IMPL_AGENT=stub_impl VALIDATION_AGENT=stub_val \
        BUG_FINDER_AGENT=stub_bugfinder CLASSIFIER_AGENT=stub_val SUPERVISOR_AGENT=stub_val SUPERVISOR_SUMMARY_AGENT=stub_val \
        PREFLIGHT_AGENT=stub_preflight \
        zsh -f "$src" --no-tmux-panes "$@" > "$root/log/$mode.log" 2>&1
}
tail_log() { grep -v '^\s*$' "$1" | grep -v '^\[CONFIG\]' | sed 's/\x1b\[[0-9;]*m//g' | tail -25 | cut -c1-220; }
statuses() { jq -c '[..|objects|select(.id? and .status?)|{(.id):.status}]|add' "$1/tasks.json"; }

# B1: --rebreakdown with a brief; the first tree carries "Obsolete" -> ONE
# repair round with the validator's words; the new tree is committed, the old
# feature's work dir archived, the snapshot refreshed and the run restarts.
mk_project "$root/p1" obsolete-once
run_pipeline obsolete-once "" --rebreakdown-brief="hard left turn" --rebreakdown
rc=$?; log="$root/log/obsolete-once.log"
(( rc == 0 )) || { tail_log "$log"; fail "b1: exit $rc (expected 0)"; }
grep -q 'How would you like to proceed' "$log" && fail "b1: --rebreakdown still asked the PRD-changed question"
grep -q 'REBREAKDOWN.*Asking the breakdown agent (stub_breakdown' "$log" || { tail_log "$log"; fail "b1: the breakdown agent was not the one re-breaking"; }
grep -q 'rejects - one repair round' "$log" || fail "b1: the Obsolete tree was not sent back for repair"
grep -q 'found "Obsolete"' "$log" || fail "b1: the validator report did not quote the defect"
[[ "$(grep -c '^REBREAKDOWN' "$RB_LOG")" == 2 ]] || fail "b1: expected 2 breakdown calls, got: $(grep -c '^REBREAKDOWN' "$RB_LOG")"
grep -qE '^REBREAKDOWN call=1 repair=0 brief=1 sys=1 sid=prd-rebreakdown-001_[0-9a-f]{12}-[0-9-]+ tree=0 prd=1$' "$RB_LOG" || fail "b1: the resolved PRD must be inline (breakdown sees it all): $(grep '^REBREAKDOWN call=1' "$RB_LOG")"
S=$(ls -d "$root"/p1/plan/001_* | head -1)
sid1=$(grep '^REBREAKDOWN call=1' "$RB_LOG" | sed -E 's/.*sid=([^ ]+).*/\1/'); sid2=$(grep '^REBREAKDOWN call=2' "$RB_LOG" | sed -E 's/.*sid=([^ ]+).*/\1/')
[[ "$sid1" == "$sid2" ]] || fail "b1: the repair round did not continue the fresh session ($sid1 vs $sid2)"
grep -q 'fresh session, [0-9]*KB prompt' "$log" || fail "b1: no prompt-size line"   # the full PRD and the full diff are inline (the breakdown must see it all); the tree is an outline
kb=$(sed -nE 's/.*fresh session, ([0-9]+)KB prompt.*/\1/p' "$log" | head -1); (( kb > 0 && kb < 64 )) || fail "b1: prompt size ${kb}KB"
ls "$S"/rebreakdown/evidence-*/prd_current.md "$S"/rebreakdown/evidence-*/prd.diff "$S"/rebreakdown/evidence-*/tree_outline.txt >/dev/null 2>&1 || fail "b1: evidence files missing"
grep -q 'Feature C' "$S"/rebreakdown/evidence-*/prd.diff || fail "b1: the diff does not show the PRD change"
grep -q 'P1.M1.T1.S2  \[Planned\] 1sp deps=  Feature B' "$S"/rebreakdown/evidence-*/tree_outline.txt || fail "b1: outline: $(head -3 "$S"/rebreakdown/evidence-*/tree_outline.txt)"
git -C "$root/p1" log --oneline | grep -q 'Re-breakdown' || fail "b1: no re-breakdown commit"
[[ "$(cat "$S"/rebreakdown/applied-*.txt)" == "$(cd "$root/p1" && resolved | sha256sum | cut -c1-12)" ]] || fail "b1: applied marker does not record the PRD hash: $(cat "$S"/rebreakdown/applied-*.txt)"
jq -e --arg f "$(cat "$S/agents/breakdown-session.json")" '.session | startswith("prd-rebreakdown-")' "$S/agents/breakdown-session.json" >/dev/null || fail "b1: the breakdown registry still points at the original session: $(jq -r .session "$S/agents/breakdown-session.json")"
S=$(ls -d "$root"/p1/plan/001_* | head -1)
jq -e '.. | objects | select(.status? == "Obsolete")' "$S/tasks.json" >/dev/null && fail "b1: an Obsolete status survived"
jq -e '[..|objects|select(.id?=="P1.M1.T1.S2" or .id?=="P1.M1.T1.S3")|.status] == ["Complete","Complete"]' "$S/tasks.json" >/dev/null || fail "b1: S2/S3: $(statuses "$S")"
jq -e '[..|objects|select(.id?=="P1.M1.T2")]|length == 0' "$S/tasks.json" >/dev/null || fail "b1: removed task still in the tree"
ls "$S"/rebreakdown/removed-*/P1M1T2S1/PRP.md >/dev/null 2>&1 || fail "b1: removed item's work dir not archived"
grep -q 'archived the work dir of removed item P1.M1.T2.S1' "$log" || fail "b1: archive line missing"
cmp -s <(cd "$root/p1" && resolved) "$S/prd_snapshot.md" || fail "b1: snapshot not refreshed after the re-breakdown"
git -C "$root/p1" log --oneline | grep -q 'Re-breakdown: task list rebuilt for the current PRD (user)' || fail "b1: no re-breakdown commit"
grep -q 'Restarting the pipeline on the new task tree' "$log" || fail "b1: the run did not restart on the new tree"
[[ "$(grep -c '^impl ' "$RB_LOG")" == 2 ]] || fail "b1: expected S2 and S3 to be implemented after the restart: $(grep '^impl ' "$RB_LOG" | tr '\n' ' ')"
ok "--rebreakdown: breakdown agent + system prompt + brief, Obsolete repaired once, removed item archived, snapshot refreshed, restarted, S2+S3 done"

# B1b: the size cap refuses to send an oversized prompt - nothing is sent.
mk_project "$root/p1b" ok
S=$(ls -d "$root"/p1b/plan/001_* | head -1); cp "$S/tasks.json" "$root/p1b.before.json"
REBREAKDOWN_PROMPT_MAX_KB=1 run_pipeline ok "" --rebreakdown
rc=$?; log="$root/log/ok.log"
(( rc == 1 )) || fail "b1b: expected exit 1 under the cap, got $rc"
grep -q 'above REBREAKDOWN_PROMPT_MAX_KB=1' "$log" || fail "b1b: no cap message"
[[ "$(grep -c '^REBREAKDOWN' "$RB_LOG")" == 0 ]] || fail "b1b: the agent was launched despite the cap"
cmp -s "$root/p1b.before.json" "$S/tasks.json" || fail "b1b: tasks.json changed under the cap"
ok "REBREAKDOWN_PROMPT_MAX_KB: an oversized prompt is refused before any token is spent"

# B2: a tree that stays invalid -> previous tree restored byte-for-byte, nothing
# committed, snapshot untouched, exit 1.
mk_project "$root/p2" obsolete-always
S=$(ls -d "$root"/p2/plan/001_* | head -1); cp "$S/tasks.json" "$root/p2.before.json"
run_pipeline obsolete-always "" --rebreakdown
rc=$?; log="$root/log/obsolete-always.log"
(( rc == 1 )) || { tail_log "$log"; fail "b2: expected exit 1, got $rc"; }
cmp -s "$root/p2.before.json" "$S/tasks.json" || fail "b2: tasks.json not restored"
[[ "$(sha256sum < "$S/prd_snapshot.md" | cut -c1-12)" == "${${S:t}#001_}" ]] || fail "b2: snapshot was refreshed although the re-breakdown was rejected"
git -C "$root/p2" log --oneline | grep -q 'Re-breakdown' && fail "b2: a rejected re-breakdown was committed"
grep -q 'restored from' "$log" || fail "b2: no restore message"
[[ "$(grep -c '^REBREAKDOWN' "$RB_LOG")" == 2 ]] || fail "b2: expected exactly one repair round"
ok "persistent Obsolete: one repair round, then the previous tree is restored, nothing committed, snapshot untouched, exit 1"

# B3: prompt choice 1 (PRD changed, session incomplete) takes the same road.
mk_project "$root/p3" ok
run_pipeline ok "1
"
rc=$?; log="$root/log/ok.log"
(( rc == 0 )) || { tail_log "$log"; fail "b3: exit $rc (expected 0)"; }
grep -q 'How would you like to proceed' "$log" || fail "b3: the PRD-changed question was not asked"
grep -q 'breakdown agent re-breakdown' "$log" || fail "b3: option 1 is not described as a re-breakdown"
grep -q 'REBREAKDOWN.*Asking the breakdown agent (stub_breakdown' "$log" || { tail_log "$log"; fail "b3: choice 1 did not reach the breakdown agent"; }
grep -qE '^REBREAKDOWN call=1 repair=0 brief=0 sys=1 sid=prd-rebreakdown-.* tree=0 prd=1$' "$RB_LOG" || fail "b3: $(grep '^REBREAKDOWN\|^BREAKDOWN' "$RB_LOG" | tr '\n' ' ')"
S=$(ls -d "$root"/p3/plan/001_* | head -1)
jq -e '[..|objects|select(.id?=="P1.M1.T1.S2" or .id?=="P1.M1.T1.S3")|.status] == ["Complete","Complete"]' "$S/tasks.json" >/dev/null || fail "b3: S2/S3: $(statuses "$S")"
git -C "$root/p3" log --oneline | grep -q 'Re-breakdown: task list rebuilt for the current PRD (integrate)' || fail "b3: no integrate commit"
ok "prompt choice 1: the breakdown agent re-breaks, the run restarts and finishes the new items"

# B5: a completed re-breakdown whose snapshot refresh was lost or clobbered: the
# applied marker (PRD hash) makes the next run refresh the snapshot and resume -
# no question, no second breakdown.
mk_project "$root/p5" ok
S=$(ls -d "$root"/p5/plan/001_* | head -1)
h=$(cd "$root/p5" && resolved | sha256sum | cut -c1-12)
mkdir -p "$S/rebreakdown"; print -r -- "$h" > "$S/rebreakdown/applied-test.txt"
run_pipeline ok ""
rc=$?; log="$root/log/ok.log"
(( rc == 0 )) || { tail_log "$log"; fail "b5: exit $rc (expected 0)"; }
grep -q 'How would you like to proceed' "$log" && fail "b5: asked for a breakdown although the tree was already re-broken for this PRD"
grep -q 'already re-broken for this exact PRD' "$log" || { tail_log "$log"; fail "b5: no self-heal message"; }
grep -q '^REBREAKDOWN' "$RB_LOG" && fail "b5: the breakdown agent ran again"
[[ "$(sha256sum < "$S/prd_snapshot.md" | cut -c1-12)" == "$h" ]] || fail "b5: snapshot not refreshed"
jq -e '[..|objects|select(.id?=="P1.M1.T1.S2")|.status][0] == "Complete"' "$S/tasks.json" >/dev/null || fail "b5: S2 not implemented after the self-heal"
git -C "$root/p5" log --oneline | grep -q 'Refresh prd_snapshot (stale; no breakdown needed)' || fail "b5: no snapshot-refresh commit"
ok "stale snapshot after a completed re-breakdown: refreshed automatically, no question, no second breakdown"

print -r -- ""
print -r -- "rebreakdown: all tests passed"
exit 0

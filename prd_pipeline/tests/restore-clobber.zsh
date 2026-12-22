#!/usr/bin/env zsh
# Regression: restore_tasks_json step 4 must not knock a just-completed item's
# children back to Ready, and research bookkeeping must never downgrade an item
# the main path already finished. Extracts the real functions from run-prd.sh
# (or $PRD_SCRIPT) and drives them against a temp git repo with the real tsk.
# Run with: zsh -f tests/restore-clobber.zsh
setopt pipefail
for c in tsk jq git; do
    (( $+commands[$c] )) || { print -r -- "restore-clobber: skipped ($c not installed)"; exit 0 }
done
repo=${0:A:h:h}
src=${PRD_SCRIPT:-$repo/run-prd.sh}
root=$(mktemp -d -t prd-restore.XXXXXX)
trap 'rm -rf "$root"' EXIT
fail() { print -r -- "FAIL: restore-clobber: $*"; exit 1 }
ok()   { print -r -- "ok:   restore-clobber: $*" }
status() { jq -r --arg i "$1" '[..|objects|select(.id?==$i)|.status][0]//"<missing>"' "$TASKS_FILE" }
extract() { awk -v fn="$1" '$0 ~ "^"fn"\\(\\) \\{" {p=1} p {print} p && /^}$/ {exit}' "$src" }

[[ -n "$(extract restore_tasks_json)" ]] || fail "restore_tasks_json not found in $src"
if [[ -n "$(extract _prd_tasks_transaction)" ]]; then
    eval "$(extract _prd_tasks_transaction)"
    eval "$(extract _tsk_update_if_pending)"
    eval "$(extract _restore_tasks_json)"
    zmodload zsh/system || fail 'zsh/system unavailable'
    PRD_RESEARCH_TMP=$root
    : > "$root/tasks.lock"
fi
# Sources that predate the guard get the old unguarded write, so a run against
# an older script exercises step 4 itself (and must fail there).
if [[ -n "$(extract tsk_update_if_pending)" ]]; then eval "$(extract tsk_update_if_pending)"
else tsk_update_if_pending() { tsk -f "$TASKS_FILE" update "$1" "$2" }; fi
eval "$(extract restore_tasks_json)"
canonicalize_task_ids() { : }   # ID renumbering is not under test

cd "$root" || exit 1
git init -q && git config user.email t@t && git config user.name t
cat > tasks.json <<'JSON'
{"backlog":[{"id":"P1","title":"Phase","status":"Planned","type":"Phase","description":"d","milestones":[{"id":"P1.M1","title":"M1","status":"Planned","type":"Milestone","description":"d","tasks":[
{"id":"P1.M1.T1","title":"T1","status":"Ready","type":"Task","description":"d","subtasks":[
 {"id":"P1.M1.T1.S1","title":"s1","status":"Complete","type":"Subtask","story_points":1,"dependencies":[],"context_scope":"","prd_selectors":[]},
 {"id":"P1.M1.T1.S2","title":"s2","status":"Planned","type":"Subtask","story_points":1,"dependencies":["P1.M1.T1.S1"],"context_scope":"","prd_selectors":[]},
 {"id":"P1.M1.T1.S3","title":"s3","status":"Planned","type":"Subtask","story_points":1,"dependencies":["P1.M1.T1.S2"],"context_scope":"","prd_selectors":[]}]},
{"id":"P1.M1.T2","title":"T2","status":"Planned","type":"Task","description":"d","subtasks":[
 {"id":"P1.M1.T2.S1","title":"s1","status":"Planned","type":"Subtask","story_points":1,"dependencies":["P1.M1.T1.S3"],"context_scope":"","prd_selectors":[]}]}]}]}]}
JSON
git add tasks.json && git commit -qm base
export TASKS_FILE="$root/tasks.json" SESSION_DIR="$root/session" PARALLEL_RESEARCH=true

# The background research supervisor marked S2, S3 (children of the item being
# completed) and P1.M1.T2 Ready and wrote their PRPs — before the main path
# finished P1.M1.T1.
for i in P1.M1.T1.S2 P1.M1.T1.S3 P1.M1.T2; do
    d="$SESSION_DIR/${i//./}"; mkdir -p "$d"; print -r -- "# PRP" > "$d/PRP.md"
    tsk -f "$TASKS_FILE" update "$i" Ready >/dev/null || fail "fixture: tsk update $i"
done

# A second writer must be unable to enter during either side's read/modify/write.
# Probe from a different process so the probe cannot reuse our own lock.
tsk() {
    if [[ -n "$PRD_RESEARCH_TMP" ]] && ( zsystem flock -t 0 "$root/tasks.lock" ) 2>/dev/null; then
        print -r -- "$*" >> "$root/unlocked"
    fi
    command tsk "$@"
}
CURRENT_PROCESSING_ID=P1.M1.T1 CURRENT_PROCESSING_STATUS=Complete restore_tasks_json >/dev/null

[[ "$(status P1.M1.T1)" == Complete ]] || fail "completed item pulled back to $(status P1.M1.T1)"
[[ "$(status P1.M1.T1.S2)" == Complete && "$(status P1.M1.T1.S3)" == Complete ]] \
    || fail "Complete cascade clobbered: S2=$(status P1.M1.T1.S2) S3=$(status P1.M1.T1.S3)"
[[ "$(status P1.M1.T2)" == Ready ]] || fail "legitimate Ready snapshot not re-applied: P1.M1.T2=$(status P1.M1.T2)"

# Supervisor-side guard: never downgrade, still write when pending.
tsk_update_if_pending P1.M1.T1.S3 Ready >/dev/null
[[ "$(status P1.M1.T1.S3)" == Complete ]] || fail "tsk_update_if_pending downgraded a Complete item"
tsk_update_if_pending P1.M1.T2.S1 Researching >/dev/null
[[ "$(status P1.M1.T2.S1)" == Researching ]] || fail "tsk_update_if_pending refused a legitimate write"

command tsk -f "$TASKS_FILE" update P1.M1.T2.S1 Implementing >/dev/null
tsk_update_if_pending P1.M1.T2.S1 Ready >/dev/null
[[ "$(status P1.M1.T2.S1)" == Implementing ]] || fail 'late Ready undid Implementing'

[[ ! -f "$root/unlocked" ]] || fail "tasks.json updated without the writer lock: $(< "$root/unlocked")"
ok "step 4 keeps the Complete cascade; research bookkeeping never downgrades"
exit 0

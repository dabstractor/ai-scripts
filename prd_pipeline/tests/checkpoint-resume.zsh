#!/usr/bin/env zsh
# Long agent stages must never be paid for twice because something AFTER them
# failed. Covers the pieces the smoke run does not isolate:
#   1. _prd_code_fingerprint: plan-dir bookkeeping and validation artifacts do
#      not change it; any code edit (tracked or untracked) does; .gitignore'd
#      files do not.
#   2. _prd_val_ckpt_status: reuse only on a matching fingerprint, except
#      "fixing" (the interrupted fixer's own edits); never without a report.
#   3. bugfix_session_owes_fixes / bugfix_session_retry_failed: a bugfix
#      session with a bug report and Failed fix items is resumed (items reset
#      for a retry) instead of starting a new bug hunt.
# Extracts the real functions from run-prd.sh (or $PRD_SCRIPT).
# Run with: zsh -f tests/checkpoint-resume.zsh
setopt pipefail extendedglob
for c in tsk jq git realpath; do
    (( $+commands[$c] )) || { print -r -- "checkpoint-resume: skipped ($c not installed)"; exit 0 }
done
repo=${0:A:h:h}
src=${PRD_SCRIPT:-$repo/run-prd.sh}
root=$(mktemp -d -t prd-ckpt.XXXXXX)
trap 'rm -rf "$root"' EXIT
fail() { print -r -- "FAIL: checkpoint-resume: $*"; exit 1 }
ok()   { print -r -- "ok:   checkpoint-resume: $*" }
# Top-level functions end at "}" in column 0; the bug-hunt helpers are nested
# one level (4 spaces) inside the bug-hunt block.
extract()  { awk -v fn="$1" '$0 ~ "^"fn"\\(\\) \\{" {p=1} p {print} p && /^}$/ {exit}' "$src" }
extract4() { awk -v fn="$1" '$0 ~ "^    "fn"\\(\\) \\{" {p=1} p {print} p && /^    }$/ {exit}' "$src" }
for f in _prd_code_fingerprint _prd_val_ckpt_save _prd_val_ckpt_status _prd_val_ckpt_restore \
         _prd_task_next_failed _prd_escalation_move _prd_escalation_hand_back; do
    body=$(extract $f); [[ -n "$body" ]] || fail "$f not found in $src"; eval "$body"
done
eval "$(grep -E '^_prd_val_ckpt_dir\(\)|^_prd_escalation_open\(\)|^_prd_escalation_resolved\(\)' "$src")"
for f in bugfix_session_owes_fixes bugfix_session_retry_failed; do
    body=$(extract4 $f); [[ -n "$body" ]] || fail "$f not found in $src"; eval "$body"
done

# --- 1. fingerprint ------------------------------------------------------------
cd "$root" && git init -q p && cd p || exit 1
git config user.email t@t && git config user.name t
mkdir -p src plan/001_abc && print a > src/a.txt && print '*.log' > .gitignore
print '{}' > plan/001_abc/tasks.json
git add -A && git commit -qm base
export PLAN_DIR=plan SESSION_DIR=plan/001_abc
fp0=$(_prd_code_fingerprint) || fail "no fingerprint in a git repo"
print changed > plan/001_abc/tasks.json; git commit -qam "bookkeeping"
print '# report' > validation_report.md; print '{}' > validation_result.json; print x > validate.sh
print noise > build.log
[[ "$(_prd_code_fingerprint)" == "$fp0" ]] || fail "plan-dir commit / validation artifacts / ignored files changed the fingerprint"
ok "fingerprint ignores plan-dir bookkeeping, validation artifacts and ignored files"
print b >> src/a.txt
fp1=$(_prd_code_fingerprint)
[[ "$fp1" != "$fp0" ]] || fail "an uncommitted code edit did not change the fingerprint"
git commit -qam edit
[[ "$(_prd_code_fingerprint)" == "$fp1" ]] || fail "committing the same edit changed the fingerprint"
print new > src/new.txt
[[ "$(_prd_code_fingerprint)" != "$fp1" ]] || fail "an untracked file did not change the fingerprint"
rm src/new.txt
git diff --quiet --cached || fail "fingerprinting touched the real index"
ok "fingerprint follows code content (uncommitted, committed, untracked) and leaves the index alone"

# --- 2. checkpoint status ----------------------------------------------------------
_prd_val_ckpt_save validated "$fp1" test || fail "save failed"
[[ -f $SESSION_DIR/validation/validation_report.md ]] || fail "report not copied into the checkpoint"
[[ "$(_prd_val_ckpt_status "$fp1")" == validated ]] || fail "matching fingerprint not reused"
_prd_val_ckpt_status "$fp0" >/dev/null && fail "a different fingerprint reused a validated checkpoint"
_prd_val_ckpt_save fixing "$fp1" test
[[ "$(_prd_val_ckpt_status "$fp0")" == fixing ]] || fail "fixing checkpoint not reused after the fixer's own edits"
rm $SESSION_DIR/validation/validation_report.md
_prd_val_ckpt_status "$fp1" >/dev/null && fail "a checkpoint without its report was reused"
_prd_val_ckpt_save clean "$fp1" test
rm -f validation_report.md validation_result.json validate.sh
_prd_val_ckpt_save fixed "$fp1" test   # nothing in cwd: the checkpoint keeps its copies
[[ "$(_prd_val_ckpt_status "$fp1")" == fixed ]] || fail "fixed checkpoint not reused"
ok "checkpoint reuse: fingerprint match required (except 'fixing'), report required for owed fixes"

# --- 3. bugfix session with Failed fixes is resumed, not re-hunted -----------------
BUG_RESULTS_FILE=TEST_RESULTS.md
b=$root/bf; mkdir -p $b
cat > $b/tasks.json <<'JSON'
{"backlog":[{"id":"P1","title":"Phase","status":"Planned","type":"Phase","description":"d","milestones":[{"id":"P1.M1","title":"M1","status":"Planned","type":"Milestone","description":"d","tasks":[
{"id":"P1.M1.T1","title":"T1","status":"Failed","type":"Task","description":"d","subtasks":[
 {"id":"P1.M1.T1.S1","title":"s1","status":"Complete","type":"Subtask","story_points":1,"dependencies":[],"context_scope":"","prd_selectors":[]},
 {"id":"P1.M1.T1.S2","title":"s2","status":"Failed","type":"Subtask","story_points":1,"dependencies":[],"context_scope":"","prd_selectors":[]}]},
{"id":"P1.M1.T2","title":"T2","status":"Failed","type":"Task","description":"d","subtasks":[]}]}]}]}
JSON
bugfix_session_owes_fixes $b && fail "a session without a bug report counts as owing fixes"
print '# bugs' > $b/TEST_RESULTS.md
bugfix_session_owes_fixes $b || fail "a session with a report and Failed items does not count as owing fixes"
n=$(bugfix_session_retry_failed $b)
left=$(jq '[.. | objects | select(.status? == "Failed")] | length' $b/tasks.json)
(( left == 0 )) || fail "Failed items left after the retry reset: $left (reset $n)"
(( n >= 2 )) || fail "expected at least 2 resets, got $n"
bugfix_session_owes_fixes $b && fail "still owes fixes after the reset"
ok "bugfix session with a report and Failed fixes: every Failed item reset for retry ($n), no new hunt needed"
exit 0

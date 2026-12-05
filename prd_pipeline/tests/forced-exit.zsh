#!/usr/bin/env zsh
# Regression: a second Ctrl+C must actually end the pipeline. The HALT path
# (`smart_commit; exit 1`) parks the shell INSIDE its EXIT trap, polling the
# in-flight background commit for up to COMMIT_AWAIT_MAX — and zsh's `exit` is
# a silent no-op while the EXIT trap is already running, so the old
# `exit 130` in handle_sigint left the shell wedged in that poll loop no matter
# how many times the user pressed Ctrl+C (2026-12-05: ~30 presses, the tmux
# pane had to be killed). Extracts the real shutdown functions from run-prd.sh
# (or $PRD_SCRIPT) and drives them in a child process group with real SIGINTs.
# Run with: zsh -f tests/forced-exit.zsh
setopt pipefail
repo=${0:A:h:h}
src=${PRD_SCRIPT:-$repo/run-prd.sh}
root=$(mktemp -d -t prd-forcedexit.XXXXXX)
trap 'rm -rf "$root"' EXIT
# Every failure path must take the test's OWN child process group with it — the
# stand-in outlives the child shell by design (it models the orphaned commit).
# NEVER a pattern-based pkill here: `sleep 600` also lives inside every real
# running pipeline (the hang monitor's HANG_CHECK_INTERVAL).
fail() { [[ -n "${pg:-}" ]] && kill -9 -- -"$pg" 2>/dev/null; print -r -- "FAIL: forced-exit: $*"; exit 1 }
ok()   { print -r -- "ok:   forced-exit: $*" }
extract() { awk -v fn="$1" '$0 ~ "^"fn"\\(\\) \\{" {p=1} p {print} p && /^}$/ {exit}' "$src" }
(( $+commands[setsid] )) || { print -r -- "forced-exit: skipped (setsid not installed)"; exit 0 }
for f in handle_sigint await_inflight_commit _exit_await_commit; do
    [[ -n "$(extract $f)" ]] || fail "$f not found in $src"
done
# Sources that predate the fix have no shared cleanup helper; give them the
# two lines the old EXIT trap ran inline, so a run against an older script
# exercises the Ctrl+C itself (and must fail there).
if [[ -z "$(extract _prd_exit_cleanup)" ]]; then
    _prd_exit_cleanup_src='_prd_exit_cleanup() { prd_pane_cleanup_all; return 0 }'
else
    _prd_exit_cleanup_src=$(extract _prd_exit_cleanup)
fi

# The child is the real shutdown machinery with the HALT path's shape. Only
# the tmux pane cleanup is stubbed (it records its calls). The stand-in for
# the stagecoach subshell ignores SIGINT exactly like zsh's non-interactive
# background jobs do, so it survives every Ctrl+C, as the real one does.
child="$root/child.zsh"
{
    print -r -- 'SHUTDOWN_REQUESTED=false FORCE_SHUTDOWN=false CURRENT_CMD_PID="" RESEARCH_PID=""'
    print -r -- 'COMMIT_AWAIT_MAX=3600 COMMIT_HOOK_FIX_MAX=2 COMMIT_FIX_TIMEOUT=900 COMMIT_BG_BASE=none'
    print -r -- 'COMMIT_BG_LOG=$(mktemp)'
    print -r -- 'prd_pane_cleanup_all() { print -r -- "cleanup" >> "'$root'/calls"; }'
    print -r -- "$_prd_exit_cleanup_src"
    for f in handle_sigint await_inflight_commit _exit_await_commit; do extract $f; done
    print -r -- '( trap "" INT; sleep 987 ) & COMMIT_BG_PID=$!'   # 987: collides with nothing real
    print -r -- 'trap handle_sigint SIGINT; trap _exit_await_commit EXIT'
    print -r -- 'if [[ "$1" == halt-wait ]]; then exit 1; else while true; do sleep 1; done; fi'
} > "$child"

alive() { kill -0 "$1" 2>/dev/null }
wait_for() { local i; for i in {1..100}; do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.1; done; return 1 }   # <=10s
wait_dead() { local i; for i in {1..50};  do alive "$1" || return 0; sleep 0.1; done; return 1 }                               # <=5s

# --- case 1: the HALT path. Ctrl+C lands while the EXIT trap is already polling.
: > "$root/calls"
setsid zsh -f "$child" halt-wait > "$root/log1" 2>&1 &
pg=$!
wait_for "$root/log1" "Waiting for in-flight" || { kill -9 -- -"$pg" 2>/dev/null; fail "halt-wait: never reached await_inflight_commit (log: $(head -c 300 "$root/log1"))" }
kill -INT -- -"$pg"
wait_for "$root/log1" "Graceful shutdown requested" || { kill -9 -- -"$pg" 2>/dev/null; fail "halt-wait: first Ctrl+C did not take the graceful path (alive=$(alive "$pg" && echo yes || echo no); log: $(head -c 300 "$root/log1"))"; }
alive "$pg" || fail "halt-wait: first Ctrl+C exited the shell; it must keep waiting for the commit"
kill -INT -- -"$pg"
wait_dead "$pg" || { kill -9 -- -"$pg" 2>/dev/null; fail "halt-wait: second Ctrl+C did not end the shell (alive 5s later; $(grep -c ABORT "$root/log1") ABORT line(s) so far)" }
grep -q "cleanup" "$root/calls" || fail "halt-wait: pane cleanup did not run on the forced exit"
grep -q "Second interrupt received" "$root/log1" || fail "halt-wait: ABORT message not printed"
kill -9 -- -"$pg" 2>/dev/null; pg=""   # the orphaned stand-in group
ok "HALT path: second Ctrl+C ends the shell from inside the EXIT trap (first stays graceful)"

# --- case 2: mid-item. No EXIT trap is running yet; the forced path must still
# do the pane cleanup exactly once and end the shell.
: > "$root/calls"
setsid zsh -f "$child" miditem > "$root/log2" 2>&1 &
pg=$!
sleep 1
kill -INT -- -"$pg"
wait_for "$root/log2" "Graceful shutdown requested" || { kill -9 -- -"$pg" 2>/dev/null; fail "miditem: first Ctrl+C did not take the graceful path (log: $(head -c 300 "$root/log2"))"; }
alive "$pg" || fail "miditem: first Ctrl+C exited the shell; it must be graceful"
kill -INT -- -"$pg"
wait_dead "$pg" || { kill -9 -- -"$pg" 2>/dev/null; fail "miditem: second Ctrl+C did not end the shell" }
[[ $(wc -l < "$root/calls") -eq 1 ]] || fail "miditem: pane cleanup ran $(wc -l < "$root/calls") time(s), expected 1"
kill -9 -- -"$pg" 2>/dev/null; pg=""
ok "mid-item: second Ctrl+C ends the shell; pane cleanup runs once"
exit 0

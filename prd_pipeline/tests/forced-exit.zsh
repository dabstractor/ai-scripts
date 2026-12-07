#!/usr/bin/env zsh
# Exercise real shutdown/recovery functions without launching any agents.
setopt pipefail
repo=${0:A:h:h}
src=${PRD_SCRIPT:-$repo/run-prd.sh}
root=$(mktemp -d -t prd-forcedexit.XXXXXX)
trap 'rm -rf "$root"' EXIT
fail() { [[ -n "${pg:-}" ]] && kill -9 -- -"$pg" 2>/dev/null; print -r -- "FAIL: forced-exit: $*"; exit 1 }
ok()   { print -r -- "ok:   forced-exit: $*" }
extract() { awk -v fn="$1" '$0 ~ "^"fn"\\(\\) \\{" {p=1} p {print} p && /^}$/ {exit}' "$src" }
(( $+commands[setsid] )) || { print -r -- 'forced-exit: skipped (setsid not installed)'; exit 0 }

shutdown_fns=(_prd_exit_cleanup handle_sigint await_inflight_commit _exit_await_commit _force_signal_exit _run_owned_commit)
child="$root/child.zsh"
{
    for f in $shutdown_fns; do extract "$f"; done
    print -r -- 'SHUTDOWN_REQUESTED=false FORCE_SHUTDOWN=false COMMIT_AWAIT_MAX=30'
    print -r -- 'case_dir=$2 PRD_SV=$3; COMMIT_BG_LOG="$case_dir/commit.log"'
    print -r -- 'prd_pane_cleanup_all() { print cleanup >> "$case_dir/calls"; }'
    # This descendant ignores terminal signals and can only commit once released.
    print -r -- 'run_commit_with_retry() {
        zsh -fc '\''trap "" HUP INT TERM; print started > "$1/started"; while [[ ! -f "$1/release" ]]; do sleep 0.05; done; print committed > "$1/committed"'\'' stub "$case_dir"
    }'
    print -r -- '( _run_owned_commit "$$" ) >"$COMMIT_BG_LOG" 2>&1 & COMMIT_BG_PID=$!'
    print -r -- 'trap handle_sigint SIGINT; trap _exit_await_commit EXIT; trap '\''_force_signal_exit 129'\'' HUP'
    print -r -- 'if [[ "$1" == halt-wait ]]; then exit 1; else while true; do sleep 0.1; done; fi'
} > "$child"
wait_for() { local i; for i in {1..100}; do grep -q -- "$2" "$1" 2>/dev/null && return 0; sleep 0.05; done; return 1 }
wait_dead() { local i; for i in {1..100}; do kill -0 "$pg" 2>/dev/null || return 0; sleep 0.05; done; return 1 }
start_case() {
    dir="$root/$1"
    mkdir -p "$dir"
    setsid zsh -f "$child" "$2" "$dir" "$repo/prd-sv" > "$dir/log" 2>&1 &
    pg=$!
    wait_for "$dir/started" started || fail "$1: worker did not start ($(head -c 500 "$dir/commit.log"))"
}
check_cancelled() {
    wait_dead || fail "pipeline didn't exit ($(head -c 500 "$dir/log"))"
    local i
    for i in {1..100}; do
        [[ ! -e "$dir/commit.log.ready" ]] && break
        sleep 0.05
    done
    [[ ! -e "$dir/commit.log.ready" ]] || fail 'watchdog did not clean up'
    touch "$dir/release"
    sleep 0.2
    [[ ! -e "$dir/committed" ]] || fail 'orphaned worker committed after forced exit'
    kill -9 -- -"$pg" 2>/dev/null
    pg=""
}

start_case graceful halt-wait
wait_for "$dir/log" 'Waiting for in-flight' || fail 'never reached EXIT wait'
kill -INT -- -"$pg"
wait_for "$dir/log" 'Graceful shutdown requested' || fail 'first Ctrl+C did not take graceful path'
kill -0 "$pg" 2>/dev/null || fail 'first Ctrl+C must continue waiting for the commit'
touch "$dir/release"
wait_for "$dir/committed" committed || fail 'graceful exit cancelled the commit'
wait_dead || fail 'graceful exit did not finish'
pg=""
ok 'first Ctrl+C drains the commit'

for mode in halt-wait miditem; do
    start_case "int-$mode" "$mode"
    kill -INT -- -"$pg"
    wait_for "$dir/log" 'Graceful shutdown requested' || fail 'first Ctrl+C did not take graceful path'
    kill -INT -- -"$pg"
    check_cancelled
    grep -q 'Second interrupt received' "$dir/log" || fail 'forced shutdown message missing'
    [[ $(wc -l < "$dir/calls") -ge 1 ]] || fail 'pane cleanup did not run'
    ok "second Ctrl+C cancels commit ($mode)"
done

start_case hangup halt-wait
kill -HUP -- -"$pg"
check_cancelled
ok 'pane hangup during EXIT wait cancels commit'

start_case kill miditem
kill -KILL "$pg"
check_cancelled
ok 'SIGKILL to pipeline alone cancels commit and its child'

recovery="$root/recovery.zsh"
{
    extract _stop_for_uncommitted_completion
    extract _check_uncommitted_completions
    print -r -- 'TASKS_FILE=tasks.json; _check_uncommitted_completions'
} > "$recovery"
(
    mkdir -p "$root/repo"
    cd "$root/repo" || exit 1
    git init -q || exit 1
    print -r -- '{"backlog":[{"id":"P1","status":"Planned"},{"id":"P2","status":"Completed"}]}' > tasks.json
    git add tasks.json && git -c user.name=Test -c user.email=test@example.com commit -qm base || exit 1
    before=$(git rev-parse HEAD)
    zsh -f "$recovery" || exit 1
    print -r -- '{"backlog":[{"id":"P1","status":"Complete"},{"id":"P2","status":"Complete"}]}' > tasks.json
    print unrelated > unrelated
    git add unrelated || exit 1
    before_status=$(git status --porcelain)
    if zsh -f "$recovery" > "$root/recovery.log"; then exit 1; fi
    grep -q 'Complete on disk but not in HEAD: P1\.' "$root/recovery.log" || exit 1
    [[ $(git rev-parse HEAD) == "$before" && $(git status --porcelain) == "$before_status" ]]
) || fail 'restart recovery did not stop without modifying HEAD/index/worktree'
ok 'restart pauses on uncommitted completion without staging or committing'
exit 0

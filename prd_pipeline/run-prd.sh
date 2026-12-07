#!/usr/bin/env zsh

# --- Help ---
# Handled before ANYTHING else (nested guard, temp-file sweep, sourcing the
# user's zsh config) so `--help` is instant and side-effect free everywhere.
# The full manual is run-prd.1 next to this script (resolved through symlinks).
# MAINTAINERS: a new flag or env var must be added to usage() AND run-prd.1.
PRD_MANPAGE="${0:A:h}/run-prd.1"

usage() {
    cat <<'__PRD_USAGE__'
run-prd.sh - PRD -> task breakdown -> research -> implement -> validate -> bug hunt

USAGE
  run-prd.sh [options]             run / resume the pipeline (aliases: prd, prdc)
  run-prd.sh task [tsk args...]    run tsk on the active tasks.json (bugfix first),
                                   except `task next-failed [--retry]`: NOT plain
                                   tsk - the pipeline's own handler (Failed items at
                                   any scope; --retry hands an escalated item back)
  run-prd.sh status                combined summary: main session + EVERY bugfix
                                   session (bare `task` / `task status` do the same)
  run-prd.sh checks [plan [final] | report | gate]
                                   the project's declared checks without running
                                   the pipeline: what a stage resolves to, what ran /
                                   was deferred / is unverified (session ledger), or
                                   run the final gate on the current tree
  run-prd.sh -h | --help | help    this reference
  run-prd.sh --manual | man        full manual (man page: every behaviour + caveat)

  Run from the project root (the directory holding PRD.md and .git).
  Long options take `--opt=VAL` or `--opt VAL`. Parsing STOPS at the first
  non-option word; it and everything after it are silently ignored.
  Every option has an env-var equivalent (shown in [brackets]); options win.
  Boolean env vars are on only when set to exactly `true`.

GRANULARITY
  -s, --scope=LEVEL      phase | milestone | task | subtask    [SCOPE=subtask]
                         size of one work item = one PRP + one implementation
                         run + one commit. Invalid value -> exit 1.

START POSITION  (only has an effect together with --focus-only)
  -p, --phase=N          start phase       (number in the ID: P2 -> 2)   [1]
  -m, --milestone=N      start milestone                                  [1]
  -t, --task=N           start task                                       [1]
  -u, --subtask=N        start subtask                                    [1]
      --focus-only       skip prefix closure: start at -p/-m/-t/-u (or, if none
                         given, at `tsk next`) and leave unfinished items before
                         it alone. Default: walk from P1 and close every
                         unfinished item before advancing.     [FOCUS_ONLY]

MODES
  -v, --validate         skip breakdown + implementation; run validation + fixer,
                         then the bug hunt. Needs an existing tasks.json.
                                                               [ONLY_VALIDATE]
      --bug-hunt         run only the bug hunt (+ bug-fix sub-run if bugs are
                         found). Beats --validate.             [ONLY_BUG_HUNT]
      --revalidate       ignore a saved validation checkpoint and run the
                         validation agent again. Default: a run on the SAME code
                         (plan dir excluded) reuses <session>/validation/ and
                         only re-runs the fixer if it had not finished.
                                                                 [REVALIDATE]
      --rehunt           start a fresh bug hunt even when the latest bugfix
                         session has a bug report whose fixes Failed. Default:
                         that session is resumed (report reused, Failed items
                         reset for one retry) - no new hunt.        [REHUNT]
      --dry-reconcile    list unfinished items a run would close, then exit 0.
                         Runs AFTER session resolution/breakdown, so it can
                         create a session or a breakdown first. [DRY_RECONCILE]
      --skip-bug-finding no bug hunt. WARNING: also enables direct-session mode
                         (an existing $PLAN_DIR is used AS the session dir); with
                         the default PLAN_DIR=plan this is broken. Use only as
                         PLAN_DIR=plan/NNN_hash run-prd.sh --skip-bug-finding
                                                            [SKIP_BUG_FINDING]

SESSIONS  (plan/NNN_hash/ - one per PRD version)
      --session=N        use session N (3 -> plan/003_*) instead of latest;
                         skips PRD-change detection.          [TARGET_SESSION]
      --single-session   don't auto-start a queued delta session.
      --no-auto-flow     (same)                               [SINGLE_SESSION]
      --accept-prd-changes
                         PRD edits are already implemented: refresh the
                         baseline snapshot, no delta. Exits 0 if the session
                         is complete.                     [ACCEPT_PRD_CHANGES]
      --adopt-prd        first run on an already-built codebase: stub one
                         Complete task, skip breakdown + implementation, then
                         validate + bug hunt. Needs PRD_FILE. [ADOPT_PRD]
      --plan=FILE        standalone plan instead of PRD.md (no baseline PRD;
                         new plan versions are used as-is, not diffed).
                         Remembered for later runs.               [PLAN_FILE]
      --rebreakdown      rebuild an IN-PROGRESS session's task list with the
                         BREAKDOWN_AGENT - what prompt choice 1 does, on demand
                         (the supervisor's remedy in your hands). Skips the
                         PRD-changed prompt and restarts on the new tree.
                         Optional brief for the agent: --rebreakdown-brief=TEXT
                         Cost: FRESH agent session (the original breakdown session is
                         200K+ tokens of history); full PRD + full diff inline, tree as
                         an outline (item definitions read only when rewritten); refused
                         above REBREAKDOWN_PROMPT_MAX_KB=160 = the "too big for one
                         request" tripwire (split the PRD). REBREAKDOWN_DIFF_LINES>0 caps
                         the diff; REBREAKDOWN_CONTINUE=true reuses the original session.
                         Thinking: PRD_REBREAKDOWN_THINKING
                                                           [REBREAKDOWN, REBREAKDOWN_BRIEF]

FAILURE HANDLING  (see the manual: FAILURE SUPERVISOR)
      --no-supervisor    no supervisor: a failed item stays Failed (old behaviour)
                                                         [SUPERVISOR=true]
      --no-hang-monitor  no periodic hang checks          [HANG_MONITOR=true]
      --halt-on-escalate stop the whole run on any escalation
                                          [SUPERVISOR_HALT_ON_ESCALATE=false]
                         Escalations always write <item>/supervisor/ESCALATION.md
                         and ping Mattermost when MATTERMOST_WEBHOOK_URL is set.
                         An open ESCALATION.md never blocks a restart: the next
                         `prd` run hands the item back for ONE intentional retry
                         that carries the escalation and HUMAN_NOTES.md.
      --no-escalate-chat  escalation: don't open an interactive pi chat on the
                         supervisor's own session in a tmux window (drop-in
                         diagnosis chat)              [SUPERVISOR_ESCALATE_CHAT=true]
      --escalate-env=FILE env file sourced inside an escalation chat window
                         before pi (tmux windows run NO rc files, so MCP auth
                         env like Z_AI_API_KEY never reaches the chat; sourced
                         ONLY when the inherited tmux env lacks a ${VAR} the
                         MCP config references). Default ~/.secrets.sh;
                         none|false|off disables     [SUPERVISOR_ESCALATE_ENV_FILE]

PERFORMANCE / DISPLAY
  -r, --parallel-research
                         research the next RESEARCH_DEPTH items in the
                         background while implementing.   [PARALLEL_RESEARCH]
      --tmux-panes       force live agent viewer panes on
      --no-tmux-panes    disable them   [PRD_TMUX_PANES=auto|on|off; auto = on in tmux]
      --tmux-split h|v   viewer-pane orientation: h (default) = panes stacked
                         top/bottom so every pane uses the full window width
                         (lines truncate at maximum length); v = side by side
                                                           [PRD_TMUX_SPLIT=h]
      Ctrl+P (no prefix) opens a side-by-side prd status pane while tmux panes are on.

AGENTS  (wrapper names from ~/.config/zsh/functions.zsh)
  Role values may start with PI_PROVIDER=..., PI_MODEL=..., PI_THINKING=...
  followed by one wrapper name. No shell commands or CLI flags in the value.
  pioa honors all three settings; PI_THINKING overrides stage defaults.
  AGENT=piz              cleanup and default for RESEARCH_AGENT
  RESEARCH_AGENT=$AGENT  research/PRP writing (including parallel research)
  BREAKDOWN_AGENT=pioa   task breakdown (default: xhigh), delta PRD, re-breakdowns
                         (prompt choice 1, --rebreakdown, supervisor remedy)
  IMPL_AGENT=pizf        implementation, verify re-prompt, post-validation fixer
  VALIDATION_AGENT=pizr  final validation
  BUG_FINDER_AGENT=pizr  bug hunt + verdict nudges
  CLASSIFIER_AGENT=pizc  COSMETIC/SUBSTANTIVE check of staged PRD edits
  SUPERVISOR_AGENT=pizr  failure supervisor + hang triage (idle until needed)
  SUPERVISOR_SUMMARY_AGENT=piznt  handoff summaries of previous supervisor
                         sessions (one-shot + sessionless, runs in parallel
                         with the next supervisor; empty = off)
  SUPERVISOR_AGENT_POOL  wrappers a retry may be moved to [IMPL AGENT VALIDATION BUG_FINDER]
  FORCE_AGENT            deprecated, unused

PATHS
  PRD_FILE=PRD.md        the PRD (replaced by --plan)
  PLAN_DIR=plan          session root (also used by `task`)
  TASKS_FILE=tasks.json  default = the session's own; any other value is literal
  STANDALONE_PLAN=false  set by --plan
  PRD_INCLUDE_MAX_DEPTH=10   max @include nesting

LIMITS  (seconds / counts)
  PI_AGENT_TIMEOUT=3600  per-agent watchdog (read by the wrappers; 0 = off)
  PI_AGENT_KILL_AFTER=30 SIGTERM -> SIGKILL grace (wrappers)
  VALIDATION_TIMEOUT=10800   watchdog for validation (3 h)
  FIX_TIMEOUT=14400      watchdog for the fixer
  VERIFY_GRACE=180       check-in patience: seconds a verify re-prompt keeps
                         polling for a late verdict (marker/session movement
                         resets the clock; only total silence ends an attempt).
                         VERIFY_ATTEMPTS=3 re-prompts before "unconfirmed"
  RESEARCH_DEPTH=2       items researched ahead with -r
  RESEARCH_TIMEOUT=3600  max wait for a background PRP
  ISSUE_RETRY_MAX=3      re-research attempts after an agent "issue"
  ISSUE_STREAK_MAX=3     consecutive unimplementable items -> HALT
  IMPL_TIMEOUT=14400     hard limit for one implementation run (3600 when the
                         hang monitor or supervisor is off; PI_AGENT_TIMEOUT wins)
  HANG_CHECK_INTERVAL=600  hang check period;  HANG_IDLE_MIN=900 silence that counts
  HANG_SCORE_MIN=50      suspicion score that wakes the supervisor
  HANG_RESTART_MAX=2     hang restarts per agent run;  HANG_TRIAGE_TIMEOUT=900
  SUPERVISOR_MAX_ROUNDS=3    interventions per item before escalating
  SUPERVISOR_TIMEOUT=2700    one diagnosis;  SUPERVISOR_REBREAKDOWN_MAX=2 per session
  SUPERVISOR_SUMMARY_TIMEOUT=300    watchdog for the handoff summarizer
  SUPERVISOR_SUMMARY_EAGER=false set true to summarize a supervisor session the moment
                         its item's supervision ends (ready in advance for the
                         next supervisor, incl. the next run) instead of only
                         when the next session is invoked   [SUPERVISOR_SUMMARY_EAGER]
  SUPERVISOR_PRP_MAX_DIFF=80 changed PRP lines a "minor" amendment may have
                         (amendments declared "formatting" are exempt, always pinged)
  TRANSIENT_RETRY_MAX=6  launch failures before the supervisor takes over
  QUARANTINE_FAILED=true set a failed item's partial work aside (git ref)
  COMMIT_RETRY_MAX=5     stagecoach retries; exhaustion wakes the failure
                         supervisor (same per-item session);
                         COMMIT_RETRY_DELAY=10 (doubles, max 120)
  COMMIT_HOOK_FIX_MAX=3  a git-hook rejection of the commit (lint/format gate)
                         re-invokes the implementation agent with the hook's
                         output before any retry budget is spent; exhaustion
                         wakes the failure supervisor;
                         COMMIT_FIX_TIMEOUT=3600 watchdog per fix run
  BUGFIX_SCOPE=subtask   scope for bug-fix sub-runs

PROJECT CHECKS  (run by the ORCHESTRATOR after each agent exits; see the manual)
  CHECKS_FILE=.prd/checks.json  the repo's declared checks: name, command, stage
                         (subtask = after every item, before dependents start;
                         final = deferred to the final gate), required (default
                         true), timeout, paths (run only when a matching file
                         changed). No file = nothing is verified by the pipeline
                         (reported as such, never as a pass, never an escalation).
  CHECK_TIMEOUT=1800    seconds per attempt (0 = off; a check's own timeout wins)
  CHECK_RETRY_MAX=5     interruptions (timeout/external kill) retried per run;
                         a FAILED check is never retried, it goes to the fix loop
  CHECK_KILL_AFTER=30   SIGTERM -> SIGKILL grace for a timed-out check
  CHECK_FIX_MAX=3       fix rounds by the SAME agent (exact command + output in
                         its prompt) before the supervisor is woken; an agent that
                         needs a decision/credential/permission goes there at once
  CHECK_DEFER=          comma list of subtask checks to defer to the final gate
                         for THIS run (opt-in; the default policy defers nothing
                         beyond the file's own stage=final checks)
  CHECK_SHELL=          shell for check commands (default bash if present, else sh)
  PREFLIGHT=true        quick preflight of every fresh PRP, inside the background research phase
                         (cited files exist, requirements covered, acceptance
                         checks can fail); defects go back to research
       PREFLIGHT_FIX_MAX=2   correction rounds    PREFLIGHT_TIMEOUT=600  watchdog

INTERACTIVE PROMPTS
  PRD changed + session incomplete:  1 re-breakdown (breakdown agent) | 2 finish, then delta | 3 ignore
                         (no question when no breakdown can be needed: a completed
                         re-breakdown recorded this PRD, the manifest is already current,
                         or the diff is whitespace/table padding only - snapshot refreshed)
  Session complete + PRD unchanged:  "Start bug hunt / validation? [Y/n]"
                                     only y/Y continues; Enter = no.

CTRL+C   once: finish current item, exit 0.   twice: kill now, exit 130.
EXIT     0 done/nothing to do · 1 error or HALT · 124 validation watchdog · 130 forced

EXAMPLES
  prd                                   resume / run everything
  prd -r -s task                        per-task items, background research
  prd --focus-only -p 2 -m 1 -t 3       start at P2.M1.T3, ignore earlier gaps
  prd -v                                re-validate (then bug hunt)
  prd --bug-hunt                        only hunt (and fix) bugs
  prd --accept-prd-changes              PRD edit documents finished work
  prd task status                       combined summary (main + every bugfix session)
  prd checks                            what the project's checks resolve to
  prd checks report                     what ran / was deferred / is unverified
  prd task next-failed --retry          reset next Failed item (any scope); hand an
                                         escalated item back, then run `prd`
  IMPL_AGENT=pizr FIX_TIMEOUT=21600 prd per-run overrides
  IMPL_AGENT='PI_PROVIDER=openai-codex-2 PI_THINKING=low pioa' prd

Full manual: run-prd.sh --manual   (or: man -l <dir of run-prd.sh>/run-prd.1)
__PRD_USAGE__
}

usage_hint() {
    print -u2 "Usage: run-prd.sh [options] | task [tsk args] | --help | --manual"
    print -u2 "Run 'run-prd.sh --help' for every option and environment variable."
}

if [[ "$1" != task && "$1" != status && "$1" != checks ]]; then
    case "$1" in
        help) set -- --help ;;
        man)  set -- --manual ;;
    esac
    if (( ${@[(Ie)--manual]} )); then
        if [[ -f "$PRD_MANPAGE" ]] && (( $+commands[man] )); then
            exec man -l "$PRD_MANPAGE"
        fi
        print -u2 "Manual page not found at $PRD_MANPAGE (or man not installed); showing --help."
        set -- --help
    fi
    if (( ${@[(Ie)--help]} || ${@[(Ie)-h]} )); then
        if [[ -t 1 ]] && (( $+commands[less] )); then
            usage | less -FRX
        else
            usage
        fi
        exit 0
    fi
fi

# --- 0. Nested Execution Guard ---
# Prevent agents from accidentally running this script during implementation
# Use a separate variable for nesting detection that can't be bypassed
if [[ -n "$PRP_PIPELINE_RUNNING" ]]; then
    # Only allow through if this is a LEGITIMATE recursive call (has PLAN_DIR set to a bugfix path)
    if [[ "$SKIP_BUG_FINDING" != "true" || "$PLAN_DIR" != *"bugfix"* ]]; then
        echo "[ERROR] PRP Pipeline is already running (PID: $PRP_PIPELINE_RUNNING). Nested execution blocked."
        echo "This script cannot be called from within an agent session."
        echo "[DEBUG] SKIP_BUG_FINDING='$SKIP_BUG_FINDING' PLAN_DIR='$PLAN_DIR' PWD='$PWD'"
        exit 1
    fi
fi
# Export for nesting detection - but DON'T export SKIP_BUG_FINDING (it's only for legitimate recursive calls)
export PRP_PIPELINE_RUNNING=$$
# Original argv, for re-exec from inside functions (see prd_reexec).
typeset -a PRD_ORIG_ARGS; PRD_ORIG_ARGS=("$@")
# Absolute path of this script. Needed because inside a zsh function $0 is the
# FUNCTION's name (FUNCTION_ARGZERO), so `exec "$0"` there would fail.
PRD_SELF="${0:A}"
# The ONE definition of "formatting only" for every PRD fence layer (exported
# for prd-protect.ts; see _prd_diff_is_formatting_only).
PRD_SUBSTANCE="${PRD_SELF:h}/prd-substance.py"
# Whether the USER set PI_AGENT_TIMEOUT (functions.zsh defaults it right below,
# after which "explicitly chosen" and "default" are indistinguishable).
_PRD_USER_PI_TIMEOUT="${PI_AGENT_TIMEOUT-}"

# --- 1. Environment Handling ---
unalias() { builtin unalias "$@" 2>/dev/null || true }

# Load your custom environment
[[ -f ~/.config/zsh/functions.zsh ]] && source ~/.config/zsh/functions.zsh
[[ -f ~/.config/zsh/aliases.zsh ]] && source ~/.config/zsh/aliases.zsh

# Ensure aliases are expanded in the script
setopt aliases

# The user's aliases.zsh sets `alias python3="uv run"` (handy at the REPL,
# harmful here): this script drives python via heredocs for its OWN internal
# JSON processing (resolve_bug_verdict, render_bug_results_md). Through the
# alias those become `uv run - ...`, which depends on a project venv and can
# crash outright -- e.g. a uv-cache permission error produced empty stdout,
# silently zeroed the bug-hunt verdict, and killed a run that had a perfectly
# parseable bug_hunt_result.json on disk. Drop the alias for the rest of this
# script so `python3` is the real interpreter. (Runs before the functions that
# use it are parsed, so their bodies capture the un-aliased name; `unalias`
# also survives a same-named function should one appear later.)
unalias python3 2>/dev/null || true

# --- 2. Subcommands ---

# --- Open escalations -------------------------------------------------------
# An escalation (the supervisor's "escalate" remedy) holds its item for the
# REST OF THE RUN that raised it - never across runs. <item>/supervisor/ holds
# its state:
#   ESCALATION.md                      open, written by _sup_escalate. The item
#                                      stays Failed until this run ends (a
#                                      same-run re-dispatch is refused). The
#                                      NEXT pipeline run is the maintainer's
#                                      hand-back: the file becomes
#                                      ESCALATION.resolved.md and the item gets
#                                      ONE intentional retry. (It used to
#                                      block every restart until
#                                      `prd task next-failed --retry` or a
#                                      manual delete.)
#   ESCALATION.resolved.md             handed back - by a restart, or ahead of
#                                      it by `prd task next-failed --retry`:
#                                      the NEXT dispatch is ONE intentional
#                                      retry that carries this escalation and
#                                      HUMAN_NOTES.md.
#   escalations/<stamp>-ESCALATION.md  history: kept, never replayed.
# Items escalated by THIS run (ids): not handed back within it.
ESCALATED_THIS_RUN=()
_prd_escalation_open()     { [[ -s "$1/supervisor/ESCALATION.md" ]] }
_prd_escalation_resolved() { [[ -s "$1/supervisor/ESCALATION.resolved.md" ]] }

# Move an item's pending/open escalation(s) into history (<label>: why).
# Usage: _prd_escalation_archive <item-dir> <label>
_prd_escalation_archive() {
    local sdir="$1/supervisor" label=$2 f
    [[ -d "$sdir" ]] || return 1
    local moved=1
    for f in "$sdir/ESCALATION.resolved.md" "$sdir/ESCALATION.md"; do
        [[ -s "$f" ]] || continue
        _prd_escalation_move "$f" "$label" && moved=0
    done
    return $moved
}

# Move one escalation file into <item>/supervisor/escalations/ under a unique
# <stamp>-<label>[-n]-ESCALATION.md name. rc 0 when moved.
# Usage: _prd_escalation_move <file> <label>
_prd_escalation_move() {
    local f=$1 label=$2 sdir="${1:h}" dest n=0
    mkdir -p "$sdir/escalations"
    dest="$sdir/escalations/$(date +%Y%m%d-%H%M%S)-$label-ESCALATION.md"
    while [[ -e "$dest" ]]; do dest="$sdir/escalations/$(date +%Y%m%d-%H%M%S)-$label-$((++n))-ESCALATION.md"; done
    mv -f "$f" "$dest"
}

# Hand an escalated item back to the pipeline - what the next pipeline run does
# by itself for an item with an open escalation, and what `prd task next-failed
# --retry` does ahead of it: the open escalation becomes resolved -
# kept verbatim - and the next pipeline run dispatches exactly one intentional
# retry for the item. rc 0 when there was an open escalation.
# Usage: _prd_escalation_hand_back <item-dir>
_prd_escalation_hand_back() {
    local sdir="$1/supervisor"
    _prd_escalation_open "$1" || return 1
    # One handed-back escalation can be pending; an older unclaimed one is history.
    [[ -s "$sdir/ESCALATION.resolved.md" ]] && _prd_escalation_move "$sdir/ESCALATION.resolved.md" superseded
    mv -f "$sdir/ESCALATION.md" "$sdir/ESCALATION.resolved.md"
    return 0
}

# `prd task next-failed [--retry]` at EVERY scope, with the escalation hand-back.
# tsk's own next-failed only scans SUBTASKS for Failed, so at phase/milestone/
# task scope it answered "No failed tasks found." for an item the pipeline had
# just escalated - the documented resume (prd task next-failed --retry && prd)
# could never hand such an item back. tsk runs first (unchanged for subtasks);
# when it found nothing, the first Failed item at any level stands in. With
# --retry that item is reset to Planned and, when its escalation is open,
# handed back. Stdout: what tsk printed, plus the reset and the hand-back.
# Usage: _prd_task_next_failed next-failed [--retry]      (TASKS_FILE is set)
_prd_task_next_failed() {
    local out rc id
    out=$(tsk -f "$TASKS_FILE" "$@" 2>&1); rc=$?
    out=$(print -r -- "$out" | sed $'s/\x1b\\[[0-9;]*m//g')
    local retry=false
    [[ " $* " == *" --retry "* ]] && retry=true
    if [[ "$out" == *"No failed tasks found."* ]]; then
        id=$(jq -r '
          def walk: (select(.status? == "Failed") | .id // empty),
                    ((.milestones // [])[] | walk), ((.tasks // [])[] | walk), ((.subtasks // [])[] | walk);
          (.backlog // [])[] | walk' "$TASKS_FILE" 2>/dev/null | head -1)
        [[ -n "$id" ]] || { print -r -- "$out"; return $rc }
        if [[ "$retry" == true ]]; then
            tsk -f "$TASKS_FILE" update "$id" Planned || return $?
            out="Reset $id from Failed to Planned for retry"
        else
            out="{\"context\":\"CURRENT_FOCUS\",\"id\":\"$id\",\"status\":\"Failed\",\"note\":\"not a subtask: tsk next-failed only lists failed subtasks; --retry resets this item\"}"
        fi
    elif [[ "$retry" == true ]]; then
        id=$(print -r -- "$out" | sed -nE 's/^Reset (.+) from Failed to Planned for retry$/\1/p' | tail -1)
    fi
    [[ -n "$out" ]] && print -r -- "$out"
    [[ "$retry" == true && -n "$id" ]] || return 0
    local idir="${TASKS_FILE:h:A}/${id//./}"
    _prd_escalation_hand_back "$idir" || return 0
    print -r -- "Escalation of $id marked resolved: $idir/supervisor/ESCALATION.resolved.md"
    print -r -- "The next \`prd\` run dispatches ONE intentional retry for $id and hands the agent that escalation plus $idir/supervisor/HUMAN_NOTES.md (write your guidance there first, if any)."
    return 0
}

# Alias 'status' -> 'task' for git muscle memory (git status / prd status)
[[ "$1" == "status" ]] && set -- task "${@:2}"

# Handle 'task' subcommand: prd task [args...] -> tsk -f <current_tasks_file> [args...]
# EXCEPT `next-failed [--retry]`, which goes to the pipeline's own handler
# (_prd_task_next_failed: Failed items at every scope + the escalation hand-back
# - a plain `tsk next-failed` only lists subtasks and leaves the escalation
# open, so the next run would just restore Failed), and the bare / `status`
# combined view. Every other argument list is a plain tsk pass-through.
if [[ "$1" == "task" ]]; then
    shift  # Remove 'task' from arguments

    # `prd task -f <file> next-failed [--retry]`: route through the pipeline's
    # own handler below (the escalation hand-back), every other -f goes straight
    # to tsk.
    if [[ "$1" == "-f" && "$3" == "next-failed" ]]; then
        TASKS_FILE="$2"; shift 2
    # Check for -f override - if provided, pass through directly to tsk
    elif [[ "$1" == "-f" ]]; then
        exec tsk "$@"
    fi

    # STATUS VIEW selection: the read-only summary surfaces — bare `prd task`,
    # bare `prd status` (its alias), and `... status` — render the COMBINED
    # view below (main session + every bugfix session) instead of one
    # bugfix-first file. Any other tsk arguments (next, update, next-failed
    # --retry, ...) address ONE tasks file and keep the selection further down.
    if (( $# > 1 )) || [[ $# -eq 1 && "$1" != "status" ]]; then
        PRD_STATUS_VIEW=false
    else
        PRD_STATUS_VIEW=true
    fi

    # Configuration
    PLAN_DIR="${PLAN_DIR:-plan}"

    # Find the latest session
    get_latest_session() {
        find "$PLAN_DIR" -maxdepth 1 -type d -name '[0-9]*_*' 2>/dev/null | sort -n | tail -1
    }

    # Check if tasks file has ACTIONABLE items (Planned/Researching/Ready/Implementing)
    # Failed items are NOT actionable - they require manual intervention or retry
    has_actionable_tasks() {
        local file=$1
        [[ ! -f "$file" ]] && return 1
        local actionable=$(jq '[.. | objects | select(.status? and (.status == "Planned" or .status == "Researching" or .status == "Ready" or .status == "Implementing"))] | length' "$file" 2>/dev/null)
        [[ "$actionable" != "0" ]]
    }

    if [[ -z "$TASKS_FILE" ]]; then
        SESSION_DIR=$(get_latest_session)
        if [[ -z "$SESSION_DIR" ]]; then
            print -P "%F{red}[ERROR]%f No session found in $PLAN_DIR"
            exit 1
        fi
    fi

    # --- Combined status view: main session + EVERY bugfix session ---
    # WHY: the single-file selection below is bugfix-FIRST. As soon as any
    # bugfix session exists, `prd status` showed ONLY the latest bugfix tasks,
    # so unfinished work in the MAIN session (and in older bugfix sessions)
    # became invisible on the primary interface — items could sit missed for a
    # long time. The status surfaces now show EVERY tasks file: the main
    # session first, then each bugfix session, oldest -> newest.
    if [[ "$PRD_STATUS_VIEW" == "true" ]]; then
        _st_files=()
        _st_labels=()
        _st_rc=0
        if [[ -f "$SESSION_DIR/tasks.json" ]]; then
            _st_files+=("$SESSION_DIR/tasks.json")
            _st_labels+=("main  ${SESSION_DIR:t}")
        else
            print -P "%F{yellow}[prd status]%f main session ${SESSION_DIR:t} has no tasks.json" >&2
        fi
        for _st_bf in "$SESSION_DIR"/bugfix/[0-9]*_*(N); do
            [[ -d "$_st_bf" ]] || continue
            if [[ -f "$_st_bf/tasks.json" ]]; then
                _st_files+=("$_st_bf/tasks.json")
                _st_labels+=("bugfix  ${_st_bf:t}")
            elif [[ -f "$_st_bf/TEST_RESULTS.md" ]]; then
                print -P "%F{yellow}[prd status]%f bugfix/${_st_bf:t} has a bug report but no tasks.json (interrupted breakdown) — a plain 'prd' run auto-resumes it" >&2
            fi
        done
        if (( ${#_st_files[@]} == 0 )); then
            print -P "%F{red}[ERROR]%f No tasks.json found in $(basename "$SESSION_DIR") (main or bugfix)"
            exit 1
        fi
        for (( _st_i=1; _st_i<=${#_st_files[@]}; _st_i++ )); do
            (( _st_i > 1 )) && print ""
            print -P "%B%F{cyan}[prd status]%f%b %B${_st_labels[$_st_i]}%b  %F{yellow}${_st_files[$_st_i]}%f"
            tsk -f "${_st_files[$_st_i]}" "$@" || _st_rc=1
        done
        exit $_st_rc
    fi

    # -f <file> next-failed: the file is already known; no session selection.
    if [[ -n "$TASKS_FILE" ]]; then
        :
    else
    TASKS_FILE=""

    # Priority 1: Always use latest bugfix session if it exists (regardless of task status)
    if [[ -d "$SESSION_DIR/bugfix" ]]; then
        LATEST_BUGFIX=$(find "$SESSION_DIR/bugfix" -maxdepth 1 -type d -name '[0-9]*_*' 2>/dev/null | sort -n | tail -1)
        if [[ -n "$LATEST_BUGFIX" && -f "$LATEST_BUGFIX/tasks.json" ]]; then
            TASKS_FILE="$LATEST_BUGFIX/tasks.json"
            print -P "%F{cyan}[prd task]%f Using bugfix tasks: bugfix/$(basename "$LATEST_BUGFIX")/tasks.json" >&2
        fi
    fi

    # Priority 2: Fall back to main session tasks
    if [[ -z "$TASKS_FILE" ]]; then
        TASKS_FILE="$SESSION_DIR/tasks.json"
        if [[ ! -f "$TASKS_FILE" ]]; then
            print -P "%F{red}[ERROR]%f No tasks.json found in $(basename "$SESSION_DIR")"
            exit 1
        fi
        print -P "%F{cyan}[prd task]%f Using main tasks: $(basename "$SESSION_DIR")/tasks.json" >&2
    fi
    fi  # end of the session selection (skipped for -f <file> next-failed)

    # next-failed: the pipeline's handler (every scope + escalation hand-back)
    if [[ "${1:-}" == "next-failed" ]]; then
        _prd_task_next_failed "$@"
        exit $?
    fi

    # Run tsk with the correct tasks file
    exec tsk -f "$TASKS_FILE" "$@"
fi

# Handle 'checks' subcommand: prd checks [plan [subtask|final]] | report | gate
# Inspect (or manually run) the project's declared checks without running the
# pipeline: `plan` shows what the configuration resolves to for a stage,
# `report` shows what ran / was deferred / remains unverified in the latest
# session's ledger, `gate` runs the final gate on the current tree.
if [[ "$1" == "checks" ]]; then
    shift
    CHECKS_FILE="${CHECKS_FILE:-.prd/checks.json}"
    PLAN_DIR="${PLAN_DIR:-plan}"
    PRD_CHECKS="${PRD_SELF:h}/prd-checks"
    if [[ ! -x "$PRD_CHECKS" ]] || ! (( $+commands[python3] )); then
        print -u2 "prd checks: prd-checks (next to run-prd.sh) and python3 are required"
        exit 1
    fi
    _prd_checks_session() {
        find "$PLAN_DIR" -maxdepth 1 -type d -name '[0-9]*_*' 2>/dev/null | sort -n | tail -1
    }
    case "${1:-plan}" in
        plan)  stage=subtask; [[ "${2:-}" == final ]] && stage=final
               exec "$PRD_CHECKS" plan --config "$CHECKS_FILE" --stage "$stage" ;;
        report) session=$(_prd_checks_session)
                [[ -n "$session" ]] || { print -u2 "prd checks: no session under $PLAN_DIR"; exit 1; }
                exec "$PRD_CHECKS" report --ledger "$session/checks/ledger.jsonl" ;;
        gate)  session=$(_prd_checks_session)
               [[ -n "$session" ]] || { print -u2 "prd checks: no session under $PLAN_DIR (the ledger lives there)"; exit 1; }
               mkdir -p "$session/checks/logs"
               [[ -n "${CHECK_SHELL:-}" ]] && set -- --shell "$CHECK_SHELL"
               exec "$PRD_CHECKS" gate --config "$CHECKS_FILE" --ledger "$session/checks/ledger.jsonl" \
                   --result "$session/checks/manual-gate-$(date +%Y%m%d-%H%M%S).json" --logs "$session/checks/logs" \
                   --summary-md "$session/checks/manual-gate.md" "$@" ;;
        *)     print -u2 "prd checks: expected plan [subtask|final], report or gate"; exit 1 ;;
    esac
fi

# Sweep prompt temp files left by hard-killed runs. Do this only on pipeline
# startup: prd status can run alongside the pipeline and must not remove a
# prompt that the running pipeline is about to use.
rm -f -- /tmp/prd-prompt.*(N) 2>/dev/null

# --- 3. Parameter Parsing ---
SCOPE="${SCOPE:-subtask}"  # Default to task-level
START_PHASE=1
START_MS=1
START_TASK=1
START_SUBTASK=1
FOCUS_ONLY="${FOCUS_ONLY:-false}"        # --focus-only: skip prefix closure, jump to START_* (legacy jump-ahead)
DRY_RECONCILE="${DRY_RECONCILE:-false}"  # --dry-reconcile: audit non-terminal items, then exit (no execution)
PARALLEL_RESEARCH="${PARALLEL_RESEARCH:-false}"  # Optional parallel research for next item
# Tmux live agent panes: open a viewer pane beside the pipeline for every MAJOR
# agent invocation (research/breakdown/delta/impl/verify/validation/fixer/bug
# hunt) when running inside tmux. "auto" (default) = on iff $TMUX is set;
# "off"/"no-tmux-panes" disables; "on"/"--tmux-panes" forces (creates panes via
# the tmux server even if this script itself wasn't launched from a pane).
PRD_TMUX_PANES="${PRD_TMUX_PANES:-auto}"
# Viewer-pane split orientation: "h" (default) = panes separated by a HORIZONTAL
# line — stacked below the pipeline pane (tmux split-window -v, main-horizontal
# layout), so every pane uses the full window width and viewer lines truncate
# at maximum length. "v" = panes separated by a vertical line — side by side
# to the right (tmux split-window -h, main-vertical layout). --tmux-split h|v.
PRD_TMUX_SPLIT="${PRD_TMUX_SPLIT:-h}"
ONLY_VALIDATE="${ONLY_VALIDATE:-false}" # Run only the validation step
ONLY_BUG_HUNT="${ONLY_BUG_HUNT:-false}" # Run only the bug finding step
# Long agent stages are checkpointed so a later failure (a misconfigured fixer,
# a crash, Ctrl-C) never forces them to run again: see _prd_val_ckpt_* and the
# bugfix-session resume. These two flags opt OUT of the reuse.
REVALIDATE="${REVALIDATE:-false}"       # --revalidate: ignore the validation checkpoint
REHUNT="${REHUNT:-false}"               # --rehunt: new bug hunt even if the last one's fixes Failed
SINGLE_SESSION="${SINGLE_SESSION:-false}" # Disable auto-flow between sessions
TARGET_SESSION="${TARGET_SESSION:-}"       # Manual session selection
# Accept PRD edits as the new baseline WITHOUT generating a delta session.
# Use when PRD.md was edited (docs/refinements/reflecting finished work) but the
# work is already complete and validated, so you want the next run to stay
# idempotent instead of spawning a delta. Refreshes prd_snapshot.md only.
ACCEPT_PRD_CHANGES="${ACCEPT_PRD_CHANGES:-false}"
# Adopt a synthesized PRD for an ALREADY-IMPLEMENTED legacy codebase. Creates a
# baseline session, stubs a single completed task (no breakdown, no tokens
# wasted on planning already-shipped code), then skips straight to validation +
# bug hunting. Implementation loop is skipped. The next PRD.md edit produces a
# normal delta session, so deltas can drive ongoing development. Escape hatch
# for integrating run-prd.sh into existing projects after writing the PRD.
ADOPT_PRD="${ADOPT_PRD:-false}"
# User-requested re-breakdown of an IN-PROGRESS session: the BREAKDOWN_AGENT
# re-creates the affected tasks in place against the current PRD (the same
# remedy the failure supervisor has, in the user's hands). Skips the
# PRD-changed prompt; on success the run restarts on the new tree. Optional
# free-text brief for the agent: --rebreakdown-brief=... / REBREAKDOWN_BRIEF.
# See rebreakdown_run. Env: REBREAKDOWN=true REBREAKDOWN_BRIEF=""
REBREAKDOWN="${REBREAKDOWN:-false}"
REBREAKDOWN_BRIEF="${REBREAKDOWN_BRIEF:-}"
MANUAL_START=false
# Standalone working plan (delta-equivalent) instead of a full-project PRD
# baseline. --plan <file> / PLAN_FILE points PRD_FILE at the plan and
# enables STANDALONE_PLAN mode: the plan is broken down DIRECTLY (there is
# no baseline PRD to diff a delta from), and a changed/new plan creates a
# new plan session that uses the plan as-is instead of generating a
# diff-based delta PRD. For projects with no PRD.md.
PLAN_FILE="${PLAN_FILE:-}"
STANDALONE_PLAN="${STANDALONE_PLAN:-false}"

while getopts "s:p:m:t:u:rv-:" opt; do
  case $opt in
    s) SCOPE=$OPTARG ;;
    p) START_PHASE=$OPTARG; MANUAL_START=true ;;
    m) START_MS=$OPTARG; MANUAL_START=true ;;
    t) START_TASK=$OPTARG; MANUAL_START=true ;;
    u) START_SUBTASK=$OPTARG; MANUAL_START=true ;;
    r) PARALLEL_RESEARCH=true ;;
    v) ONLY_VALIDATE=true ;;
    -)
      case "${OPTARG}" in
        scope)       SCOPE="${@[$OPTIND]}"; OPTIND=$(( OPTIND + 1 )) ;;
        scope=*)     SCOPE="${OPTARG#*=}" ;;
        phase)       START_PHASE="${@[$OPTIND]}"; OPTIND=$(( OPTIND + 1 )); MANUAL_START=true ;;
        phase=*)     START_PHASE="${OPTARG#*=}"; MANUAL_START=true ;;
        milestone)   START_MS="${@[$OPTIND]}"; OPTIND=$(( OPTIND + 1 )); MANUAL_START=true ;;
        milestone=*) START_MS="${OPTARG#*=}"; MANUAL_START=true ;;
        task)        START_TASK="${@[$OPTIND]}"; OPTIND=$(( OPTIND + 1 )); MANUAL_START=true ;;
        task=*)      START_TASK="${OPTARG#*=}"; MANUAL_START=true ;;
        subtask)     START_SUBTASK="${@[$OPTIND]}"; OPTIND=$(( OPTIND + 1 )); MANUAL_START=true ;;
        subtask=*)   START_SUBTASK="${OPTARG#*=}"; MANUAL_START=true ;;
        parallel-research) PARALLEL_RESEARCH=true ;;
        focus-only)      FOCUS_ONLY=true ;;
        dry-reconcile)   DRY_RECONCILE=true ;;
        validate)    ONLY_VALIDATE=true ;;
        bug-hunt)    ONLY_BUG_HUNT=true ;;
        revalidate)  REVALIDATE=true ;;
        rehunt)      REHUNT=true ;;
        skip-bug-finding) SKIP_BUG_FINDING=true ;;
        single-session) SINGLE_SESSION=true ;;
        no-auto-flow)   SINGLE_SESSION=true ;;
        accept-prd-changes) ACCEPT_PRD_CHANGES=true ;;
        adopt-prd)        ADOPT_PRD=true ;;
        rebreakdown)         REBREAKDOWN=true ;;
        rebreakdown-brief)   REBREAKDOWN_BRIEF="${@[$OPTIND]}"; OPTIND=$(( OPTIND + 1 )) ;;
        rebreakdown-brief=*) REBREAKDOWN_BRIEF="${OPTARG#*=}" ;;
        no-supervisor)    SUPERVISOR=false ;;
        no-hang-monitor)  HANG_MONITOR=false ;;
        halt-on-escalate) SUPERVISOR_HALT_ON_ESCALATE=true ;;
        no-escalate-chat) SUPERVISOR_ESCALATE_CHAT=false ;;
        escalate-env)      SUPERVISOR_ESCALATE_ENV_FILE="${@[$OPTIND]}"; OPTIND=$(( OPTIND + 1 )) ;;
        escalate-env=*)    SUPERVISOR_ESCALATE_ENV_FILE="${OPTARG#*=}" ;;
        tmux-panes)       PRD_TMUX_PANES=on ;;
        no-tmux-panes)    PRD_TMUX_PANES=off ;;
        tmux-split)       PRD_TMUX_SPLIT="${@[$OPTIND]}"; OPTIND=$(( OPTIND + 1 )) ;;
        tmux-split=*)     PRD_TMUX_SPLIT="${OPTARG#*=}" ;;
        session)        TARGET_SESSION="${@[$OPTIND]}"; OPTIND=$(( OPTIND + 1 )) ;;
        session=*)      TARGET_SESSION="${OPTARG#*=}" ;;
        plan)           PLAN_FILE="${@[$OPTIND]}"; OPTIND=$(( OPTIND + 1 )) ;;
        plan=*)         PLAN_FILE="${OPTARG#*=}" ;;
        *) print -u2 "run-prd.sh: unknown option --${OPTARG%%=*}"; usage_hint; exit 1 ;;
      esac ;;
    *) usage_hint; exit 1 ;;  # zsh getopts already printed "bad option" / missing value
  esac
done

# Validate viewer-pane split orientation (fail fast — a typo must not silently
# fall back to one of the two layouts)
PRD_TMUX_SPLIT="${(L)PRD_TMUX_SPLIT:-h}"
case $PRD_TMUX_SPLIT in
  h|horizontal) PRD_TMUX_SPLIT=h ;;
  v|vertical)   PRD_TMUX_SPLIT=v ;;
  *) print -P "%F{red}[ERROR]%f Invalid split orientation: '$PRD_TMUX_SPLIT' (PRD_TMUX_SPLIT). Must be: h (panes stacked, full-width lines) or v (panes side by side)"; exit 1 ;;
esac

# Validate scope
case $SCOPE in
  phase|milestone|task|subtask) ;;
  *) print -P "%F{red}[ERROR]%f Invalid scope: '$SCOPE'. Must be: phase, milestone, task, or subtask"; exit 1 ;;
esac

# --- 3. Configuration ---
# Pipeline agents: pi (pi.dev) headless wrappers defined in ~/.config/zsh/functions.zsh
#   piz  = pi + z.ai, print mode, default model glm-5.2 (override via PI_MODEL)
#   pizt = forced glm-5-turbo (faster; use for implementation via IMPL_AGENT)
AGENT="${AGENT:-piz}"
RESEARCH_AGENT="${RESEARCH_AGENT:-$AGENT}"
# Task breakdown on OpenAI GPT-6.2 Astra via pioa (ChatGPT subscription,
# usage deliberately limited to interactive planning (poai) + this breakdown
# stage). pioa is CLI-flag-only (~/.config/zsh/functions.zsh) — nothing is
# persisted to pi settings, so a bare `pi` never inherits it. Breakdown
# defaults to xhigh unless its role spec sets PI_THINKING.
# When the sub lapses: BREAKDOWN_AGENT=pizr prd ... (or restore pizr
# here). If auth goes stale (bogus billing/model errors), re-login:
# pi auth (openai) log out/in again.
BREAKDOWN_AGENT="${BREAKDOWN_AGENT:-pizr}"
# Implementation agent: WRITES CODE - the per-task/subtask PRP-execute step, plus
# the post-validation Fix step. Defaults to pizt = glm-5-turbo (faster codegen).
# To run implementation on the same model as research: IMPL_AGENT=$RESEARCH_AGENT ...
IMPL_AGENT="${IMPL_AGENT:-pizf}"
# Binary classifier (no tools, no session) for COSMETIC/SUBSTANTIVE & CLEAN/DIRTY.
# glm-5-turbo = cheap/fast one-word answers. Retries are fresh calls
# (--no-session leaves nothing to resume).
CLASSIFIER_AGENT="${CLASSIFIER_AGENT:-pizc}"
# Validation agent: reads the codebase, writes validate.sh + validation_report.md,
# and pokes at the implementation. Defaults to pizr, like the bug finder.
VALIDATION_AGENT="${VALIDATION_AGENT:-pizr}"
BUG_FINDER_AGENT="${BUG_FINDER_AGENT:-pizr}"
# DEPRECATED / UNUSED: the bug hunt used to hand a missing-JSON verdict off to
# a separate "force" agent (strong reasoning, default pizr) that converted the
# transcript into JSON. That recovery is now done by nudging the bug finder's
# OWN session to re-emit its verdict as JSON (see the NUDGE LOOP in the bug-hunt
# stage) -- higher fidelity, since the agent holds its own findings in context
# and converts its own report. The variable is kept for backwards compatibility
# with env overrides but no longer drives any behavior.
FORCE_AGENT="${FORCE_AGENT:-pizr}"
TASKS_FILE="${TASKS_FILE:-tasks.json}"
PRD_FILE="${PRD_FILE:-PRD.md}"
# An explicitly supplied standalone plan wins over the default PRD and
# switches the pipeline into standalone-plan mode (see Parameter Parsing).
if [[ -n "$PLAN_FILE" ]]; then
    PRD_FILE="$PLAN_FILE"
    STANDALONE_PLAN=true
    if [[ ! -f "$PRD_FILE" || ! -s "$PRD_FILE" ]]; then
        print -P "%F{red}[ERROR]%f --plan file not found (or empty): $PRD_FILE"
        exit 1
    fi
fi
PLAN_DIR="${PLAN_DIR:-plan}"
CURRENT_PROCESSING_ID=""  # Set by execute_item for smart_commit protection
CURRENT_PROCESSING_STATUS=""  # The status to apply to current item after restore (Complete/Failed)

# Consecutive non-implementation streak tracker. When the execution loop hits
# several items in a row that it CANNOT implement (issue / failure / dep-blocked),
# that is almost always a SYSTEMATIC blocker (broken build, missing dependency,
# an unpushed git tag, contradictory requirements) that will fail every
# downstream item too. Rather than silently walking past whole sections of work
# — implementing unrelated items and even docs on top of the hole — we HALT the
# run loudly so the root cause can be fixed. See handle_item_result /
# run_item_and_check below, and check_dependencies_satisfied.
ISSUE_STREAK=0
ISSUE_STREAK_MAX="${ISSUE_STREAK_MAX:-3}"

# --- Failure supervisor, hang monitor, quarantine (see the big block above
# execute_item for the full story) ---
# SUPERVISOR: a strong agent that is NOT running during normal operation. It is
# woken only when an item fails (or the hang monitor suspects a stuck agent),
# diagnoses the failure and picks a remedy; anything it cannot safely fix is
# escalated to a human (Mattermost ping if MATTERMOST_WEBHOOK_URL is a URL).
SUPERVISOR="${SUPERVISOR:-true}"
SUPERVISOR_AGENT="${SUPERVISOR_AGENT:-pizr}"
SUPERVISOR_MAX_ROUNDS="${SUPERVISOR_MAX_ROUNDS:-3}"      # supervisor interventions per item per run
SUPERVISOR_TIMEOUT="${SUPERVISOR_TIMEOUT:-2700}"         # watchdog for one diagnosis
SUPERVISOR_REBREAKDOWN_MAX="${SUPERVISOR_REBREAKDOWN_MAX:-2}"  # re-breakdowns per session
SUPERVISOR_PRP_MAX_DIFF="${SUPERVISOR_PRP_MAX_DIFF:-80}" # changed PRP lines still "minor/procedural"
SUPERVISOR_HALT_ON_ESCALATE="${SUPERVISOR_HALT_ON_ESCALATE:-false}"
# Escalation UX: open an INTERACTIVE pi session continuing the supervisor's own
# conversation in a new tmux window, so the human can drop in and chat with full
# context after reading the Mattermost ping / ESCALATION.md. Best-effort (tmux
# only); the window deliberately outlives the pipeline run.
SUPERVISOR_ESCALATE_CHAT="${SUPERVISOR_ESCALATE_CHAT:-true}"
# Env-prep file for escalation chat windows (SUPERVISOR_ESCALATE_ENV_FILE /
# --escalate-env). tmux new-window commands run through a NON-interactive
# shell, so the rc chain never executes there — unlike every pipeline agent,
# which inherits the shell that launched run-prd.sh. Env referenced by MCP
# auth headers ("Bearer ${Z_AI_API_KEY}" in ~/.pi/agent/mcp.json) then never
# reaches pi and every chat window fails its MCP startup probe (z.ai's gateway
# answers its REST error envelope over HTTP 200 and pi reports "this URL does
# not appear to speak MCP" for web_search/zread). Before a chat opens,
# _sup_escalate_env_missing() checks the env a NEW tmux window would inherit;
# the file below is sourced in the window ONLY when a referenced var is
# actually missing, so an already-prepped environment (tmux
# set-environment -g, ...) is left untouched. Default ~/.secrets.sh (pure
# POSIX exports). none|false|off disables sourcing entirely.
SUPERVISOR_ESCALATE_ENV_FILE="${SUPERVISOR_ESCALATE_ENV_FILE:-$HOME/.secrets.sh}"
case "${(L)SUPERVISOR_ESCALATE_ENV_FILE}" in
    none|false|off|0) SUPERVISOR_ESCALATE_ENV_FILE="" ;;
esac
# SUPERVISOR MEMORY / HANDOFF (token discipline): the supervisor used to run
# its whole pipeline session in ONE sticky pi session, so every item's
# diagnosis piled onto the last and the model burned tokens re-reading its own
# history. Now one FRESH supervisor session per work item (re-invoked/resumed
# for that item's retry rounds; each pipeline run uses its own session ids via
# PRD_SUP_RUN_TAG). What a new session knows about earlier items comes from
# condensed handoff summaries: the moment a NEW supervisor session is invoked,
# the PREVIOUS one is summarized in parallel by the dumbest, fastest agent
# (SUPERVISOR_SUMMARY_AGENT - one-shot, sessionless, condensed transcript in on
# stdin, summary out on stdout; the SHELL appends it to
# <session>/supervisor/handoff/summaries.md, so the summarizer needs no tools)
# and every new supervisor is pointed at that file. When the summary lands
# while the new supervisor is still working, it is softly tapped on the
# shoulder: _sup_tap appends a one-line user message to its session file,
# which the agent sees on its next re-invocation of that session. Empty
# SUPERVISOR_SUMMARY_AGENT disables the handoff entirely.
SUPERVISOR_SUMMARY_AGENT="${SUPERVISOR_SUMMARY_AGENT:-piznt}"
SUPERVISOR_SUMMARY_TIMEOUT="${SUPERVISOR_SUMMARY_TIMEOUT:-300}"
# Eager handoff: summarize a supervisor session the moment its item's
# supervision ENDS (run_item_and_check) instead of only when the next
# supervisor session is invoked. Costs one summarizer call per supervised
# item even when no successor ever needs it; buys availability - the next
# supervisor (this run or the next) starts with the summary already on disk
# instead of racing it. Background summarizers serialize; either way nothing
# ever blocks the pipeline.
SUPERVISOR_SUMMARY_EAGER="${SUPERVISOR_SUMMARY_EAGER:-false}"
# Per-run uniqueness for supervisor session ids (see supervise_failure).
PRD_SUP_RUN_TAG="$(date +%Y%m%d%H%M%S)-$$"
# Wrappers a supervisor may hand a retry to (space-separated function names).
SUPERVISOR_AGENT_POOL="${SUPERVISOR_AGENT_POOL:-}"

# Convert configured role specs into single callable tokens before any launch.
source "${PRD_SELF:h}/agent-config.zsh" || exit 1
for _prd_role in AGENT RESEARCH_AGENT BREAKDOWN_AGENT IMPL_AGENT VALIDATION_AGENT BUG_FINDER_AGENT \
    CLASSIFIER_AGENT SUPERVISOR_AGENT SUPERVISOR_SUMMARY_AGENT; do
    _prd_configure_agent "$_prd_role" || exit 1
done
unset _prd_role
PRD_BREAKDOWN_THINKING=$(_prd_agent_thinking "$BREAKDOWN_AGENT" xhigh)
PRD_REBREAKDOWN_THINKING=$(_prd_agent_thinking "$BREAKDOWN_AGENT" high)
PRD_SUPERVISOR_THINKING=$(_prd_agent_thinking "$SUPERVISOR_AGENT" xhigh)

# --- Project checks (orchestrator-run; manual: PROJECT CHECKS) ----------------
# Repos declare their checks in CHECKS_FILE (JSON): which commands verify a
# work item, which are required, and which are expensive enough to defer to the
# final gate. Nothing is assumed about the repo (no Make/Docker/test framework
# sniffing); a repo without the file simply has nothing the pipeline can
# verify, which is reported as exactly that. The ORCHESTRATOR runs the checks
# itself after the implementing agent has exited (check-gate.zsh): a check
# launched inside a one-shot agent session dies with the session, an agent's
# "I ran the checks" is not evidence, and a bg_run launch receipt is not a
# result. Outcomes are tracked distinctly (passed / failed / timeout /
# cancelled / not_run); a failure goes back to the same agent for up to
# CHECK_FIX_MAX fix rounds before the supervisor is woken; an interruption is
# retried within CHECK_RETRY_MAX and never recorded as a code failure.
CHECKS_FILE="${CHECKS_FILE:-.prd/checks.json}"
CHECK_TIMEOUT="${CHECK_TIMEOUT:-1800}"          # seconds per attempt (0 = off)
CHECK_RETRY_MAX="${CHECK_RETRY_MAX:-5}"         # interruptions (timeout/external kill) retried per run
CHECK_KILL_AFTER="${CHECK_KILL_AFTER:-30}"      # SIGTERM -> SIGKILL grace for a timed-out check
CHECK_FIX_MAX="${CHECK_FIX_MAX:-3}"             # fix rounds by the SAME agent before the supervisor
CHECK_DEFER="${CHECK_DEFER:-}"                 # comma list: subtask checks to defer to the final gate for THIS run
CHECK_SHELL="${CHECK_SHELL:-}"                 # shell for check commands (default: bash if present, else sh)
for _prd_num in CHECK_TIMEOUT CHECK_RETRY_MAX CHECK_KILL_AFTER CHECK_FIX_MAX; do
    if [[ "${(P)_prd_num}" != <-> ]]; then
        case $_prd_num in
            CHECK_TIMEOUT) _prd_val=1800 ;; CHECK_RETRY_MAX) _prd_val=5 ;;
            CHECK_KILL_AFTER) _prd_val=30 ;; CHECK_FIX_MAX) _prd_val=3 ;;
        esac
        print -P "%F{yellow}[WARN]%f ${_prd_num}=${(P)_prd_num} is not a number — using $_prd_val."
        typeset -g "$_prd_num=$_prd_val"
    fi
done
unset _prd_num _prd_val
# Plan preflight: a lightweight check of every fresh PRP right after research, inside
# the background research chain only (HARD RULE: after research or not at all)
# (cited files exist, the approach covers the requirements, acceptance checks
# can fail). Defects go back to research for up to PREFLIGHT_FIX_MAX rounds.
PREFLIGHT="${PREFLIGHT:-true}"
PREFLIGHT_FIX_MAX="${PREFLIGHT_FIX_MAX:-2}"
PREFLIGHT_TIMEOUT="${PREFLIGHT_TIMEOUT:-600}"
PRD_CHECKS="${PRD_SELF:h}/prd-checks"
source "${PRD_SELF:h}/check-gate.zsh" || exit 1
ITEM_FAIL_CHECKS=""   # evidence file of the last failed required checks (see prd_checks_note)
if [[ -f "$CHECKS_FILE" ]]; then
    if [[ ! -x "$PRD_CHECKS" ]] || ! (( $+commands[python3] )); then
        print -P "%F{red}[ERROR]%f $CHECKS_FILE declares project checks but prd-checks (next to run-prd.sh) or python3 is missing. Install them or remove the file; the pipeline will not run required checks blind."
        exit 1
    fi
    if ! _prd_chk_err=$("$PRD_CHECKS" plan --config "$CHECKS_FILE" --stage final 2>&1 >/dev/null); then
        print -P "%F{red}[ERROR]%f Invalid check configuration in $CHECKS_FILE:"
        print -r -- "$_prd_chk_err" | sed 's/^/    /'
        exit 1
    fi
fi

# Set a failed item's partial work aside (a git ref) instead of leaving it in
# the working tree for every later agent to trip over / accidentally commit.
QUARANTINE_FAILED="${QUARANTINE_FAILED:-true}"
# HANG MONITOR: every HANG_CHECK_INTERVAL seconds, cheap deterministic checks
# (silence, open tool call, process tree, CPU) score how likely a running agent
# is stuck; only a suspicious score wakes the supervisor to judge it.
HANG_MONITOR="${HANG_MONITOR:-true}"
HANG_CHECK_INTERVAL="${HANG_CHECK_INTERVAL:-600}"
# Silence that counts as suspicious. A check run (typecheck, test suite, make
# check) legitimately takes 3-5 min on a fast box and 15+ min on a slow one,
# and the session file CANNOT move while a long tool call is open (the result
# is only appended when the command returns). The idle threshold must exceed
# one full slow-machine check run, or every long test run scores suspicious
# and wakes the supervisor to judge a perfectly healthy agent.
HANG_IDLE_MIN="${HANG_IDLE_MIN:-900}"
HANG_SCORE_MIN="${HANG_SCORE_MIN:-50}"
HANG_RESTART_MAX="${HANG_RESTART_MAX:-2}"
HANG_TRIAGE_TIMEOUT="${HANG_TRIAGE_TIMEOUT:-900}"
PRD_SV="${0:A:h}/prd-sv"
if [[ ! -x "$PRD_SV" ]] || ! (( $+commands[python3] )); then
    [[ "$HANG_MONITOR" == "true" ]] && print -P "%F{yellow}[WARN]%f prd-sv helper not found next to run-prd.sh (or no python3) — hang monitor disabled."
    HANG_MONITOR=false
fi
# Hard ceiling for ONE implementation run. With liveness judged by the hang
# monitor + supervisor, the blunt wall-clock watchdog only has to be a backstop,
# so it gets room (4h) instead of killing agents that are simply still working.
# An explicit PI_AGENT_TIMEOUT from the user still wins; with the monitor or
# the supervisor off, the old 1h default stays.
if [[ -z "${IMPL_TIMEOUT:-}" ]]; then
    if [[ -n "$_PRD_USER_PI_TIMEOUT" ]]; then
        IMPL_TIMEOUT="$_PRD_USER_PI_TIMEOUT"
    elif [[ "$HANG_MONITOR" == "true" && "$SUPERVISOR" == "true" ]]; then
        IMPL_TIMEOUT=14400
    else
        IMPL_TIMEOUT="${PI_AGENT_TIMEOUT:-3600}"
    fi
fi

# --- Deterministic task-ID canonicalization ---
#
# WHY THIS EXISTS: the breakdown model sometimes emits numbering that
# CONTINUES across siblings instead of resetting per parent — e.g. task T2's
# subtasks numbered S4,S5,S6 because T1 ended at S3. The execution loops
# address items by ARRAY INDEX derived from the ID's numeric components
# (get_item_title / get_item_description / get_item_prd_selectors all do
# jq .backlog[p].milestones[m].tasks[t].subtasks[n-1]), so non-canonical
# numbering silently mis-addresses every downstream lookup: titles/descriptions
# come back empty, selectors grab the wrong PRD sections, and the run fails or
# implements the wrong item.
#
# The numbering is a DETERMINISTIC label — the item's 1-based position within
# its parent — so we never trust the model for it and never re-ask. We
# renumber positionally (P1.. per backlog, M1.. per phase, T1.. per milestone,
# S1.. per task) and rewrite EVERY reference to the old IDs across the whole
# document: id fields, dependencies arrays, and free-text mentions in
# title/description/context_scope, so cross-references stay coherent. Item
# work directories under $SESSION_DIR named after old IDs (dots stripped, per
# generate_dirname) are renamed to match, keeping PRP.md/research/issue
# feedback aligned with the new IDs.
#
# Reference rewriting uses ONE single-pass alternation, longest ID first, with
# token-boundary guards — a replacement can never be re-matched by a shorter
# rule, so swaps/cascades (T1<->T2 reordering) are handled safely. Idempotent:
# an already-canonical file is left untouched on disk (no write at all).
#
# References in SHORTHAND form ("T2.S1", "S4") cannot be rewritten
# deterministically (ambiguous across parents) — which is why the breakdown
# prompts now mandate full dotted IDs everywhere.
#
# Usage: canonicalize_task_ids <tasks_file> [session_dir] [quiet]
#   quiet: suppress the no-op "already canonical" line (used from
#   restore_tasks_json, which runs per item and must not spam).
canonicalize_task_ids() {
    local file=$1
    local sdir=${2:-}
    local mode=${3:-}
    [[ -f "$file" ]] || return 0
    python3 - "$file" "$sdir" "$mode" <<'CANONPYEOF'
import json, os, re, sys

path = sys.argv[1]
session_dir = sys.argv[2] if len(sys.argv) > 2 else ""
quiet = len(sys.argv) > 3 and sys.argv[3] == "quiet"

try:
    with open(path, encoding="utf-8") as fh:
        data = json.load(fh)
except Exception as exc:
    # Leave the file untouched; the caller's corruption/recovery path owns it.
    print("[IDS] ERROR: %s is not parseable JSON (%s) - leaving it untouched" % (path, exc))
    sys.exit(1)

backlog = data.get("backlog") if isinstance(data, dict) else None
if not isinstance(backlog, list):
    if not quiet:
        print("[IDS] no backlog array in %s - nothing to canonicalize" % path)
    sys.exit(0)

# Pass 1: assign canonical positional IDs; build old->new mapping.
ids = []        # canonical ids in document order
mapping = {}    # old id string -> new id string
duplicates = []

def reg(old, new):
    ids.append(new)
    if isinstance(old, str) and old:
        if old in mapping and mapping[old] != new:
            duplicates.append(old)
        mapping[old] = new
    return new

for pi, phase in enumerate(backlog, 1):
    if not isinstance(phase, dict):
        continue
    phase["id"] = reg(phase.get("id"), "P%d" % pi)
    for mi, ms in enumerate(phase.get("milestones") or [], 1):
        if not isinstance(ms, dict):
            continue
        ms["id"] = reg(ms.get("id"), "%s.M%d" % (phase["id"], mi))
        for ti, task in enumerate(ms.get("tasks") or [], 1):
            if not isinstance(task, dict):
                continue
            task["id"] = reg(task.get("id"), "%s.T%d" % (ms["id"], ti))
            for si, sub in enumerate(task.get("subtasks") or [], 1):
                if not isinstance(sub, dict):
                    continue
                sub["id"] = reg(sub.get("id"), "%s.S%d" % (task["id"], si))

changes = {o: n for o, n in mapping.items() if o != n}
idset = set(ids)

def find_dangling(node, owner):
    out = []
    if isinstance(node, dict):
        here = node.get("id") or owner
        deps = node.get("dependencies")
        if isinstance(deps, list):
            for d in deps:
                if isinstance(d, str) and d not in idset:
                    out.append((here, d))
        for v in node.values():
            out.extend(find_dangling(v, here))
    elif isinstance(node, list):
        for x in node:
            out.extend(find_dangling(x, owner))
    return out

if not changes:
    if not quiet:
        print("[IDS] task IDs already canonical (%d items) - no changes" % len(ids))
        for owner, dep in find_dangling(data, "?"):
            print("[IDS] WARNING: %s depends on %r which does not exist" % (owner, dep))
    sys.exit(0)

# Pass 2: rewrite every old-ID reference anywhere in the document (ids,
# dependencies, prose) in ONE pass. Alternation is ordered longest-first, so
# at any position the longest old ID wins; because re.sub never rescans
# replaced text, a produced new ID can never be corrupted by a later rule
# (handles swap/cascade renumbering). Boundaries: not preceded by a token
# char; not followed by a digit (so P1 never corrupts P10, while P1.M1.T1
# still matches inside a dangling P1.M1.T1.S99).
alts = sorted(changes, key=len, reverse=True)
pat = re.compile(
    r"(?<![A-Za-z0-9_.])(" + "|".join(re.escape(a) for a in alts) + r")(?![0-9])"
)
stats = [0]

def fix(s):
    def repl(m):
        stats[0] += 1
        return changes[m.group(1)]
    return pat.sub(repl, s)

def walk(node):
    if isinstance(node, str):
        return fix(node)
    if isinstance(node, list):
        return [walk(x) for x in node]
    if isinstance(node, dict):
        return {k: walk(v) for k, v in node.items()}
    return node

data = walk(data)

# Atomic write: never leave a half-written tasks.json behind.
tmp = path + ".ids.tmp"
try:
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(data, fh, ensure_ascii=False, indent=2)
        fh.write("\n")
    os.replace(tmp, path)
except Exception as exc:
    print("[IDS] ERROR: could not rewrite %s (%s) - original left untouched" % (path, exc))
    try:
        os.remove(tmp)
    except OSError:
        pass
    sys.exit(1)

print("[IDS] renumbered %d id(s), rewrote %d reference(s):" % (len(changes), stats[0]))
for old in sorted(changes, key=lambda s: (s.count("."), s)):
    print("[IDS]   %s -> %s" % (old, changes[old]))

# Keep item work dirs (PRP.md, research/, issue feedback) aligned with the new
# IDs. Two-phase (park at a temp name, then move into place) so a swap/cascade
# of dir names can never collide with itself.
if session_dir and os.path.isdir(session_dir):
    renames = []
    for old, new in sorted(changes.items()):
        od = os.path.join(session_dir, old.replace(".", ""))
        nd = os.path.join(session_dir, new.replace(".", ""))
        if od != nd and os.path.isdir(od):
            renames.append((od, nd))
    parked = []
    for od, nd in renames:
        td = od + ".idsmoving"
        try:
            os.rename(od, td)
            parked.append((td, od, nd))
        except OSError as exc:
            print("[IDS] WARNING: could not stage item dir %s (%s)" % (od, exc))
    for td, od, nd in parked:
        if os.path.exists(nd):
            print("[IDS] WARNING: item dir %s already exists; restored %s to its old name" % (nd, od))
            try:
                os.rename(td, od)
            except OSError:
                pass
            continue
        os.rename(td, nd)
        print("[IDS] moved item dir %s -> %s" % (os.path.basename(od), os.path.basename(nd)))

for old in duplicates:
    print("[IDS] WARNING: old id %r appeared more than once - its references were ambiguous" % old)
for owner, dep in find_dangling(data, "?"):
    print("[IDS] WARNING: %s depends on %r which does not exist" % (owner, dep))
CANONPYEOF
}

# Research bookkeeping must never DOWNGRADE an item the main path already
# finished. The supervisor runs in parallel and may reach its `tsk update ...`
# minutes after the main path completed the parent — whose Complete cascades
# down to this very item. Same clobber as restore_tasks_json step 4, other side.
# Usage: tsk_update_if_pending <id> <status>
tsk_update_if_pending() {
    local st
    st=$(jq -r --arg i "$1" '[.. | objects | select(.id? == $i) | .status][0] // ""' "$TASKS_FILE" 2>/dev/null)
    case "$st" in
        Complete|Failed) return 0 ;;
    esac
    tsk -f "$TASKS_FILE" update "$1" "$2"
}

# Robust tasks.json restoration that re-applies all legitimate status changes
# This is CRITICAL - agents often corrupt tasks.json despite being forbidden
# Usage: restore_tasks_json [status_for_current_item]
# If status_for_current_item is provided, sets CURRENT_PROCESSING_ID to that status
# Always restores "Researching"/"Ready" for items the background research
# supervisor is actively working on (see RESEARCH_DIRNAMES plan).
restore_tasks_json() {
    local status_for_current="${1:-$CURRENT_PROCESSING_STATUS}"

    # Step 0: Snapshot legitimate supervisor status writes BEFORE reverting.
    #
    # The background research supervisor marks items "Researching"/"Ready" in
    # tasks.json. These are ORCHESTRATOR writes (not agent corruption) and MUST
    # survive the git checkout below. We snapshot them from the working tree
    # now, and re-apply after the revert using FILESYSTEM EVIDENCE as proof of
    # legitimacy (PRP.md exists -> Ready; research/ dir exists -> Researching).
    #
    # This replaces the old RESEARCH_DIRNAMES/RESEARCH_PID approach which could
    # lose statuses when the assoc array was out of sync with the live
    # supervisor (e.g. after start_background_research reset RESEARCH_DIRNAMES,
    # or when the supervisor PID check raced). Snapshot-from-working-tree is
    # authoritative: it captures exactly what the supervisor wrote.
    local _snap_researching="" _snap_ready="" _snap_failed=""
    # Failed is a terminal ORCHESTRATOR status too. It is never committed on
    # its own, so without this the next item's restore-from-HEAD silently put
    # a failed item back to Planned/Implementing: dependents saw a "pending"
    # producer instead of a failed one, and the end-of-loop HALT gate found no
    # Failed items and let validation run on top of the failure.
    if [[ -f "$TASKS_FILE" ]] && jq empty "$TASKS_FILE" 2>/dev/null; then
        _snap_failed=$(jq -r '.. | objects | select(.status? == "Failed") | .id // empty' "$TASKS_FILE" 2>/dev/null)
    fi
    if [[ "$PARALLEL_RESEARCH" == "true" && -f "$TASKS_FILE" ]] && jq empty "$TASKS_FILE" 2>/dev/null; then
        _snap_researching=$(jq -r '.. | objects | select(.status? == "Researching") | .id // empty' "$TASKS_FILE" 2>/dev/null)
        _snap_ready=$(jq -r '.. | objects | select(.status? == "Ready") | .id // empty' "$TASKS_FILE" 2>/dev/null)
    fi

    # Step 1: Restore from HEAD
    git checkout HEAD -- "$TASKS_FILE" 2>/dev/null || true

    # Step 2: Validate it's proper JSON
    if ! jq empty "$TASKS_FILE" 2>/dev/null; then
        print -P "%F{red}[PROTECT]%f CRITICAL: tasks.json corrupted even after restore from HEAD!"
        print -P "%F{yellow}[PROTECT]%f Attempting to restore from last known good commit..."
        # Try to find a good version in recent history
        git log --oneline -20 -- "$TASKS_FILE" | while read commit msg; do
            if git show "$commit:$TASKS_FILE" 2>/dev/null | jq empty 2>/dev/null; then
                print -P "%F{green}[PROTECT]%f Found good version at $commit"
                git show "$commit:$TASKS_FILE" > "$TASKS_FILE"
                break
            fi
        done
    fi

    # Step 2.5: Canonicalize task IDs (defensive, quiet). Every commit we
    # make is already canonical, but a legacy session committed before this
    # safeguard existed can restore non-canonical IDs from HEAD; renumber now
    # so steps 3-4 (and the caller) address items by canonical ID.
    canonicalize_task_ids "$TASKS_FILE" "$SESSION_DIR" quiet

    # Step 2.75: Re-apply Failed statuses of OTHER items (see Step 0).
    local _fid
    for _fid in ${(f)_snap_failed}; do
        [[ -z "$_fid" || "$_fid" == "$CURRENT_PROCESSING_ID" ]] && continue
        [[ "$(jq -r --arg i "$_fid" '[.. | objects | select(.id? == $i) | .status][0] // ""' "$TASKS_FILE" 2>/dev/null)" == "Failed" ]] && continue
        tsk -f "$TASKS_FILE" update "$_fid" Failed >/dev/null 2>&1 || true
    done

    # Step 3: Re-apply current processing task's status
    if [[ -n "$CURRENT_PROCESSING_ID" && -n "$status_for_current" ]]; then
        print -P "%F{cyan}[PROTECT]%f Re-applying $CURRENT_PROCESSING_ID -> $status_for_current"
        tsk -f "$TASKS_FILE" update "$CURRENT_PROCESSING_ID" "$status_for_current" 2>/dev/null || true
    fi

    # Step 4: Preserve background-research statuses across restore.
    # Re-apply from the pre-revert snapshot (authoritative: these were the live
    # statuses the supervisor wrote before we reverted). Use filesystem evidence
    # to confirm each is legitimate, and skip the currently-implementing item
    # (handled in step 3).
    if [[ "$PARALLEL_RESEARCH" == "true" ]]; then
        local _id _dir _terminal
        # Terminal AFTER the revert means the orchestrator itself put the item
        # there (step 2.75 Failed, step 3 Complete — and tsk cascades a Complete
        # parent down to its children). A pre-revert "Ready" snapshot of such a
        # child must NOT undo that. It used to: the completed item's subtasks
        # went back to Ready, tsk's ancestor recompute pulled the completed item
        # itself back to Ready, and every dependent deferred forever on
        # "S3=Ready" while the run marched on to validation.
        _terminal=" $(jq -r '.. | objects | select(.status? == "Complete" or .status? == "Failed") | .id? // empty' "$TASKS_FILE" 2>/dev/null | tr '\n' ' ') "
        # Re-apply Ready (PRP.md exists = research complete)
        for _id in ${(f)_snap_ready}; do
            [[ -z "$_id" || "$_id" == "$CURRENT_PROCESSING_ID" ]] && continue
            [[ "$_terminal" == *" $_id "* ]] && continue
            _dir="$SESSION_DIR/${_id//./}"
            if [[ -f "$_dir/PRP.md" ]]; then
                tsk -f "$TASKS_FILE" update "$_id" Ready 2>/dev/null || true
            fi
        done
        # Re-apply Researching (research dir exists = actively researched)
        for _id in ${(f)_snap_researching}; do
            [[ -z "$_id" || "$_id" == "$CURRENT_PROCESSING_ID" ]] && continue
            [[ "$_terminal" == *" $_id "* ]] && continue
            _dir="$SESSION_DIR/${_id//./}"
            if [[ -d "$_dir/research" ]]; then
                tsk -f "$TASKS_FILE" update "$_id" Researching 2>/dev/null || true
            fi
        done
    fi
}

# MCP server configuration for PRP creation (web search for research)
# DISABLED 2026-01-25: Testing if MCP server causes research phase stalls
# if [[ "$RESEARCH_AGENT" == "glp" ]]; then
#     PRP_AGENT_MCP_ARGS="--mcp-config=$(mcpp z-ai-web-search-prime)"
# else
#     PRP_AGENT_MCP_ARGS=""
# fi
PRP_AGENT_MCP_ARGS=""

# --- Tmux live agent panes --------------------------------------------------
#
# When run-prd.sh executes inside tmux, every MAJOR agent invocation (research/
# PRP creation, task breakdown, delta-PRD generation, implementation, verify
# re-prompts, validation, fixer, bug hunt + nudges) opens a live viewer pane in
# the SAME window, right next to the pipeline pane. The pane closes the moment
# its invocation finishes; the small grunt-work steps that run between sessions
# (stagecoach git commits, cleanup prompts, task updates, classifiers) get NO
# pane, so the window drops back to the bare pipeline pane while they run, and
# the next session opens a fresh pane when it starts. Parallel research "just
# works": panes are per-invocation, so the background research supervisor and
# the in-flight implementation each hold their own pane in the same window.
#
# HOW IT WORKS — the agent is NOT moved into the pane. The pipeline still runs
# every agent as its own child process: stdin-fed prompt temp files, watchdog
# timeouts, pipefail exit codes, and stdout capture (bug-hunt transcript,
# implementation result greps) are all untouched. The pane is a READ-ONLY live
# viewer rendered from the agent's on-disk record of the run:
#   * named runs: follow Pi's session log or the Claude Code wrapper's UUID
#     transcript. No changes to the agent's stdout or resume behavior.
#   * unnamed runs (validation, fixer): follow a temp log containing Pi JSON
#     events or Claude Code's stream-json output. Outside tmux the agent still
#     prints plain text.
# A viewer never outlives the pipeline: it polls its parent pid and exits (and
# closes its own pane) when the parent dies, so even a SIGKILLed run leaves no
# stale panes.
#
# Config: PRD_TMUX_PANES=auto (default; on when $TMUX/$TMUX_PANE are set) | on
# | off — or --tmux-panes / --no-tmux-panes on the command line. Split
# orientation (--tmux-split / PRD_TMUX_SPLIT): h (default) = panes separated
# by a horizontal line, stacked below the pipeline pane (tmux split-window -v
# + main-horizontal) so every pane uses the full window width and viewer lines
# truncate at maximum length; v = panes side by side to the right (tmux
# split-window -h + main-vertical — the old layout). The pipeline pane stays
# primary either way; pane title bars are enabled while agent panes exist and
# restored when the last one closes. If the window already had multiple panes
# before the run started (or before the pipeline pane was moved into it),
# layout/border management is skipped (we never stomp a hand-arranged window) —
# panes still open and close cleanly.
#
# WINDOW MOVES: the pipeline pane is addressed by its PANE id, never by the
# window it started in. tmux pane ids are stable across join-pane/move-pane,
# so if you move the pipeline pane to another window mid-run, every later
# agent pane opens in the window the pane CURRENTLY occupies, and layout/
# border management re-bases onto that window — instead of piling panes into
# the (possibly long-gone) window captured at startup.

PRD_TMUX_PANES_ON=false
PRD_TMUX_WIN=""                # window hosting the pipeline pane at init (force-mode target)
PRD_TMUX_PANE=""               # pipeline pane id ($TMUX_PANE); stable across window moves
PRD_TMUX_LAST_WIN=""           # window agent panes currently live in (move detection)
PRD_TMUX_BASE_PANES=0
PRD_TMUX_BORDER_SAVED=""      # "" = borders never turned on; "unset" = restore by unsetting
PRD_TMUX_BORDER_WIN=""         # window the saved border state was taken from / applied to
PRD_TMUX_BORDER_FMT_SET=false  # whether we set pane-border-format (restore/unset)
PRD_TMUX_MAIN_TITLE_SAVED=""
PRD_STATUS_TARGET=""
PRD_STATUS_SPLIT=""
PRD_STATUS_PREV_SPLIT=""
PRD_PANE_STATE=""             # file listing currently-open pane ids (shared with subshells)
PRD_PANE_VIEWER="$HOME/.cache/prd-pipeline/prd-pane-view.py"
PRD_PANE_CUR=""               # pane id opened by the most recent prd_pane_open
PRD_PANE_LOG=""               # log file of the most recent prd_pane_open (log mode)
typeset -a PRD_PANE_IDS        # in-process mirror of PRD_PANE_STATE

# Project session dir pi uses for $PWD: <agentDir>/sessions/--<cwd with /-> -
# see pi's getDefaultSessionDirPath(): `--${cwd.replace(/^[/\\]/,"").replace(/[/\\:]/g,"-")}--`
_pi_sessions_dir() {
    local base="${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}"
    # pi expandTilde()s an env override; mirror that for a leading ~
    [[ "$base" == \~* ]] && base="$HOME${base#\~}"
    local s="$PWD"
    s="${s#/}"
    s="${s//:/-}"
    s="${s//\//-}"
    print -r -- "$base/sessions/--${s}--"
}

# Write the pane-viewer script to its cache path (atomic rename; concurrent
# pipeline/child runs writing the same identical content are safe).
prd_pane_viewer_install() {
    local dir="${PRD_PANE_VIEWER:h}"
    mkdir -p "$dir" 2>/dev/null || return 1
    local tmp="$dir/.pane-view.$$.tmp"
    cat > "$tmp" <<'PRD_PANE_VIEWER_EOF'
#!/usr/bin/env python3
"""prd-pane-view.py — live read-only viewer for Pi and Claude Code.

Renders named sessions and captured JSON streams. Raw non-JSON lines
(stderr etc.) are echoed truncated.

Exits when the parent pipeline pid dies so panes never outlive the run, then
closes its own tmux pane (guarded: never the window's last pane).
Standard library only.
"""
import argparse
import glob
import json
import os
import shutil
import subprocess
import sys
import time

RESET, DIM, BOLD = "\x1b[0m", "\x1b[2m", "\x1b[1m"
RED, GREEN, BLUE = "\x1b[31m", "\x1b[32m", "\x1b[34m"
MAGENTA, CYAN = "\x1b[35m", "\x1b[36m"


def out(s=""):
    sys.stdout.write(s + "\n")
    sys.stdout.flush()


def cols():
    try:
        return max(shutil.get_terminal_size((120, 40)).columns, 40)
    except Exception:
        return 120


def oneline(s, n):
    s = " ".join(str(s).split())
    return s if len(s) <= n else s[: max(n - 1, 1)] + "\u2026"


def wrap(text, width, max_lines=200):
    lines = []
    for raw in text.splitlines():
        if not raw.strip():
            lines.append("")
            continue
        cur = ""
        for word in raw.split():
            trial = (cur + " " + word).strip()
            if len(trial) > width and cur:
                lines.append(cur)
                cur = word
            else:
                cur = trial
        lines.append(cur)
    return lines[:max_lines]


def blocks(msg):
    c = msg.get("content")
    if isinstance(c, list):
        return [b for b in c if isinstance(b, dict)]
    return []


def fmt_args(args, n):
    if not isinstance(args, dict):
        return oneline(args, n)
    parts = []
    for k in ("command", "path", "file", "pattern", "url"):
        if args.get(k):
            parts.append(oneline(args[k], n))
    if not parts:
        for k, v in list(args.items())[:3]:
            parts.append("%s=%s" % (k, oneline(v, 40)))
    return (" ".join(parts))[:n]


def render_message(msg):
    role = msg.get("role")
    if role == "system":
        return
    w = cols() - 4
    if role == "user":
        texts = [b.get("text", "") for b in blocks(msg) if b.get("type") == "text"]
        t = " ".join(texts)
        if t:
            out("%s\u25b8 prompt  %s%s" % (BLUE, oneline(t, w - 10), RESET))
        return
    if role == "toolResult":
        name = msg.get("toolName", "tool")
        err = bool(msg.get("isError"))
        content = " ".join(
            b.get("text", "") for b in blocks(msg) if b.get("type") == "text"
        )
        mark = RED + "\u2717" if err else GREEN + "\u2713"
        out("  %s %s: %s%s" % (mark, name, oneline(content, w - 10), RESET))
        return
    if role == "assistant":
        for b in blocks(msg):
            t = b.get("type")
            if t == "thinking":
                out("%s  ~ %s%s" % (DIM, oneline(b.get("thinking", ""), w - 6), RESET))
            elif t == "toolCall":
                out(
                    "%s  \u2192 %s %s%s"
                    % (CYAN, b.get("name", "?"), fmt_args(b.get("arguments"), w - 8), RESET)
                )
            elif t == "text":
                txt = (b.get("text") or "").strip()
                if txt:
                    for ln in wrap(txt, w - 2):
                        out("  " + ln)


def render_claude_message(msg, role):
    content = msg.get("content")
    if isinstance(content, str):
        content = [{"type": "text", "text": content}]
    normalized = []
    for b in content if isinstance(content, list) else []:
        if not isinstance(b, dict):
            continue
        t = b.get("type")
        if t == "tool_use":
            normalized.append({"type": "toolCall", "name": b.get("name", "?"),
                               "arguments": b.get("input")})
        elif t == "tool_result":
            result = b.get("content")
            render_message({"role": "toolResult", "isError": b.get("is_error"),
                            "content": ([{"type": "text", "text": result}]
                                        if isinstance(result, str) else result)})
        elif t in ("text", "thinking"):
            normalized.append(b)
    render_message({"role": role, "content": normalized})


def handle_line(line):
    if not line.strip():
        return
    try:
        d = json.loads(line)
    except Exception:
        out("%s  | %s%s" % (DIM, oneline(line, cols() - 6), RESET))
        return
    if not isinstance(d, dict):
        return
    t = d.get("type")
    if t in ("message", "message_end"):
        render_message(d.get("message") or {})
    elif t in ("assistant", "user") and isinstance(d.get("message"), dict):
        render_claude_message(d["message"], t)
    elif t == "result" and d.get("is_error"):
        out("%s  error: %s%s" % (RED, oneline(d.get("result") or d.get("errors") or d.get("subtype"), cols() - 10), RESET))
    elif t == "model_change":
        out("%s  model: %s/%s%s" % (DIM, d.get("provider"), d.get("modelId"), RESET))
    # everything else (deltas, custom metrics, session header, ...) is skipped


class Follower:
    """Incremental whole-line reader; tolerates truncation/replacement.
    seek_end=True attaches at the current end (session files carry the whole
    prior conversation of a resumed session — show only new activity);
    seek_end=False reads from byte 0 (log files are born empty microseconds
    before the pane opens; anything already in them must not be missed)."""

    def __init__(self, path, seek_end=True, start_offset=None):
        self.path = path
        self.seek_end = seek_end
        self.start_offset = start_offset
        self.f = None
        self.pos = 0

    def _open_at_end(self):
        try:
            self.f = open(self.path, "rb")
        except OSError:
            return False
        if self.start_offset is not None:
            size = os.fstat(self.f.fileno()).st_size
            self.pos = self.f.seek(self.start_offset if self.start_offset <= size else 0)
            self.start_offset = None
        else:
            self.pos = self.f.seek(0, os.SEEK_END) if self.seek_end else 0
        return True

    def poll(self):
        if self.f is None:
            if not self._open_at_end():
                return []
        try:
            st = os.stat(self.path)
        except OSError:
            return []
        try:
            if st.st_ino != os.fstat(self.f.fileno()).st_ino or st.st_size < self.pos:
                self.f.close()
                self.f = None
                self.pos = 0
                if not self._open_at_end():
                    return []
        except OSError:
            return []
        if self.f.tell() != self.pos:
            self.f.seek(self.pos)
        data = self.f.read()
        if not data:
            return []
        end = data.rfind(b"\n") + 1
        self.pos += end
        return [line.decode("utf-8", "replace") for line in data[:end].split(b"\n")[:-1]]


def resolve_session_file(sdir, sid, timeout):
    pat = os.path.join(sdir, "*_" + sid + ".jsonl")
    deadline = time.time() + timeout
    while time.time() < deadline:
        cands = glob.glob(pat)
        if cands:
            return max(cands, key=os.path.getmtime)
        time.sleep(0.25)
    return None


def parent_alive(pid):
    if not pid:
        return True
    try:
        os.kill(pid, 0)
        return True
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    except OSError:
        return True


def set_pane_title(label, elapsed):
    pane = os.environ.get("TMUX_PANE")
    if not pane:
        return
    mins = int(elapsed // 60)
    tag = "%dm" % mins if mins else "<1m"
    try:
        subprocess.run(
            ["tmux", "select-pane", "-t", pane, "-T", "%s \u00b7 %s" % (label, tag)],
            capture_output=True,
            timeout=5,
        )
    except Exception:
        pass


def close_own_pane():
    """Kill this viewer's pane unless it is the window's last pane."""
    pane = os.environ.get("TMUX_PANE")
    if not pane:
        return
    try:
        r = subprocess.run(
            ["tmux", "list-panes", "-t", pane], capture_output=True, timeout=5
        )
        if r.stdout.count(b"\n") > 1:
            subprocess.run(
                ["tmux", "kill-pane", "-t", pane], capture_output=True, timeout=5
            )
    except Exception:
        pass


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--label", required=True)
    ap.add_argument("--parent-pid", type=int, default=0)
    mx = ap.add_mutually_exclusive_group(required=True)
    mx.add_argument("--session-id")
    mx.add_argument("--session-file")
    mx.add_argument("--log-file")
    ap.add_argument("--sessions-dir", default="")
    ap.add_argument("--start-offset", type=int, default=0)
    ap.add_argument("--discover-timeout", type=int, default=600)
    a = ap.parse_args()

    out(MAGENTA + BOLD + "\u2500\u2500 prd \u25b8 " + a.label + " \u2500\u2500" + RESET)
    if a.session_id:
        out(
            "%s   session %s in %s%s"
            % (DIM, a.session_id, a.sessions_dir or "?", RESET)
        )
        out("%s   waiting for session file\u2026%s" % (DIM, RESET))
        path = resolve_session_file(a.sessions_dir, a.session_id, a.discover_timeout)
        if not path:
            out(
                "%s   no session file appeared after %ss — closing.%s"
                % (RED, a.discover_timeout, RESET)
            )
            close_own_pane()
            return
        out("%s   following %s%s" % (DIM, path, RESET))
    elif a.session_file:
        path = a.session_file
        out("%s   waiting for Claude session: %s%s" % (DIM, path, RESET))
    else:
        open(a.log_file, "a").close()  # ensure it exists
        out("%s   following %s%s" % (DIM, a.log_file, RESET))
        path = a.log_file

    fol = Follower(path, seek_end=bool(a.session_id),
                   start_offset=a.start_offset if a.session_file else None)
    last_event = time.time()
    last_beat = 0
    last_title = 0.0
    start = time.time()
    while True:
        got = False
        for line in fol.poll():
            got = True
            handle_line(line)
        if got:
            last_event = time.time()
        now = time.time()
        if now - last_event >= 60 and int(now - last_event) // 60 != last_beat:
            last_beat = int(now - last_event) // 60
            out(
                "%s\u00b7 waiting \u00b7 %dm since last event%s" % (DIM, last_beat, RESET)
            )
        if now - last_title >= 15:
            last_title = now
            set_pane_title(a.label, now - start)
        if not parent_alive(a.parent_pid):
            out("%s   pipeline exited — closing pane%s" % (DIM, RESET))
            close_own_pane()
            return
        time.sleep(0.25)


if __name__ == "__main__":
    main()
PRD_PANE_VIEWER_EOF
    [[ $? -eq 0 ]] || { rm -f "$tmp" 2>/dev/null; return 1 }
    mv -f "$tmp" "$PRD_PANE_VIEWER" 2>/dev/null || { rm -f "$tmp" 2>/dev/null; return 1 }
    return 0
}

prd_pane_enabled() { [[ "$PRD_TMUX_PANES_ON" == "true" ]] }

# Current window of the pipeline pane. The pane can be MOVED between windows
# mid-run (join-pane / move-pane, pane managers): pane ids survive moves,
# window ids do not. Resolving through the pane on every use makes agent panes
# follow the pipeline pane into whatever window it currently occupies instead
# of the window captured at startup. Force mode (--tmux-panes without a pane
# of our own) has nothing to follow and keeps the static init window.
_prd_win() {
    if [[ -n "$PRD_TMUX_PANE" ]]; then
        tmux display-message -p -t "$PRD_TMUX_PANE" '#{window_id}' 2>/dev/null
    else
        print -r -- "$PRD_TMUX_WIN"
    fi
}

# Re-base onto the pipeline pane's CURRENT window when it has moved: refresh
# the base pane count the layout/border gate uses so the "never stomp a
# hand-arranged window" rule applies to the destination window (multi-pane
# destination → skip layout management; single-pane → manage as if the run
# started there). No-op when the window hasn't changed.
_prd_sync_window() {
    local win
    win=$(_prd_win)
    [[ -n "$win" && "$win" != "$PRD_TMUX_LAST_WIN" ]] || return 0
    PRD_TMUX_BASE_PANES=$(tmux list-panes -t "$win" -F x 2>/dev/null | wc -l)
    PRD_TMUX_LAST_WIN="$win"
    return 0
}

# Capture exported variables, not the tmux server's (potentially stale) env.
# Keep values out of tmux options/commands and in our private temp directory.
_prd_status_snapshot() {
    local launcher="${PRD_PANE_STATE:h}/status" tmp entry zsh_path env_path interval=10s
    zsh_path=$(whence -p zsh) && env_path=$(whence -p env) || return 1
    tmp=$(mktemp "${launcher}.XXXXXX") || return 1
    if {
        print -r -- "#!$zsh_path -f"
        # Use zsh's builtins so the environment values never become process arguments.
        print -r -- 'for _name in ${(k)parameters[(R)*export*]}; do
    case $_name in TERM|TMUX|TMUX_PANE) ;; *) typeset +x -- "$_name" ;; esac
done'
        print -nr -- 'export --'
        while IFS= read -r -d '' entry; do
            # Keep the new terminal's metadata. Status is read-only and must
            # not be mistaken for a nested pipeline by the recursion guard.
            case "${entry%%=*}" in TERM|TMUX|TMUX_PANE|PRP_PIPELINE_RUNNING) continue ;; esac
            printf ' \\\n  %s' "${(q)entry}"
        done < <("$env_path" -0)
        print
        print -r -- "cd -- ${(q)PWD} || exit 1"
        # Live view: viddy re-runs `status` on a precise $interval tick (the
        # command costs ~0.1s). -D highlights changes AND deletions (it is
        # exclusive with -d), -s keeps only changed snapshots in its history,
        # -b rings the terminal bell on change (tmux flags the window);
        # status emits no timestamps, so an unchanged tick is an identical
        # frame. --exec runs the script path as one argv word (no sh -c, so no
        # aliases either: the `prd` alias is deliberately not used here).
        # FORCE_COLOR=1: viddy runs the command on a pipe, so tsk (chalk) would
        # drop its per-status colors; viddy itself renders them fine.
        # q / Ctrl+C / Ctrl+D quit viddy, which ends this script and closes
        # the pane. TSTP is ignored so Ctrl+Z cannot strand a suspended viddy
        # in a pane that has no shell. Without viddy, or if it fails, fall
        # back to the one-shot summary + any-key close so errors aren't lost.
        print -r -- 'trap "" TSTP'
        print -r -- "if command -v viddy >/dev/null && FORCE_COLOR=1 viddy -p -n $interval -D -s -b -x -- ${(q)PRD_SELF} status; then"
        print -r -- '    exit'
        print -r -- 'fi'
        print -r -- "${(q)PRD_SELF} status"
        print -r -- 'read -sk 1 "?Press any key to close..."'
    } > "$tmp" && chmod 700 "$tmp" && mv -f -- "$tmp" "$launcher"; then
        return 0
    fi
    rm -f -- "$tmp"
    return 1
}

_prd_status_bind() {
    local target="${PRD_TMUX_PANE:-$PRD_TMUX_WIN}" binding fallback='send-keys C-p'
    local -a flags
    target=$(tmux display-message -p -t "$target" '#{pane_id}') || return 1
    [[ "$target" == %<-> ]] || return 1
    _prd_status_snapshot || return 1
    binding=$(tmux list-keys -T root C-p 2>/dev/null)
    # The root key table is server-wide. Only dispatch to PRD for tagged
    # panes; elsewhere run any previous binding, or pass Ctrl+P through.
    if [[ "$binding" != *'#{@prd_status_split}'* ]]; then
        [[ "$binding" == *' C-p '* ]] && fallback="${binding#* C-p }"
        [[ "$binding" == 'bind-key -r '* ]] && flags=(-r)
        tmux bind-key -T root "${flags[@]}" C-p if-shell -F '#{@prd_status_split}' \
            'run-shell -C "split-window -h #{@prd_status_split}"' "$fallback" || return 1
    fi
    PRD_STATUS_TARGET="$target"
    PRD_STATUS_PREV_SPLIT=$(tmux show-options -pqv -t "$target" @prd_status_split)
    PRD_STATUS_SPLIT="-t $target ${PRD_PANE_STATE:h}/status"
    tmux set-option -p -t "$target" @prd_status_split "$PRD_STATUS_SPLIT"
}

_prd_status_cleanup() {
    if [[ -n "$PRD_STATUS_SPLIT" && $(tmux show-options -pqv -t "$PRD_STATUS_TARGET" @prd_status_split 2>/dev/null) == "$PRD_STATUS_SPLIT" ]]; then
        if [[ -n "$PRD_STATUS_PREV_SPLIT" ]]; then
            tmux set-option -p -t "$PRD_STATUS_TARGET" @prd_status_split "$PRD_STATUS_PREV_SPLIT" 2>/dev/null
        else
            tmux set-option -pu -t "$PRD_STATUS_TARGET" @prd_status_split 2>/dev/null
        fi
    fi
    [[ -n "$PRD_PANE_STATE" ]] && rm -f -- "${PRD_PANE_STATE:h}/status"
    PRD_STATUS_SPLIT=""
    return 0
}

# One-time setup. Resolves the auto flag, captures the pipeline pane and its
# window, and installs the viewer. Called immediately below; safe to fail
# (feature silently stays off).
prd_pane_init() {
    local mode="$PRD_TMUX_PANES"
    case "$mode" in
        auto|"") if [[ -n "$TMUX" && -n "$TMUX_PANE" ]] && (( $+commands[tmux] )); then
                  mode=on
              else
                  mode=off
              fi ;;
        1|true|yes|on)  mode=on ;;
        0|false|no|off) mode=off ;;
        *) mode=off ;;
    esac
    [[ "$mode" == "on" ]] || return 1
    (( $+commands[tmux] )) || return 1
    if [[ -z "$TMUX_PANE" ]]; then
        # --tmux-panes force-mode without a pane of our own: fall back to the
        # tmux server's current window if one exists, else disable.
        [[ -n "$TMUX" ]] || return 1
        PRD_TMUX_WIN=$(tmux display-message -p '#{window_id}' 2>/dev/null)
    else
        # Track the pipeline pane by its pane id: pane ids survive window
        # moves, so everything below keeps following this pane if the user
        # moves it to another window mid-run.
        PRD_TMUX_PANE="$TMUX_PANE"
        PRD_TMUX_WIN=$(tmux display-message -p -t "$PRD_TMUX_PANE" '#{window_id}' 2>/dev/null)
        PRD_TMUX_MAIN_TITLE_SAVED=$(tmux display-message -p -t "$PRD_TMUX_PANE" '#{pane_title}' 2>/dev/null)
    fi
    [[ -n "$PRD_TMUX_WIN" ]] || { PRD_TMUX_WIN=""; return 1 }
    PRD_TMUX_LAST_WIN="$PRD_TMUX_WIN"
    PRD_TMUX_BASE_PANES=$(tmux list-panes -t "$PRD_TMUX_WIN" -F x 2>/dev/null | wc -l)
    local d
    d=$(mktemp -d /tmp/prd-panes.XXXXXX 2>/dev/null) || return 1
    PRD_PANE_STATE="$d/panes"
    : > "$PRD_PANE_STATE" || return 1
    prd_pane_viewer_install || return 1
    if [[ -n "$PRD_TMUX_PANE" ]]; then
        # Title the pipeline pane (shown in the border once agent panes exist)
        tmux select-pane -t "$PRD_TMUX_PANE" -T "prd pipeline" 2>/dev/null
    fi
    PRD_TMUX_PANES_ON=true
    if ! _prd_status_bind 2>/dev/null; then
        _prd_status_cleanup
    fi
    return 0
}

# While agent panes exist: pipeline pane stays primary (main-horizontal for
# the default h split, main-vertical for v — agent panes stack below or beside
# it accordingly). Skipped when the window was multi-pane before we
# started (never stomp a hand-arranged layout).
prd_pane_relayout() {
    prd_pane_enabled || return 0
    _prd_sync_window
    (( PRD_TMUX_BASE_PANES == 1 )) || return 0
    local win n w active
    win=$(_prd_win)
    [[ -n "$win" ]] || return 0
    n=$(tmux list-panes -t "$win" -F x 2>/dev/null | wc -l)
    (( n > 1 )) || return 0
    active=$(tmux display-message -p -t "$win" '#{pane_id}' 2>/dev/null)
    # main-vertical / main-horizontal make the ACTIVE pane the main pane —
    # make it ours first
    [[ -n "$PRD_TMUX_PANE" ]] && tmux select-pane -t "$PRD_TMUX_PANE" 2>/dev/null
    if [[ "$PRD_TMUX_SPLIT" == "v" ]]; then
        w=$(tmux display-message -p -t "$win" '#{window_width}' 2>/dev/null)
        tmux select-layout -t "$win" main-vertical 2>/dev/null
        if [[ "$w" == <-> ]]; then
            tmux set-window-option -t "$win" main-pane-width $(( w * 45 / 100 )) 2>/dev/null
        fi
    else
        w=$(tmux display-message -p -t "$win" '#{window_height}' 2>/dev/null)
        tmux select-layout -t "$win" main-horizontal 2>/dev/null
        if [[ "$w" == <-> ]]; then
            tmux set-window-option -t "$win" main-pane-height $(( w * 45 / 100 )) 2>/dev/null
        fi
    fi
    # Put focus back where the user had it
    [[ -n "$active" && "$active" != "$PRD_TMUX_PANE" ]] && tmux select-pane -t "$active" 2>/dev/null
    return 0
}

prd_pane_borders_on() {
    prd_pane_enabled || return 0
    _prd_sync_window
    (( PRD_TMUX_BASE_PANES == 1 )) || return 0
    local win
    win=$(_prd_win)
    [[ -n "$win" ]] || return 0
    # Pane moved windows since borders were turned on: restore the OLD window
    # first (each window keeps its own border state), then take over the new.
    if [[ -n "$PRD_TMUX_BORDER_SAVED" && "$PRD_TMUX_BORDER_WIN" != "$win" ]]; then
        prd_pane_borders_off
    fi
    [[ -z "$PRD_TMUX_BORDER_SAVED" ]] || return 0
    local v
    v=$(tmux show-window-options -v -t "$win" pane-border-status 2>/dev/null)
    if [[ -n "$v" ]]; then
        PRD_TMUX_BORDER_SAVED="$v"
    else
        PRD_TMUX_BORDER_SAVED="unset"
    fi
    PRD_TMUX_BORDER_WIN="$win"
    tmux set-window-option -t "$win" pane-border-status top 2>/dev/null
    tmux set-window-option -t "$win" pane-border-format ' #{pane_title} ' 2>/dev/null
    PRD_TMUX_BORDER_FMT_SET=true
}

prd_pane_borders_off() {
    prd_pane_enabled || return 0
    [[ -n "$PRD_TMUX_BORDER_SAVED" ]] || return 0
    # Restore the window the borders were APPLIED to — the pipeline pane may
    # have moved to a different window since they were turned on.
    local win="${PRD_TMUX_BORDER_WIN:-$(_prd_win)}"
    [[ -n "$win" ]] || return 0
    if [[ "$PRD_TMUX_BORDER_SAVED" == "unset" ]]; then
        tmux set-window-option -u -t "$win" pane-border-status 2>/dev/null
    else
        tmux set-window-option -t "$win" pane-border-status "$PRD_TMUX_BORDER_SAVED" 2>/dev/null
    fi
    if [[ "$PRD_TMUX_BORDER_FMT_SET" == true ]]; then
        tmux set-window-option -u -t "$win" pane-border-format 2>/dev/null
        PRD_TMUX_BORDER_FMT_SET=false
    fi
    PRD_TMUX_BORDER_SAVED=""
    PRD_TMUX_BORDER_WIN=""
}

# Count of panes we still have open (from the shared state file).
_prd_pane_count() {
    [[ -n "$PRD_PANE_STATE" && -f "$PRD_PANE_STATE" ]] || { print 0; return }
    wc -l < "$PRD_PANE_STATE" | tr -d ' '
}

# Close only the panes opened by THIS shell process (its in-process
# PRD_PANE_IDS copy) — used by the background-research supervisor's TERM trap,
# which must not touch the main shell's panes.
prd_pane_close_mine() {
    local _p
    for _p in "${PRD_PANE_IDS[@]}"; do
        [[ -n "$_p" ]] && prd_pane_close "$_p"
    done
    return 0
}

# Open a viewer pane.
#   prd_pane_open <label> [session_id] [agent]
#     session_id set    → viewer follows that agent's session file
#     session_id empty  → viewer follows a fresh temp log (log mode; the runner
#                         helpers redirect agent output into $PRD_PANE_LOG)
# On success sets PRD_PANE_CUR (pane id) and PRD_PANE_LOG (log mode). All tmux
# failures degrade silently to "no pane" — the pipeline itself never breaks.
prd_pane_open() {
    PRD_PANE_CUR=""
    PRD_PANE_LOG=""
    prd_pane_enabled || return 1
    local label="$1" sid="$2" agent="$3"
    local logf="" sdir="" session_path offset
    local script="python3 ${(q)PRD_PANE_VIEWER} --label ${(q)label} --parent-pid $$"
    if [[ -z "$sid" ]]; then
        logf=$(mktemp -t prd-pane-log.XXXXXX 2>/dev/null) || return 1
        script+=" --log-file ${(q)logf}"
    elif _prd_agent_is_claude "$agent"; then
        session_path=$(_prd_claude_session_path "$sid") || return 1
        # Snapshot history before launching the agent, even if tmux starts
        # the viewer late. For a new session there is no history to skip.
        offset=$(stat -c %s -- "$session_path" 2>/dev/null) || offset=0
        script+=" --session-file ${(q)session_path} --start-offset $offset"
    else
        sdir=$(_pi_sessions_dir)
        script+=" --sessions-dir ${(q)sdir} --session-id ${(q)sid}"
    fi
    # Split beside the PIPELINE PANE, not the window captured at startup: pane
    # ids are stable across join-pane/move-pane, so the viewer follows the
    # pipeline pane into whatever window it currently occupies. Force mode (no
    # pane of our own) keeps targeting the init window. Sync first so the
    # layout/border gate reflects the destination window, pre-split.
    _prd_sync_window
    [[ -n "$PRD_STATUS_SPLIT" ]] && _prd_status_snapshot 2>/dev/null
    local pane_id target="${PRD_TMUX_PANE:-$PRD_TMUX_WIN}"
    # h (default): split along a HORIZONTAL line — panes stack top/bottom, so
    # every pane gets the full window width and viewer lines truncate at max
    # length (tmux flag: -v). v: panes side by side (tmux flag: -h).
    local split_flag=-v
    [[ "$PRD_TMUX_SPLIT" == "v" ]] && split_flag=-h
    pane_id=$(tmux split-window -t "$target" "$split_flag" -p 38 -P -F '#{pane_id}' "$script" 2>/dev/null) || {
        [[ -n "$logf" ]] && rm -f "$logf" 2>/dev/null
        return 1
    }
    [[ -n "$pane_id" ]] || { [[ -n "$logf" ]] && rm -f "$logf" 2>/dev/null; return 1; }
    tmux select-pane -t "$pane_id" -T "$label" 2>/dev/null
    [[ -n "$PRD_PANE_STATE" ]] && print -r -- "$pane_id" >> "$PRD_PANE_STATE"
    PRD_PANE_IDS+=("$pane_id")
    PRD_PANE_CUR="$pane_id"
    PRD_PANE_LOG="$logf"
    prd_pane_borders_on
    prd_pane_relayout
    [[ -n "$PRD_STATUS_SPLIT" ]] && tmux set-option -p -t "$pane_id" @prd_status_split "$PRD_STATUS_SPLIT" 2>/dev/null
    # print -P would eat a literal '%' (pane ids are %N), so escape it
    local _esc="${pane_id//\%/%%}"
    print -P "%F{magenta}[PANE]%f ${label} \u2192 live view in pane %F{yellow}${_esc}%f"
    return 0
}

# Close a pane opened by prd_pane_open (default: the most recent). Restores
# borders/title when the last one closes; relayouts when others remain.
prd_pane_close() {
    local pane_id="${1:-$PRD_PANE_CUR}"
    [[ -n "$pane_id" ]] || return 0
    # Drop from the shared state file. grep -v exits 1 when it selects zero
    # lines (i.e. we just closed the LAST tracked pane) — that is success here,
    # so the mv must NOT be gated on grep's exit status.
    if [[ -n "$PRD_PANE_STATE" && -f "$PRD_PANE_STATE" ]]; then
        grep -F -x -v "$pane_id" "$PRD_PANE_STATE" > "$PRD_PANE_STATE.tmp" 2>/dev/null
        mv -f "$PRD_PANE_STATE.tmp" "$PRD_PANE_STATE"
    fi
    PRD_PANE_IDS=("${(@)PRD_PANE_IDS:#$pane_id}")
    [[ "$pane_id" == "$PRD_PANE_CUR" ]] && PRD_PANE_CUR=""
    # Never kill the window's last pane
    local n
    n=$(tmux list-panes -t "$pane_id" -F x 2>/dev/null | wc -l)
    (( n > 1 )) && tmux kill-pane -t "$pane_id" 2>/dev/null
    if (( $(_prd_pane_count) == 0 )); then
        prd_pane_borders_off
        if [[ -n "$PRD_TMUX_PANE" && -n "$PRD_TMUX_MAIN_TITLE_SAVED" ]]; then
            tmux select-pane -t "$PRD_TMUX_PANE" -T "$PRD_TMUX_MAIN_TITLE_SAVED" 2>/dev/null
        fi
    else
        prd_pane_relayout
    fi
    return 0
}

# Close the agent panes (EXIT trap / forced shutdown). Idempotent.
prd_pane_cleanup_all() {
    _prd_status_cleanup
    [[ -n "$PRD_PANE_STATE" && -f "$PRD_PANE_STATE" ]] || return 0
    local pane_id
    while IFS= read -r pane_id; do
        [[ -n "$pane_id" ]] || continue
        local n
        n=$(tmux list-panes -t "$pane_id" -F x 2>/dev/null | wc -l)
        (( n > 1 )) && tmux kill-pane -t "$pane_id" 2>/dev/null
    done < "$PRD_PANE_STATE"
    : > "$PRD_PANE_STATE"
    prd_pane_borders_off
    if [[ -n "$PRD_TMUX_PANE" && -n "$PRD_TMUX_MAIN_TITLE_SAVED" ]]; then
        tmux select-pane -t "$PRD_TMUX_PANE" -T "$PRD_TMUX_MAIN_TITLE_SAVED" 2>/dev/null
    fi
    return 0
}

if prd_pane_init; then
    # Cover startup exits before the main commit-aware traps are installed.
    trap prd_pane_cleanup_all EXIT
    trap 'prd_pane_cleanup_all; exit 129' HUP
    if [[ "$PRD_TMUX_SPLIT" == "v" ]]; then
        print -P "%F{cyan}[PANE]%f tmux live agent panes: %F{yellow}on%f (v split — panes open beside the pipeline pane, currently window $PRD_TMUX_WIN — agent panes follow window moves; disable: --no-tmux-panes)"
    else
        print -P "%F{cyan}[PANE]%f tmux live agent panes: %F{yellow}on%f (h split — panes open stacked below the pipeline pane at full window width, currently window $PRD_TMUX_WIN — agent panes follow window moves; disable: --no-tmux-panes)"
    fi
fi

# --- Session Management Functions ---

# --- PRD Include Resolution (@path expansion) ---
#
# A PRD may be split across multiple files. An include directive is a token of
# the form
#
#     @path/to/file.md
#
# and it is recognized INLINE — anywhere on the line, not only on a line by
# itself. That matters because companion docs are most naturally listed inside
# a markdown table cell, e.g.
#
#     | @ARCHITECTURE.md | Repository layout, module map, ... |
#
# There is exactly one reason to put "@" in front of a filename in markdown —
# it marks an include — so we honor it wherever it appears. A token is expanded
# (replaced by the referenced file's contents) when BOTH hold:
#
#   1. BOUNDARY: the "@" is at the start of the line or preceded by a character
#      that is NOT a path character. This keeps "foo@bar.com" / emails and
#      mid-word "@" from being mistaken for includes.
#   2. EXISTENCE: the path resolves to an existing file. Existence is the real
#      discriminator — prose "@mentions" simply don't resolve and pass through
#      untouched, exactly as before.
#
# Includes are resolved PROJECT-ROOT-RELATIVE — i.e. relative to the directory
# of the entry PRD file, regardless of which file contains the directive — and
# expanded recursively with cycle detection (PRD_INCLUDE_MAX_DEPTH, default 10).
#
# This makes resolution IDEMPOTENT: after expansion the "@<path>" token is
# gone, so re-resolving already-resolved content yields the same bytes, which
# is what guarantees hash/snapshot consistency below.
#
# Env vars:
#   PRD_INCLUDE_MAX_DEPTH  Max include nesting (default 10)
#   PRD_INCLUDE_MARKERS    If non-empty, emit <!-- @include: path --> markers
typeset -gA _PRD_INCLUDE_STACK
typeset -g _PRD_INCLUDE_ENTRY=""

resolve_prd_content() {
    local file_path=$1
    local depth=${2:-0}
    local root=${3:-}
    local max_depth=${PRD_INCLUDE_MAX_DEPTH:-10}
    # Dynamically scoped: the file whose lines we are currently expanding.
    # Initialized from the caller's value (dynamic scope) so a nested
    # resolve_prd_content sees the file its INCLUDE TOKEN was found in; the
    # nested call shadows it with its own file after passing the cycle gate.
    local _PRD_INCLUDE_CURRENT="${_PRD_INCLUDE_CURRENT}"

    [[ ! -f "$file_path" ]] && return 0

    # Top-level entry: reset cycle stack and establish the include root.
    if (( depth == 0 )); then
        _PRD_INCLUDE_STACK=()
        _PRD_INCLUDE_ENTRY="${file_path:A}"
        [[ -z "$root" ]] && root="${file_path:A:h}"
    fi

    local abs_path="${file_path:A}"
    if (( ${+_PRD_INCLUDE_STACK[$abs_path]} )); then
        # Re-referencing the TOP-LEVEL entry file FROM THE ENTRY FILE ITSELF is
        # a no-op by necessity — a docs-index table that lists the entry doc
        # alongside its companions (e.g. spec/SPEC.md containing "@./SPEC.md").
        # Skip silently; every other repeat reference — including a companion
        # back-referencing the entry (a real A->B->A cycle) — still warns.
        [[ "$abs_path" == "$_PRD_INCLUDE_ENTRY" && "$_PRD_INCLUDE_CURRENT" == "$_PRD_INCLUDE_ENTRY" ]] && return 0
        print -u2 -P "%F{red}[PRD INCLUDE]%f Cycle detected: $file_path already in include stack. Skipping."
        return 0
    fi
    if [[ $depth -ge $max_depth ]]; then
        print -u2 -P "%F{red}[PRD INCLUDE]%f Max include depth ($max_depth) exceeded at $file_path. Skipping."
        return 0
    fi

    # Fast path: scan for ANY @<path> token. Tokens may appear on their own
    # line OR inline (inside a markdown table cell, mid-sentence, etc.) — see
    # expand_inline_includes. If there isn't a single candidate token, stream
    # the file unchanged at cat speed (keeps hashing snapshots cheap).
    if ! grep -Eq '@[A-Za-z0-9._~/-]+' "$file_path"; then
        cat "$file_path"
        return
    fi

    _PRD_INCLUDE_STACK[$abs_path]=1
    _PRD_INCLUDE_CURRENT="$abs_path"
    local line in_fence=0 bt=$'\140'
    # Fenced code blocks (``` or ~~~, up to 3 leading spaces) pass through
    # verbatim, so @<path> tokens shown inside one as documentation are never
    # treated as include directives. The delimiter line toggles the state.
    local fence_re="^[[:space:]]{0,3}(${bt}${bt}${bt}+|~~~+)"
    while IFS= read -r line || [[ -n "$line" ]]; do
        if [[ "$line" =~ $fence_re ]]; then
            print -r -- "$line"
            (( in_fence )) && in_fence=0 || in_fence=1
            continue
        fi
        if (( in_fence )); then
            print -r -- "$line"
            continue
        fi
        # Expand every resolvable @<path> token on this line (inline-aware).
        # Lines with no token — or tokens that don't resolve to a file, or that
        # are wrapped in inline code — are emitted verbatim.
        expand_inline_includes "$line" "$root" "$file_path" $(( depth + 1 ))
    done < "$file_path"
    unset "_PRD_INCLUDE_STACK[$abs_path]"
}

# Expand every inline @<path> include token on a single line.
#
# WHY INLINE: a PRD often lists companion docs as `| @ARCHITECTURE.md | desc |`
# inside a markdown table, or references them in prose. There is only one
# reason to put "@" at the start of a filename in markdown — it's an include
# marker — so we honor it wherever it appears, not just on a line by itself.
#
# A token is treated as an include when BOTH hold:
#   1. BOUNDARY: the "@" is at the start of the line or preceded by a character
#      that is NOT a path character. This protects "foo@bar.com" / emails and
#      mid-word "@" from being mistaken for includes.
#   2. EXISTENCE: the path resolves to an existing file (project-root-relative
#      unless absolute, ~/..., or $VAR). Existence is the real discriminator:
#      prose "@mentions" simply don't resolve and pass through untouched.
#
# Idempotency is preserved: after expansion the "@<path>" token is gone, so
# re-resolving produces identical bytes (nothing left to re-match).
#
# Unresolvable tokens are left literal. A token that looks like a document
# (ends in .md/.markdown/.txt/...) AND fails to resolve earns a stderr warning
# — a likely-stale include — but ordinary @mentions stay silent.
#
# Usage: expand_inline_includes <line> <root> <source_file> <depth>
expand_inline_includes() {
    local line="$1" root="$2" src="$3" depth="$4"
    local result="" tok include_path before_at pre pre_bt
    local cap_begin cap_end
    local bt=$'\140' bt_count=0
    # Match "@" + a run of path chars; capture just the path. Copy the whole-match
    # offsets into neutrally-named locals (cap_begin/cap_end) right here: zsh also
    # repopulates the RESERVED $mbegin/$mend arrays on every =~, including the
    # warning match below, which would otherwise clobber our saved offsets before
    # the line slice. The char before '@' is then checked via `==` (pattern match,
    # not =~) so $match/$MBEGIN/$MEND stay intact here too.
    while [[ "$line" =~ @([A-Za-z0-9._~/-]+) ]]; do
        tok="${match[1]}"
        cap_begin=$MBEGIN
        cap_end=$MEND
        # Everything before the '@' is kept as-is.
        pre="${line[1,cap_begin-1]}"
        result+="$pre"
        before_at=""
        (( cap_begin > 1 )) && before_at="${line[cap_begin-1,cap_begin-1]}"

        # Markdown awareness: an '@' inside an inline code span (`@token`) is
        # documentation, not a directive. We track the running backtick count of
        # the original line — the shrunken $line buffer is always a suffix of it,
        # so the per-iteration prefixes sum correctly — and an odd count means
        # this '@' sits between an opening and a closing backtick. Pure parameter
        # expansion here (no `=~`) keeps $match/$MBEGIN/$MEND intact. Fenced code
        # blocks are handled by the caller (resolve_prd_content), which emits such
        # lines verbatim.
        pre_bt="${pre//[^$bt]/}"
        bt_count=$(( bt_count + ${#pre_bt} ))

        if (( bt_count % 2 )); then
            # Inside an inline code span → keep literal, no warning.
            result+="@$tok"
        elif [[ -n "$before_at" ]] && [[ "$before_at" == [A-Za-z0-9._~/-] ]]; then
            # Boundary: preceding char is a path character → mid-token '@'
            # (email "foo@bar.com", "user@host") → keep literal. `==` with a
            # char-class pattern does pattern matching WITHOUT touching
            # $match/$MBEGIN (only `=~` sets those), so offsets stay intact.
            result+="@$tok"
        else
            include_path="$tok"
            include_path="${include_path/#\~/$HOME}"
            # Project-root-relative unless absolute or $env-style.
            if [[ "$include_path" != /* && "$include_path" != \$* ]]; then
                include_path="$root/$include_path"
            fi
            if [[ -f "$include_path" ]]; then
                [[ -n "$PRD_INCLUDE_MARKERS" ]] && result+="<!-- @include: $tok -->"
                result+="$(resolve_prd_content "$include_path" "$depth" "$root")"
                [[ -n "$PRD_INCLUDE_MARKERS" ]] && result+="<!-- @end-include: $tok -->"
            else
                # Not a file → leave the token literal.
                result+="@$tok"
                # Warn only when it really looks like an intended include.
                [[ "$tok" =~ \.(md|markdown|mdown|mkdn|txt|adoc|rst|org)$ ]] && \
                    print -u2 -P "%F{yellow}[PRD INCLUDE]%f File not found: @$tok (in $src) — left verbatim"
            fi
        fi
        # Continue scanning after this token.
        line="${line[cap_end+1,-1]}"
    done
    result+="$line"
    print -r -- "$result"
}

# Materialize the fully-resolved PRD (all @path includes expanded) to <dest>.
# Drop-in replacement for the `cp "$PRD_FILE" .../prd_snapshot.md` pattern so
# that a split PRD is flattened into one canonical document for downstream
# agents, selector extraction, and hash/delta consistency.
write_resolved_prd() {
    local dest=$1
    resolve_prd_content "$PRD_FILE" > "$dest"
    # Also refresh the per-file include manifest so a later "PRD has changed"
    # can name the exact companion doc that changed instead of just "PRD".
    write_prd_manifest "${dest:h}"
}

# Enumerate the main PRD file plus every @include it (recursively) resolves to.
# Fills the global _PRD_INCLUDES_FOUND array with absolute, order-preserving,
# deduped paths (the main PRD first). Uses the existing PRD_INCLUDE_MARKERS
# machinery so the traversal logic is not duplicated.
# Usage: collect_prd_includes  (operates on $PRD_FILE)
collect_prd_includes() {
    typeset -ga _PRD_INCLUDES_FOUND
    _PRD_INCLUDES_FOUND=()
    [[ -f "$PRD_FILE" ]] || return 0
    local root="${PRD_FILE:A:h}"
    _PRD_INCLUDES_FOUND+=("${PRD_FILE:A}")
    local resolved tok inc_path
    resolved=$(PRD_INCLUDE_MARKERS=1 resolve_prd_content "$PRD_FILE" 2>/dev/null) || resolved=""
    while IFS= read -r tok; do
        [[ -z "$tok" ]] && continue
        inc_path="$tok"
        inc_path="${inc_path/#\~/$HOME}"
        [[ "$inc_path" != /* && "$inc_path" != \$* ]] && inc_path="$root/$inc_path"
        [[ -f "$inc_path" ]] && _PRD_INCLUDES_FOUND+=("${inc_path:A}")
    done < <(print -r -- "$resolved" | sed -nE 's/.*<!-- @include: ([^ ]+) -->.*/\1/p')
    # Dedupe, preserve order.
    local -A seen=()
    local out=() p
    for p in "${_PRD_INCLUDES_FOUND[@]}"; do
        (( ${+seen[$p]} )) && continue
        seen[$p]=1; out+=("$p")
    done
    _PRD_INCLUDES_FOUND=("${out[@]}")
}

# Write a per-file hash manifest next to prd_snapshot.md so "PRD changed" can be
# attributed to the exact file. Format: "<sha256(12)> <path-relative-to-PWD>".
# Called automatically by write_resolved_prd.
# Usage: write_prd_manifest <session_dir>
write_prd_manifest() {
    local session_dir=$1
    [[ -n "$session_dir" && -d "$session_dir" ]] || return 0
    collect_prd_includes || return 0
    local manifest="$session_dir/prd_manifest.txt" p rel h
    : > "$manifest"
    for p in "${_PRD_INCLUDES_FOUND[@]}"; do
        [[ -f "$p" ]] || continue
        if [[ "$p" == "$PWD"/* ]]; then rel="${p#$PWD/}"; else rel="$p"; fi
        h=$(sha256sum "$p" 2>/dev/null | cut -c1-12)
        [[ -n "$h" ]] && print -r "$h $rel" >> "$manifest"
    done
}

# Print WHICH PRD component(s) changed since a session's baseline. Uses
# prd_manifest.txt when present (precise per-file comparison); otherwise lists
# every component and flags those edited since the snapshot was written.
# Printed to stdout for inline inclusion in the PRD_CHANGED messages.
# Usage: prd_change_report <session_dir>
prd_change_report() {
    local session_dir=$1
    local snapshot="$session_dir/prd_snapshot.md"
    local manifest="$session_dir/prd_manifest.txt"
    collect_prd_includes
    local p rel cur h
    if [[ -f "$manifest" ]]; then
        local -A baseline=()
        local line mh mrel
        while IFS=' ' read -r mh mrel; do
            [[ -n "$mrel" ]] && baseline[$mrel]=$mh
        done < "$manifest"
        local found_changed=0
        for p in "${_PRD_INCLUDES_FOUND[@]}"; do
            cur="${p#$PWD/}"; [[ "$cur" == "$p" ]] && cur="$p"
            if [[ -z "${baseline[$cur]}" ]]; then
                print -P "    %F{yellow}+%f new: $cur"; found_changed=1
            else
                h=$(sha256sum "$p" 2>/dev/null | cut -c1-12)
                if [[ "$h" != "${baseline[$cur]}" ]]; then
                    print -P "    %F{red}~%f changed: $cur"; found_changed=1
                fi
            fi
        done
        local gone
        for gone in "${(@k)baseline}"; do
            [[ -z "$gone" ]] && continue
            { [[ -f "$PWD/$gone" ]] || [[ -f "$gone" ]]; } && continue
            print -P "    %F{red}-%f removed: $gone"; found_changed=1
        done
        (( ! found_changed )) && print -P "    %F{cyan}(no component file changed — diff is elsewhere in the resolved content)%f"
        return
    fi
    # Fallback for older sessions without a manifest.
    local snap_mtime=0 f any=0
    [[ -f "$snapshot" ]] && snap_mtime=$(stat -c %Y "$snapshot" 2>/dev/null || echo 0)
    print -P "    %F{cyan}This session predates per-file manifests. The resolved PRD comprises:%f"
    for p in "${_PRD_INCLUDES_FOUND[@]}"; do
        rel="${p#$PWD/}"; [[ "$rel" == "$p" ]] && rel="$p"
        [[ "$p" == "${PRD_FILE:A}" ]] && print -r "      [main PRD]  $rel" || print -r "      [@include]  $rel"
    done
    if [[ "$snap_mtime" -gt 0 ]]; then
        print -P "    %F{cyan}Edited since this session was created (by mtime):%f"
        for p in "${_PRD_INCLUDES_FOUND[@]}"; do
            f=$(stat -c %Y "$p" 2>/dev/null || echo 0)
            if [[ "$f" -gt "$snap_mtime" ]]; then
                rel="${p#$PWD/}"; [[ "$rel" == "$p" ]] && rel="$p"
                print -r "      - $rel"; any=1
            fi
        done
        (( ! any )) && print -r "      (none by mtime — change may be a pull/checkout that reset mtimes)"
    fi
}

# Generate deterministic hash of PRD content.
# Resolves @path includes first, so a split PRD and its materialized snapshot
# hash identically (resolution is idempotent — see resolve_prd_content).
# Usage: hash_prd_content <file_path>
# Returns: First 12 chars of SHA256 hash
hash_prd_content() {
    local file_path=$1
    resolve_prd_content "$file_path" | sha256sum | cut -c1-12
}

# Schema mirror of task-processing/src/tsk.ts (BacklogSchema): the pipeline
# applies the same rules as the tool that reads the file before every item.
# Prints one line per defect (path, found, expected). Optional fields may be
# absent; unknown fields are ignored (as they are by tsk).
# Usage: tasks_schema_errors [file]   rc: 0 valid - 1 invalid - 2 unparseable
tasks_schema_errors() {
    python3 - "${1:-$TASKS_FILE}" <<'SCHEMAEOF'
import json, sys
STATUS = ("Planned", "Researching", "Ready", "Implementing", "Complete", "Failed")
errors = []
def err(path, found, expected):
    errors.append("  %s: found %s, expected %s" % (path, json.dumps(found), expected))
def is_num(x): return isinstance(x, (int, float)) and not isinstance(x, bool)
def check_string(node, path, field, required):
    if field not in node:
        if required: err(path + "." + field, "<missing>", "a string")
    elif not isinstance(node[field], str):
        err(path + "." + field, node[field], "a string")
def check(node, kind, path, children, child_kind, child_check):
    if not isinstance(node, dict):
        err(path, node, "an object"); return
    for field in ("type", "id", "title", "status"):
        if field not in node: err(path + "." + field, "<missing>", "a value")
    if "type" in node and node["type"] != kind:
        err(path + ".type", node["type"], json.dumps(kind))
    for field in ("id", "title"): check_string(node, path, field, True)
    if isinstance(node.get("id"), str) and not node["id"].strip():
        err(path + ".id", node["id"], "a non-empty id")
    if "status" in node and node["status"] not in STATUS:
        err(path + ".status", node["status"], "one of " + ", ".join(STATUS))
    check_string(node, path, "description", False)
    if children and children in node:
        kids = node[children]
        if not isinstance(kids, list):
            err(path + "." + children, kids, "an array of %s objects" % child_kind)
        else:
            for i, kid in enumerate(kids):
                child_check(kid, "%s.%s[%d]" % (path, children, i))
def subtask(node, path):
    check(node, "Subtask", path, None, None, None)
    if not isinstance(node, dict): return
    if "story_points" not in node: err(path + ".story_points", "<missing>", "a number")
    elif not is_num(node["story_points"]): err(path + ".story_points", node["story_points"], "a number")
    if "dependencies" not in node: err(path + ".dependencies", "<missing>", "an array of item ids")
    elif not isinstance(node["dependencies"], list) or not all(isinstance(d, str) for d in node["dependencies"]):
        err(path + ".dependencies", node["dependencies"], "an array of item ids")
    check_string(node, path, "context_scope", False)
    if "prd_selectors" in node and (not isinstance(node["prd_selectors"], list)
                                    or not all(isinstance(s, str) for s in node["prd_selectors"])):
        err(path + ".prd_selectors", node["prd_selectors"], "an array of selector strings")
def task(node, path): check(node, "Task", path, "subtasks", "Subtask", subtask)
def milestone(node, path): check(node, "Milestone", path, "tasks", "Task", task)
def phase(node, path): check(node, "Phase", path, "milestones", "Milestone", milestone)
try:
    with open(sys.argv[1], encoding="utf-8") as fh: data = json.load(fh)
except Exception as exc:
    print("  %s is not parseable JSON: %s" % (sys.argv[1], exc)); sys.exit(2)
if not isinstance(data, dict) or "backlog" not in data:
    err("", type(data).__name__ if data is None or not isinstance(data, (dict, list)) else ("an object without backlog" if isinstance(data, dict) else "a list"),
        "an object with a backlog array")
elif not isinstance(data["backlog"], list):
    err("backlog", data["backlog"], "an array of Phase objects")
elif not data["backlog"]:
    err("backlog", "[]", "at least one Phase")
else:
    for i, p in enumerate(data["backlog"]): phase(p, "backlog[%d]" % i)
for line in errors[:200]: print(line)
if len(errors) > 200: print("  ... and %d more" % (len(errors) - 200))
sys.exit(1 if errors else 0)
SCHEMAEOF
}

# True when <a> and <b> have the same SUBSTANCE: they differ in nothing a
# formatter or quality-gate tool may rewrite (whitespace, wrapping, list and
# emphasis style, heading style, table padding, escapes, blank lines around
# blocks...). FORMATTING IS ALWAYS OK - see prd-substance.py for the exact
# definition, shared with prd-protect.ts. Anything else (a word, a number, a
# heading level, a list item, a table cell, code content, a paragraph split) is
# substantive. Falls back to the old whitespace/table-only comparison when
# python3 or the script is unavailable (strict, as before).
# Usage: _prd_diff_is_formatting_only <a> <b>
_prd_diff_is_formatting_only() {
    [[ -r "$1" && -r "$2" ]] || return 1
    if [[ -n "${PRD_SUBSTANCE:-}" && -f "$PRD_SUBSTANCE" ]] && command -v python3 >/dev/null 2>&1; then
        python3 "$PRD_SUBSTANCE" --equal "$2" < "$1" 2>/dev/null
        local rc=$?
        (( rc != 2 )) && return $rc
    fi
    local sedprog='s/[[:space:]]+/ /g; s/ *\| */|/g; /^[[:space:]]*\|[-: |]*$/s/-{3,}/---/g; s/ $//; /^[[:space:]]*$/d'
    cmp -s <(sed -E "$sedprog" "$1") <(sed -E "$sedprog" "$2")
}

# Find all existing sessions
# Returns: Space-separated list of session directory names, sorted
get_all_sessions() {
    find "$PLAN_DIR" -maxdepth 1 -type d -name '[0-9]*_*' 2>/dev/null | \
        xargs -n1 basename 2>/dev/null | sort -n
}

# Get the latest session number
# Returns: Integer (0 if no sessions)
get_latest_session_number() {
    local latest=$(get_all_sessions | tail -1)
    if [[ -z "$latest" ]]; then
        echo 0
    else
        echo "${latest%%_*}"
    fi
}

# Get session directory by number
# Usage: get_session_dir <number>
get_session_dir() {
    local num=$1
    local padded=$(printf "%03d" $num)
    find "$PLAN_DIR" -maxdepth 1 -type d -name "${padded}_*" 2>/dev/null | head -1
}

# Check if a session is complete
# Usage: is_session_complete <session_dir>
# Returns false (1) if:
#   - tasks.json doesn't exist or has ACTIONABLE items (Planned/Researching/Ready/Implementing)
#   - bugfix sessions exist with actionable items
# NOTE: Failed items do NOT make a session incomplete - they require explicit retry
is_session_complete() {
    local session_dir=$1
    local tasks_file="$session_dir/tasks.json"
    [[ ! -f "$tasks_file" ]] && return 1

    # Check if any items in main tasks are actionable (not Complete/Failed)
    local actionable=$(jq '[.. | objects | select(.status? and (.status == "Planned" or .status == "Researching" or .status == "Ready" or .status == "Implementing"))] | length' "$tasks_file" 2>/dev/null)
    [[ "$actionable" != "0" ]] && return 1

    # Check for actionable items in bugfix sessions (inside session dir)
    if [[ -d "$session_dir/bugfix" ]]; then
        local bugfix_session
        for bugfix_session in "$session_dir/bugfix"/[0-9]*_*(N); do
            [[ ! -d "$bugfix_session" ]] && continue
            # Check tasks.json in bugfix session
            if [[ -f "$bugfix_session/tasks.json" ]]; then
                actionable=$(jq '[.. | objects | select(.status? and (.status == "Planned" or .status == "Researching" or .status == "Ready" or .status == "Implementing"))] | length' "$bugfix_session/tasks.json" 2>/dev/null)
                [[ "$actionable" != "0" ]] && return 1
            fi
        done
    fi

    return 0
}

# Check if a bugfix session still needs its task breakdown generated: it has a
# bug report ($BUG_RESULTS_FILE, normally TEST_RESULTS.md) but tasks.json is
# missing/empty/corrupt - i.e. the recursive bug-fix run was interrupted between
# committing the report and finishing the breakdown. Returns true (0) when the
# breakdown still needs to (re)run. ($BUG_RESULTS_FILE is resolved at call time.)
# Usage: bugfix_needs_breakdown <bugfix_session_dir>
bugfix_needs_breakdown() {
    local session_dir=$1
    local report="$session_dir/$BUG_RESULTS_FILE"
    local tasks="$session_dir/tasks.json"
    [[ ! -f "$report" ]] && return 1
    [[ ! -f "$tasks" || ! -s "$tasks" ]] && return 0
    ! jq empty "$tasks" 2>/dev/null && return 0
    return 1
}

# Get hash from session's PRD snapshot
# Usage: get_session_hash <session_dir>
# Hashes the prd_snapshot.md file directly - the authoritative source of truth
get_session_hash() {
    local session_dir=$1
    local snapshot="$session_dir/prd_snapshot.md"

    if [[ -f "$snapshot" ]]; then
        hash_prd_content "$snapshot"
    else
        # No snapshot = no hash to compare
        echo ""
    fi
}

# Create new session directory
# Usage: create_session <number> <hash>
# Returns: Path to new session directory
create_session() {
    local num=$1
    local hash=$2
    local padded=$(printf "%03d" $num)
    local session_dir="$PLAN_DIR/${padded}_${hash}"

    # Guard: In bug fix mode (SKIP_BUG_FINDING=true), we should NOT be creating
    # sessions in the main plan/ directory - only in the bugfix subdirectory
    # Check if PLAN_DIR is the root plan directory (not a bugfix subdirectory)
    local plan_basename=$(basename "$PLAN_DIR")
    if [[ "$SKIP_BUG_FINDING" == "true" && "$plan_basename" == "plan" ]]; then
        print -P "%F{red}[ERROR]%f Attempted to create session in main plan/ during bug fix mode!"
        print -P "%F{red}[ERROR]%f This is a bug in the pipeline. PLAN_DIR should be the bugfix session."
        print -P "%F{yellow}[DEBUG]%f PLAN_DIR=$PLAN_DIR, SESSION_DIR=$SESSION_DIR, SKIP_BUG_FINDING=$SKIP_BUG_FINDING"
        exit 1
    fi

    # Additional guard: session_dir should contain "bugfix" if in bug fix mode
    if [[ "$SKIP_BUG_FINDING" == "true" && "$session_dir" != *"bugfix"* ]]; then
        print -P "%F{red}[ERROR]%f Bug fix session path doesn't contain 'bugfix': $session_dir"
        print -P "%F{yellow}[DEBUG]%f PLAN_DIR=$PLAN_DIR, SKIP_BUG_FINDING=$SKIP_BUG_FINDING"
        exit 1
    fi

    # Materialize PLAN_DIR itself first so the session path is always nested
    # under it (e.g. ./plan/001_<hash>) and never collapses to a filesystem-root
    # path if PLAN_DIR/SESSION_DIR were somehow empty upstream.
    mkdir -p "$PLAN_DIR"
    mkdir -p "$session_dir/architecture"
    echo "$session_dir"
}

# Determine current session state
# Sets: SESSION_STATE, CURRENT_SESSION_DIR, CURRENT_SESSION_NUM
determine_session_state() {
    local current_hash=$(hash_prd_content "$PRD_FILE")
    local latest_num=$(get_latest_session_number)

    if [[ $latest_num -eq 0 ]]; then
        SESSION_STATE="NO_SESSIONS"
        CURRENT_SESSION_DIR=""
        CURRENT_SESSION_NUM=0
        return
    fi

    local latest_dir=$(get_session_dir $latest_num)
    local latest_hash=$(get_session_hash "$latest_dir")

    CURRENT_SESSION_DIR="$latest_dir"
    CURRENT_SESSION_NUM=$latest_num

    PRD_FORMAT_REFRESH=""
    if [[ "$current_hash" == "$latest_hash" ]]; then
        if is_session_complete "$latest_dir"; then
            SESSION_STATE="CURRENT_MATCH_COMPLETE"
        else
            SESSION_STATE="CURRENT_MATCH_INCOMPLETE"
        fi
    elif [[ -f "$latest_dir/prd_snapshot.md" ]] && _prd_diff_is_formatting_only "$latest_dir/prd_snapshot.md" <(resolve_prd_content "$PRD_FILE"); then
        # Same substance, different bytes: the PRD was REFORMATTED (formatter /
        # quality gate / pipeline pass). Formatting is always OK - not a PRD
        # change, no new session, no breakdown; the caller refreshes the snapshot.
        print -P "%F{cyan}[SESSION]%f The PRD differs from the snapshot in formatting only (formatter / quality-gate pass) - same spec, same session."
        PRD_FORMAT_REFRESH=1
        if is_session_complete "$latest_dir"; then
            SESSION_STATE="CURRENT_MATCH_COMPLETE"
        else
            SESSION_STATE="CURRENT_MATCH_INCOMPLETE"
        fi
    else
        if is_session_complete "$latest_dir"; then
            SESSION_STATE="PRD_CHANGED_SESSION_COMPLETE"
        else
            SESSION_STATE="PRD_CHANGED_SESSION_INCOMPLETE"
        fi
    fi
}

# Bug finding configuration
BUG_RESULTS_FILE="${BUG_RESULTS_FILE:-TEST_RESULTS.md}"
BUGFIX_SCOPE="${BUGFIX_SCOPE:-subtask}"
SKIP_BUG_FINDING="${SKIP_BUG_FINDING:-false}"

# Validation can legitimately run ~2-3 h (full test suites, deep analysis), so
# it gets its own watchdog budget - overriding PI_AGENT_TIMEOUT for the
# validation call only. Check gates alone vary from 3-5 min (24-thread
# desktop) to 15+ min (laptop), and validation runs many of them plus E2E
# scenarios; a false watchdog kill here aborts the whole run at the very end,
# so the default errs roomy. Bump via the env var if a run needs even longer.
VALIDATION_TIMEOUT="${VALIDATION_TIMEOUT:-10800}"

# The validation-driven fixer re-runs lint/typecheck/the full test suite and
# rebuilds while iterating on EVERY reported issue — strictly more work than
# inspecting, so it gets a bigger watchdog budget than validation itself. (Some
# projects' unit suites alone take 5+ minutes per run; a fixer looping over 250+
# failures needs the headroom.) Default 4h; bump via the env var for heavy runs.
FIX_TIMEOUT="${FIX_TIMEOUT:-14400}"

# --- Check-in (verify re-prompt) patience -----------------------------------
# When an implementation run changes files but emits no final {"result": ...}
# verdict, the orchestrator CHECKS IN: it re-prompts the same agent session to
# run the item's checks and report. While a check runs (3-5 min fast box,
# 15+ min laptop) the agent physically cannot print anything, so the check-in
# is deliberately patient:
#   VERIFY_ATTEMPTS  total re-prompts before an item is marked "unconfirmed"
#                    (hang-monitor restarts come on top, bounded by
#                    HANG_RESTART_MAX as for the main implementation run).
#   VERIFY_GRACE     seconds to keep polling for a late verdict after a
#                    re-prompt ends - across the stdout capture, the agent's
#                    session file and the progress-marker log (<item>/
#                    supervisor/verify-progress.log). Marker/session movement
#                    resets the clock: only TOTAL silence for this long ends
#                    an attempt. Hard-capped at 5x per attempt so an orphaned
#                    marker-writer cannot spin the wait forever.
VERIFY_GRACE="${VERIFY_GRACE:-180}"
VERIFY_ATTEMPTS="${VERIFY_ATTEMPTS:-3}"

# Issue retry configuration
# When an agent returns "result": "issue", we retry with feedback up to this many times
ISSUE_RETRY_MAX="${ISSUE_RETRY_MAX:-3}"

# Commit (stagecoach) retry configuration. stagecoach emits exit 124 on its OWN
# generation timeout (transient LLM-API slowness on a one-shot commit-message
# call) — the OPPOSITE of the agent-subprocess-hang case, so it SHOULD be retried.
# See run_commit_with_retry. COMMIT_RETRY_DELAY is the first backoff (seconds);
# it doubles per attempt, capped at 120s.
COMMIT_RETRY_MAX="${COMMIT_RETRY_MAX:-5}"
COMMIT_RETRY_DELAY="${COMMIT_RETRY_DELAY:-10}"

# Hook-rejection fix rounds. stagecoach exit 3 (Rescue) with a verbose cause
# line naming a failing repo hook (pre-commit / commit-msg / ...) is NOT a
# stagecoach or LLM problem and NOT transient: the repo's own quality gate
# (lint-staged/eslint/prettier/tests) rejected the staged work, and the same
# findings fail every blind retry. The deterministic commit IS this pipeline's
# per-item validation, so a hook rejection routes straight back to the
# implementation agent: run_commit_with_retry re-invokes it (resuming the
# item's prd-impl-<dirname> session) with the hook's output verbatim, re-stages
# the commit's paths, and retries. COMMIT_HOOK_FIX_MAX bounds the rounds; on
# exhaustion the normal path (fallback commit + failure supervisor) takes
# over. COMMIT_FIX_TIMEOUT is the watchdog for one fix run.
COMMIT_HOOK_FIX_MAX="${COMMIT_HOOK_FIX_MAX:-3}"
COMMIT_FIX_TIMEOUT="${COMMIT_FIX_TIMEOUT:-3600}"

# In-flight background-commit tracking. smart_commit stages everything
# synchronously, then launches stagecoach (via run_commit_with_retry) in the
# BACKGROUND so the pipeline can proceed to the next item's research/implementation
# while the commit message is generated. stagecoach snapshots the index the
# instant it starts (deterministic, no LLM round-trip), so by the time the next
# smart_commit runs the snapshot is long since captured — there is no risk of a
# later `git add -A` being swept into an earlier commit. COMMIT_BG_PID is the
# background subshell running the retry loop; COMMIT_BG_LOG captures its output.
# await_inflight_commit serializes successive commits (never two stagecoaches
# racing on the repo) and drains the worker on normal exit.
COMMIT_BG_PID=""
COMMIT_BG_LOG=""
# Result of the last await_inflight_commit, for the commit-before-dispatch
# guard (_item_baseline_capture): none (nothing was in flight) | landed (HEAD
# advanced) | skipped (process ended, nothing staged) | failed (process ended,
# its work STILL STAGED). A timeout stops the run rather than dispatching.
COMMIT_BG_OUTCOME="none"
# Hook-failure routing state, set inside the background commit subshell by
# run_commit_with_retry and read by supervise_commit_failure when the budget
# is exhausted. COMMIT_HOOK_LAST is the verbose cause line of the most recent
# hook rejection; the other two describe the fix rounds for the supervisor's
# failure note. The parent shell never sets these (subshell-local writes), but
# nested commit subshells inherit them, so run_commit_with_retry clears them
# at the top of each commit sequence.
COMMIT_HOOK_LAST=""
COMMIT_HOOK_FIX_STATE=""
COMMIT_HOOK_FIX_SESSION=""

# --- PRD Selector Functions (mdsel integration) ---

# Check if mdsel is available (either as command or via node)
mdsel_available() {
    if command -v mdsel &>/dev/null; then
        return 0
    elif [[ -f "$HOME/projects/mdsel/dist/cli/index.js" ]]; then
        return 0
    else
        return 1
    fi
}

# Generate PRD index using mdsel over the RESOLVED PRD (all @path includes
# expanded), so selectors reference the merged document downstream agents see.
# Returns the index of selectors, or empty if mdsel unavailable / PRD empty.
generate_prd_index() {
    local prd_file=$1
    [[ ! -f "$prd_file" ]] && return 0
    # mdsel reads from a file; materialize the resolved (includes-expanded)
    # PRD to a temp file so selectors reference the merged document.
    local tmp=$(mktemp -t prd_resolved.XXXXXX.md)
    resolve_prd_content "$prd_file" > "$tmp"
    if [[ -s "$tmp" ]]; then
        if command -v mdsel &>/dev/null; then
            mdsel "$tmp" 2>/dev/null
        elif [[ -f "$HOME/projects/mdsel/dist/cli/index.js" ]]; then
            node "$HOME/projects/mdsel/dist/cli/index.js" "$tmp" 2>/dev/null
        fi
    fi
    rm -f "$tmp"
}

# Extract PRD sections using mdsel selectors
# Usage: extract_prd_sections <prd_file> <selectors_json>
# selectors_json is a JSON array like ["h2.1", "h3.0"]
# Returns empty if mdsel unavailable (caller should fall back to full PRD)
extract_prd_sections() {
    local prd_file=$1
    local selectors_json=$2
    # Parse JSON array into a zsh array. MUST use an array, not a space-
    # separated string: zsh does NOT word-split unquoted $var by default
    # (unlike bash), so `mdsel $selectors file` would pass all selectors as
    # ONE argument and mdsel would reject it as an invalid selector.
    local -a selectors=(${(f)"$(echo "$selectors_json" | jq -r '.[]' 2>/dev/null)"})
    [[ ${#selectors[@]} -eq 0 ]] && return 0

    if command -v mdsel &>/dev/null; then
        mdsel "${selectors[@]}" "$prd_file" 2>/dev/null
    elif [[ -f "$HOME/projects/mdsel/dist/cli/index.js" ]]; then
        node "$HOME/projects/mdsel/dist/cli/index.js" "${selectors[@]}" "$prd_file" 2>/dev/null
    else
        # mdsel not available - return empty (caller will fall back)
        return 0
    fi
}

# Get PRD selectors for a work item from tasks.json
# Usage: get_item_prd_selectors <phase_num> <milestone_num> <task_num> <subtask_num>
# Returns JSON array like ["h2.1", "h3.0"] or "[]" if not found
get_item_prd_selectors() {
    local phase_num=$1
    local milestone_num=$2
    local task_num=$3
    local subtask_num=$4
    local phase_idx=$(find_phase_idx $phase_num 2>/dev/null)
    [[ -z "$phase_idx" || $phase_idx -lt 0 ]] && echo "[]" && return
    local ms_idx=$((milestone_num - 1))
    local task_idx=$((task_num - 1))
    local subtask_idx=$((subtask_num - 1))

    local selectors=""
    case $SCOPE in
        phase)
            selectors=$(jq -c ".backlog[$phase_idx].prd_selectors // []" "$TASKS_FILE" 2>/dev/null)
            ;;
        milestone)
            selectors=$(jq -c ".backlog[$phase_idx].milestones[$ms_idx].prd_selectors // []" "$TASKS_FILE" 2>/dev/null)
            ;;
        task)
            selectors=$(jq -c ".backlog[$phase_idx].milestones[$ms_idx].tasks[$task_idx].prd_selectors // []" "$TASKS_FILE" 2>/dev/null)
            ;;
        subtask)
            selectors=$(jq -c ".backlog[$phase_idx].milestones[$ms_idx].tasks[$task_idx].subtasks[$subtask_idx].prd_selectors // []" "$TASKS_FILE" 2>/dev/null)
            ;;
    esac
    echo "${selectors:-[]}"
}

# --- Staged PRD Change Detection ---
# Check if PRD.md has staged changes and classify them before proceeding
check_staged_prd_changes() {
    # Only check if we're in a git repo and PRD exists. (rev-parse, not `-d .git`:
    # in a git worktree .git is a FILE, so `-d` is false and this guard silently
    # disabled PRD-change classification in every worktree.)
    git rev-parse --git-dir &>/dev/null || return 0
    [[ ! -f "$PRD_FILE" ]] && return 0

    # Check whether the PRD (or standalone plan) file — OR any protected
    # companion doc — is in the staging area. The resolved PRD = main +
    # @includes, so a staged companion edit is exactly as consequential as a
    # staged PRD edit and gets the same classification treatment.
    local -a staged_prd_files=()
    local _staged _prot_rel
    while IFS= read -r _staged; do
        [[ -z "$_staged" ]] && continue
        [[ "$_staged" == "$PRD_FILE" ]] && { staged_prd_files+=("$_staged"); continue; }
        if (( ${+PRD_PROTECTED_FILES} )); then
            for _prot_rel in "${PRD_PROTECTED_FILES[@]}"; do
                [[ -z "$_prot_rel" ]] && continue
                [[ "$_staged" == "${_prot_rel#$PWD/}" ]] && { staged_prd_files+=("$_staged"); break; }
            done
        fi
    done < <(git diff --cached --name-only 2>/dev/null)
    if (( ${#staged_prd_files[@]} == 0 )); then
        return 0  # No PRD component staged, nothing to do
    fi

    print -P "%F{yellow}[PRD CHECK]%f Detected staged changes to PRD component(s): ${staged_prd_files[*]}"

    # Get the combined diff for analysis
    local PRD_DIFF=$(git diff --cached -- "${staged_prd_files[@]}")

    if [[ -z "$PRD_DIFF" ]]; then
        return 0  # No actual diff content
    fi

    print -P "%F{cyan}[PRD CHECK]%f Analyzing changes..."

    # FORMATTING IS ALWAYS OK: when every staged PRD component differs from HEAD in
    # formatting only (formatter / quality gate / pipeline pass), decide here -
    # deterministically, no classifier call - and treat it as COSMETIC.
    local _fmt_only=true _sf
    for _sf in "${staged_prd_files[@]}"; do
        if ! git cat-file -e "HEAD:$_sf" 2>/dev/null || ! _prd_diff_is_formatting_only <(git show "HEAD:$_sf") <(git show ":$_sf"); then
            _fmt_only=false
            break
        fi
    done
    if [[ "$_fmt_only" == true ]]; then
        print -P "%F{cyan}[PRD CHECK]%f Staged PRD changes are formatting-only (same substance)."
    fi
    if [[ "$_fmt_only" != true ]]; then
    local CLASSIFY_PROMPT="Analyze this git diff of a Product Requirements Document (PRD.md).

DIFF:
$PRD_DIFF

CLASSIFICATION RULES:
- COSMETIC: Only whitespace, formatting, markdown table alignment, blank lines, typo fixes, or rewording that doesn't change requirements
- SUBSTANTIVE: Any change to actual requirements, features, constraints, scope, acceptance criteria, or technical specifications

Output ONLY one word: COSMETIC or SUBSTANTIVE"

    local RESULT=""
    local CLEAN_RESULT=""
    local classify_attempt=0
    local classify_max=4
    local user_prompt="$CLASSIFY_PROMPT"

    # Retry loop: handles BOTH invalid responses AND transient failures (empty
    # output, connection errors, z.ai hiccups). Previously a single empty reply
    # silently fell through to "Could not classify" and proceeded unprotected.
    while [[ $classify_attempt -lt $classify_max ]]; do
        ((classify_attempt++))
        RESULT=$($CLASSIFIER_AGENT --system-prompt "You are a binary classifier for PRD changes. Output only COSMETIC or SUBSTANTIVE." "$user_prompt" < /dev/null 2>/dev/null)
        CLEAN_RESULT=$(echo "$RESULT" | tr -d '[:space:]')

        if [[ "$CLEAN_RESULT" == "COSMETIC" || "$CLEAN_RESULT" == "SUBSTANTIVE" ]]; then
            break  # Valid response
        fi

        # Distinguish transient failure (empty/error) from a real-but-invalid model reply
        if [[ -z "$RESULT" ]] || echo "$RESULT" | grep -qE '(Connection error|API Error|API error|API request failed|fetch failed|network error|timeout|timed out|ETIMEDOUT|ECONNREFUSED|ECONNRESET|EAI_AGAIN|socket hang up|stream error|overloaded|rate limit|429|503|502|service unavailable|aborted|disposed)'; then
            print -P "%F{yellow}[RETRY]%f Classifier transient failure (attempt $classify_attempt/$classify_max). Retrying in 3s..."
            sleep 3
        else
            print -P "%F{yellow}[RETRY]%f Invalid response: '$RESULT'. Retrying..."
            user_prompt="ERROR: You replied with '$RESULT'. Output exactly one word: COSMETIC or SUBSTANTIVE."
            sleep 1
        fi
    done

    else
        CLEAN_RESULT=COSMETIC
    fi
    print -P "%F{cyan}[PRD CHECK]%f Classification: $CLEAN_RESULT"

    if [[ "$CLEAN_RESULT" == "SUBSTANTIVE" ]]; then
        print -P "%F{red}[PRD CHECK]%f Substantive PRD changes detected!"
        print -P "%F{yellow}[PRD CHECK]%f Removing PRD component(s) from staging area: ${staged_prd_files[*]}"
        print -P "%F{yellow}[PRD CHECK]%f To apply PRD changes, commit other files first, then run the pipeline to handle PRD changes properly."
        git reset HEAD -- "${staged_prd_files[@]}" >/dev/null 2>&1
        print -P "%F{green}[PRD CHECK]%f PRD component(s) unstaged. Other staged files remain."
    elif [[ "$CLEAN_RESULT" == "COSMETIC" ]]; then
        print -P "%F{green}[PRD CHECK]%f Cosmetic changes only. Updating snapshot..."
        # Find current session and update its snapshot
        local latest_num=$(get_latest_session_number)
        if [[ $latest_num -gt 0 ]]; then
            local latest_dir=$(get_session_dir $latest_num)
            if [[ -d "$latest_dir" ]]; then
                write_resolved_prd "$latest_dir/prd_snapshot.md"
                print -P "%F{green}[PRD CHECK]%f Snapshot updated in $(basename "$latest_dir")"
            fi
        fi
    else
        print -P "%F{yellow}[PRD CHECK]%f Could not classify changes. Proceeding without action."
    fi
}

# --- Protected PRD components (spec files are human-owned) ---
#
# The resolved PRD = the main PRD + every @include companion doc. ALL of those
# files are human-owned and read-only for agents: the pipeline hashes the
# resolved PRD, so an agent editing spec/ARCHITECTURE.md mid-run is exactly as
# disruptive as one editing PRD.md (the next `prd` start wedges behind the
# "PRD has changed" prompt). Three enforcement layers now back the prompts:
#   1. prd-protect.ts (pi extension, ~/.pi/agent/extensions/) — never vetoes:
#      write/edit on these paths is redirected to the session's
#      spec_proposals/ mirror (the agent keeps its work as a reviewable
#      proposal), and bash mutations of them are reverted per tool call with
#      the attempted content preserved the same way — plus a corrective note
#      appended to the tool result so the agent's mental model fixes itself
#      instantly (no phantom "edit landed" premise). No intent guessing, no
#      command screening, nothing blocked. Activated by the PRD_PROTECTED /
#      PRD_PROPOSED env vars exported below, so only pipeline-spawned agents
#      are fenced; interactive `pi` sessions never set them and are unaffected.
#   2. prd_protect_snapshot/enforce (defined near restore_critical_files) —
#      deterministic backstop around every agent invocation: any edit that
#      slipped through is reverted and stashed to $SESSION_DIR/spec_violations/.
#   3. Prompt injection: PRD_PROTECTED_PROMPT_TXT names the actual files in
#      every FORBIDDEN OPERATIONS section.
compute_prd_protection() {
    # Bug-fix recursion: the child's PRD is the bug report; the REAL spec set
    # was exported by the parent run and inherited via env. Keep the parent's.
    [[ "$SKIP_BUG_FINDING" == "true" ]] && return 0
    collect_prd_includes
    typeset -ga PRD_PROTECTED_FILES
    PRD_PROTECTED_FILES=("${_PRD_INCLUDES_FOUND[@]}")
    if (( ${#PRD_PROTECTED_FILES[@]} )); then
        export PRD_PROTECTED="${(F)PRD_PROTECTED_FILES}"
    fi
    # Prompt-facing bullet list of the protected set, injected into every
    # FORBIDDEN OPERATIONS section below so the rule names the actual files.
    PRD_PROTECTED_PROMPT_TXT=""
    local _p _rel
    for _p in "${PRD_PROTECTED_FILES[@]}"; do
        [[ -f "$_p" ]] || continue
        _rel="${_p#$PWD/}"; [[ "$_rel" == "$_p" ]] && _rel="$_p"
        PRD_PROTECTED_PROMPT_TXT+="  - \`$_rel\` — PRD component (its SUBSTANCE is read-only, owned by humans; part of the resolved PRD)"$'\n'
    done
    [[ -z "$PRD_PROTECTED_PROMPT_TXT" ]] && \
        PRD_PROTECTED_PROMPT_TXT="  - \`$PRD_FILE\` — the PRD / plan document (its SUBSTANCE is read-only, owned by humans)"
    # The one thing that is always allowed - and ENCOURAGED: formatting. A
    # formatter / quality-gate pass over the spec changes no substance; agents
    # must run it when a check asks, never fight it or route around it.
    PRD_PROTECTED_PROMPT_TXT+=$'\n'"  FORMATTING IS ALWAYS OK AND ENCOURAGED: reformatting these files with the project's quality-gate tools (prettier, markdownlint --fix, editorconfig, the pre-commit hook, a pipeline pass) changes no substance and is welcome. When a check, hook or gate asks for a format, run it - do not work around it, do not revert it. Only the SUBSTANCE (words, numbers, requirements, structure, code, links) is human-owned; for that, report the needed change in your result."
    export PRD_SUBSTANCE
}

compute_prd_protection

# Run the staged PRD check
check_staged_prd_changes

_stop_for_uncommitted_completion() {
    print -P "%F{yellow}[RECOVERY]%f Complete on disk but not in HEAD: $1. Stopping without committing."
    print -r -- 'Review git status, git diff, and git diff --cached. Commit only the verified item work and its task status, or reset the item to Planned to retry, then rerun.'
    exit 1
}

_check_uncommitted_completions() {
    local tasks_file=${1:-$TASKS_FILE} head_json pending
    head_json=$(git show "HEAD:$tasks_file" 2>/dev/null) || head_json='null'
    pending=$(jq -r --argjson head "$head_json" '
        def done: .status == "Complete" or .status == "Completed";
        ($head | [.. | objects | select(.id? and done) | .id]) as $committed
        | [.. | objects | select(.id? and done) | .id
           | select(. as $id | $committed | index($id) | not)] | unique | join(", ")
    ' "$tasks_file") || return 1
    [[ -z "$pending" ]] || _stop_for_uncommitted_completion "$pending"
}

# --- Session State Resolution ---
# Must happen before bug hunt auto-detect so paths are correct

# --adopt-prd declares an existing PRD the source of truth for an
# already-implemented codebase, so it REQUIRES that PRD to exist. Without this
# check, a missing PRD_FILE skips session resolution entirely, leaves
# SESSION_DIR empty, and the breakdown phase then writes to filesystem-root
# paths like "/architecture" and "/prd_snapshot.md".
if [[ "$ADOPT_PRD" == "true" && ! -f "$PRD_FILE" ]]; then
    print -P "%F{red}[ERROR]%f --adopt-prd requires a PRD at '$PRD_FILE', but it was not found."
    print -P "%F{cyan}[ADOPT]%f Synthesize a PRD describing the existing codebase first, then re-run"
    print -P "%F{cyan}[ADOPT]%f 'prd --adopt-prd' from the directory containing $PRD_FILE."
    exit 1
fi

# --- Standalone-plan auto-resume ---
# This project has no PRD file, but its latest session was created from a
# standalone plan (--plan). Re-enter standalone-plan mode with the recorded
# plan file so a bare `prd` resume works exactly like a PRD project's bare
# run. An explicit --plan/PLAN_FILE (already applied above) or an existing
# PRD file wins; bugfix-mode children manage PRD_FILE themselves.
if [[ "$STANDALONE_PLAN" != "true" && ! -f "$PRD_FILE" && "$SKIP_BUG_FINDING" != "true" ]]; then
    _PM_NUM=$(get_latest_session_number 2>/dev/null)
    if [[ "${_PM_NUM:-0}" -gt 0 ]]; then
        _PM_DIR=$(get_session_dir "$_PM_NUM")
        if [[ -n "$_PM_DIR" && -f "$_PM_DIR/.standalone_plan" ]]; then
            _PM_PLAN=$(head -1 "$_PM_DIR/.standalone_plan" 2>/dev/null)
            # Marker records the path as given at session creation (usually
            # PWD-relative); fall back to $PWD-qualified if cwd changed.
            if [[ -n "$_PM_PLAN" && ! -f "$_PM_PLAN" && -f "$PWD/$_PM_PLAN" ]]; then
                _PM_PLAN="$PWD/$_PM_PLAN"
            fi
            if [[ -n "$_PM_PLAN" && -f "$_PM_PLAN" ]]; then
                PRD_FILE="$_PM_PLAN"
                STANDALONE_PLAN=true
                compute_prd_protection
                print -P "%F{magenta}[PLAN]%f No PRD file found; latest session is a standalone-plan session."
                print -P "%F{magenta}[PLAN]%f Resuming standalone-plan mode with: $_PM_PLAN"
            fi
        fi
    fi
fi

# Initialize session variables
SESSION_STATE=""
CURRENT_SESSION_DIR=""
CURRENT_SESSION_NUM=0
PREV_SESSION_DIR=""
INTEGRATE_CHANGES=false
QUEUE_DELTA=false
CREATE_DELTA=false
SKIP_EXECUTION_LOOP=false
ADOPT_BASELINE=false  # Set when --adopt-prd creates a baseline for an already-implemented codebase

# Bug fix mode: PLAN_DIR is already the session, use it directly
# This happens during recursive calls for bug fixes
if [[ "$SKIP_BUG_FINDING" == "true" && -d "$PLAN_DIR" ]]; then
    print -P "%F{magenta}[BUGFIX MODE]%f SKIP_BUG_FINDING=true, using PLAN_DIR as session"
    print -P "%F{cyan}[DEBUG]%f PLAN_DIR=$PLAN_DIR"
    SESSION_DIR="$PLAN_DIR"
    TASKS_FILE="$SESSION_DIR/tasks.json"
    # Copy PRD to session as prd_snapshot if not already there
    if [[ -f "$PRD_FILE" && ! -f "$SESSION_DIR/prd_snapshot.md" ]]; then
        write_resolved_prd "$SESSION_DIR/prd_snapshot.md"
    fi
    print -P "%F{cyan}[BUGFIX]%f Using session: $(basename "$SESSION_DIR")"

# Only resolve sessions if PRD exists (skip for --bug-hunt without PRD)
elif [[ -f "$PRD_FILE" ]]; then
    # Handle manual session selection first
    if [[ -n "$TARGET_SESSION" ]]; then
        TARGET_DIR=$(get_session_dir "$TARGET_SESSION")
        if [[ -z "$TARGET_DIR" || ! -d "$TARGET_DIR" ]]; then
            print -P "%F{red}[ERROR]%f Session $TARGET_SESSION not found."
            print -P "%F{cyan}[INFO]%f Available sessions:"
            get_all_sessions | while read -r sess; do
                [[ -n "$sess" ]] && print "  - $sess"
            done
            exit 1
        fi
        CURRENT_SESSION_DIR="$TARGET_DIR"
        CURRENT_SESSION_NUM="$TARGET_SESSION"
        SESSION_STATE="MANUAL_SELECTION"
        print -P "%F{cyan}[SESSION]%f Manually selected session: $(basename "$CURRENT_SESSION_DIR")"
    else
        determine_session_state
    fi
    # Check before snapshot refresh or re-breakdown can consume the old index.
    if [[ "$DRY_RECONCILE" != true && -f "$CURRENT_SESSION_DIR/tasks.json" ]] &&
        jq empty "$CURRENT_SESSION_DIR/tasks.json" 2>/dev/null; then
        _check_uncommitted_completions "$CURRENT_SESSION_DIR/tasks.json" || exit 1
    fi
    if [[ -n "${PRD_FORMAT_REFRESH:-}" && -n "$CURRENT_SESSION_DIR" ]]; then
        # Realign the baseline to the reformatted PRD (pathspec-scoped: never
        # sweeps whatever else may be staged) so the next run is a plain match.
        write_resolved_prd "$CURRENT_SESSION_DIR/prd_snapshot.md"
        git add "$CURRENT_SESSION_DIR/prd_snapshot.md" "$CURRENT_SESSION_DIR/prd_manifest.txt" 2>/dev/null
        git commit -q -m "Refresh prd_snapshot (formatting-only PRD change; same substance)" -- "$CURRENT_SESSION_DIR/prd_snapshot.md" "$CURRENT_SESSION_DIR/prd_manifest.txt" &>/dev/null || true
        print -P "%F{green}[SESSION]%f Snapshot refreshed to the reformatted PRD."
    fi

    # Auto-resume an interrupted bugfix breakdown BEFORE the session-state
    # prompts below. If the latest bugfix session has a bug report but its
    # tasks.json was never generated (the recursive bug-fix run was killed
    # mid-breakdown), re-enter the pipeline as a bug-fix run - the SAME path the
    # bug hunt stage uses when it first finds bugs (PLAN_DIR = bugfix session,
    # PRD_FILE = bug report, SKIP_BUG_FINDING=true). The child's PHASE 0 then
    # generates the missing tasks.json from the report. Running this BEFORE the
    # "Start bug hunt?" prompts is what makes resume fully automatic for a plain
    # `prd` or `prd --bug-hunt`. SKIP_BUG_FINDING=true in the child skips this
    # check (and its bug hunt stage), so there is no re-entry loop. Skipped in
    # --validate mode (explicit validation request) and --skip-bug-finding
    # (already inside a bug-fix run / direct session mode).
    if [[ "$SKIP_BUG_FINDING" == "false" && "$ONLY_VALIDATE" == "false" && -n "$CURRENT_SESSION_DIR" && -d "$CURRENT_SESSION_DIR/bugfix" ]]; then
        _BFX_BREAKDOWN_SESSION=$(find "$CURRENT_SESSION_DIR/bugfix" -maxdepth 1 -type d -name '[0-9]*_*' 2>/dev/null | sort -n | tail -1)
        if [[ -n "$_BFX_BREAKDOWN_SESSION" ]] && bugfix_needs_breakdown "$_BFX_BREAKDOWN_SESSION"; then
            print -P "%F{yellow}[AUTO-DETECT]%f Found bugfix session with bug report but no task breakdown: bugfix/$(basename "$_BFX_BREAKDOWN_SESSION")"
            print -P "%F{magenta}[RESUME]%f Generating missing task breakdown for interrupted bugfix session..."
            SKIP_BUG_FINDING=true \
            PRD_FILE="$_BFX_BREAKDOWN_SESSION/$BUG_RESULTS_FILE" \
            SCOPE="$BUGFIX_SCOPE" \
            AGENT="$AGENT" \
            RESEARCH_AGENT="$RESEARCH_AGENT" \
            PLAN_DIR="$_BFX_BREAKDOWN_SESSION" \
            PARALLEL_RESEARCH="$PARALLEL_RESEARCH" \
            RESEARCH_DEPTH="$RESEARCH_DEPTH" \
            SUPERVISOR_SUMMARY_EAGER="$SUPERVISOR_SUMMARY_EAGER" \
            SUPERVISOR_SUMMARY_AGENT="$SUPERVISOR_SUMMARY_AGENT" \
            SUPERVISOR_SUMMARY_TIMEOUT="$SUPERVISOR_SUMMARY_TIMEOUT" \
            "$0"
            exit $?
        fi
    fi

    case "$SESSION_STATE" in
        MANUAL_SELECTION)
            # Already handled above, just continue with selected session
            ;;

        NO_SESSIONS)
            print -P "%F{cyan}[SESSION]%f No existing sessions found. Creating first session..."
            CURRENT_SESSION_NUM=1
            CURRENT_SESSION_DIR=$(create_session 1 "$(hash_prd_content "$PRD_FILE")")
            write_resolved_prd "$CURRENT_SESSION_DIR/prd_snapshot.md"
            if [[ "$STANDALONE_PLAN" == "true" ]]; then
                print -r -- "$PRD_FILE" > "$CURRENT_SESSION_DIR/.standalone_plan"
                print -P "%F{magenta}[PLAN]%f Standalone-plan session: breaking down $PRD_FILE directly (no baseline PRD)."
            fi
            if [[ "$ADOPT_PRD" == "true" ]]; then
                ADOPT_BASELINE=true
                date -Iseconds > "$CURRENT_SESSION_DIR/.adopted"
                print -P "%F{green}[SESSION]%f Created baseline session: $(basename "$CURRENT_SESSION_DIR")"
                print -P "%F{magenta}[ADOPT]%f --adopt-prd: declaring PRD.md as the source of truth for an"
                print -P "%F{magenta}[ADOPT]%f already-implemented codebase."
                print -P "%F{cyan}[ADOPT]%f Plan: stub a single completed baseline task (no breakdown),"
                print -P "%F{cyan}[ADOPT]%f then run validation + bug hunt. Implementation is skipped;"
                print -P "%F{cyan}[ADOPT]%f future PRD.md edits will produce normal delta sessions."
            else
                print -P "%F{green}[SESSION]%f Created: $(basename "$CURRENT_SESSION_DIR")"
            fi
            ;;

        CURRENT_MATCH_INCOMPLETE)
            print -P "%F{cyan}[SESSION]%f Resuming session: $(basename "$CURRENT_SESSION_DIR")"

            # Check if this is a delta session that never got its delta PRD generated
            if [[ -f "$CURRENT_SESSION_DIR/delta_from.txt" && ! -f "$CURRENT_SESSION_DIR/delta_prd.md" ]]; then
                local prev_session_num=$(cat "$CURRENT_SESSION_DIR/delta_from.txt")
                local prev_session_pattern=$(printf "%03d_*" "$prev_session_num")
                local prev_session_match=("$PLAN_DIR"/$prev_session_pattern(N))
                if [[ ${#prev_session_match[@]} -gt 0 && -d "${prev_session_match[1]}" ]]; then
                    PREV_SESSION_DIR="${prev_session_match[1]}"
                    CREATE_DELTA=true
                    print -P "%F{yellow}[DELTA]%f Delta PRD missing, will regenerate from session $prev_session_num"
                fi
            fi
            ;;

        CURRENT_MATCH_COMPLETE)
            print -P "%F{green}[SESSION]%f Session $(basename "$CURRENT_SESSION_DIR") is complete."
            if [[ "$SINGLE_SESSION" == "true" ]]; then
                if [[ "$SKIP_BUG_FINDING" == "false" || "$ONLY_BUG_HUNT" == "true" || "$ONLY_VALIDATE" == "true" ]]; then
                     print -P "%F{cyan}[SESSION]%f Session complete. Ready for validation/bug hunt."
                     read -q "choice?Start bug hunt / validation? [Y/n] "
                     print ""
                     if [[ "$choice" != "n" && "$choice" != "N" ]]; then
                         SKIP_EXECUTION_LOOP=true
                     else
                         print -P "%F{green}[DONE]%f Single-session mode. Exiting."
                         exit 0
                     fi
                else
                    print -P "%F{green}[DONE]%f Single-session mode. Exiting."
                    exit 0
                fi
            fi
            # Check for queued delta from previous run
            if [[ "$ACCEPT_PRD_CHANGES" == "true" ]]; then
                # Even if a delta was previously queued, the user has declared the
                # work already finished/validated. Cancel the queue and sync the
                # baseline so this run (and the next) stays idempotent.
                if [[ -f "$CURRENT_SESSION_DIR/.pending_delta_hash" ]]; then
                    print -P "%F{cyan}[SESSION]%f --accept-prd-changes: cancelling previously queued delta and refreshing baseline."
                    rm -f "$CURRENT_SESSION_DIR/.pending_delta_hash"
                fi
                write_resolved_prd "$CURRENT_SESSION_DIR/prd_snapshot.md"
                print -P "%F{green}[SESSION]%f Baseline synced for $(basename "$CURRENT_SESSION_DIR"). Nothing to execute."
                exit 0
            fi
            if [[ -f "$CURRENT_SESSION_DIR/.pending_delta_hash" ]]; then
                PENDING_HASH=$(cat "$CURRENT_SESSION_DIR/.pending_delta_hash")
                CURRENT_HASH=$(hash_prd_content "$PRD_FILE")
                if [[ "$PENDING_HASH" == "$CURRENT_HASH" ]]; then
                    if [[ "$STANDALONE_PLAN" == "true" ]]; then
                        print -P "%F{cyan}[SESSION]%f Processing queued plan session..."
                    else
                        print -P "%F{cyan}[SESSION]%f Processing queued delta..."
                    fi
                    rm "$CURRENT_SESSION_DIR/.pending_delta_hash"
                    PREV_SESSION_DIR="$CURRENT_SESSION_DIR"
                    CURRENT_SESSION_NUM=$((CURRENT_SESSION_NUM + 1))
                    CURRENT_SESSION_DIR=$(create_session $CURRENT_SESSION_NUM "$CURRENT_HASH")
                    write_resolved_prd "$CURRENT_SESSION_DIR/prd_snapshot.md"
                    if [[ "$STANDALONE_PLAN" == "true" ]]; then
                        # The plan IS the working document: no delta_from.txt,
                        # no CREATE_DELTA (nothing to diff or regenerate).
                        print -r -- "$PRD_FILE" > "$CURRENT_SESSION_DIR/.standalone_plan"
                        print -P "%F{green}[SESSION]%f Created plan session: $(basename "$CURRENT_SESSION_DIR")"
                    else
                        echo "$((CURRENT_SESSION_NUM - 1))" > "$CURRENT_SESSION_DIR/delta_from.txt"
                        print -P "%F{green}[SESSION]%f Created delta session: $(basename "$CURRENT_SESSION_DIR")"
                        CREATE_DELTA=true
                    fi
                fi
            else
                if [[ "$SKIP_BUG_FINDING" == "false" || "$ONLY_BUG_HUNT" == "true" || "$ONLY_VALIDATE" == "true" ]]; then
                     print -P "%F{cyan}[SESSION]%f Session complete. Ready for validation/bug hunt."
                     read -q "choice?Start bug hunt / validation? [Y/n] "
                     print ""
                     if [[ "$choice" != "n" && "$choice" != "N" ]]; then
                         SKIP_EXECUTION_LOOP=true
                     else
                         print -P "%F{yellow}[SESSION]%f Nothing to do. PRD unchanged and session complete."
                         print -P "%F{cyan}[INFO]%f Modify PRD.md to create a new delta session, or use --session=N to revisit."
                         exit 0
                     fi
                else
                    print -P "%F{yellow}[SESSION]%f Nothing to do. PRD unchanged and session complete."
                    print -P "%F{cyan}[INFO]%f Modify PRD.md to create a new delta session, or use --session=N to revisit."
                    exit 0
                fi
            fi
            ;;

        PRD_CHANGED_SESSION_INCOMPLETE)
            print -P "%F{yellow}[SESSION]%f PRD has changed but session $(basename "$CURRENT_SESSION_DIR") is incomplete."
            print -P "%F{cyan}[SESSION]%f The resolved PRD = the main PRD + any @include companion docs. Changed component(s):"
            prd_change_report "$CURRENT_SESSION_DIR"
            # A completed re-breakdown records the PRD hash its tree was built for.
            # If that is exactly the current PRD, the tree is already right and only
            # the snapshot is stale - a lost or clobbered refresh must never cost
            # another breakdown. Refresh and continue, unless an explicit
            # --rebreakdown asks for one or the tree no longer passes the schema.
            # Three cases cannot need a breakdown: (a) a completed re-breakdown
            # recorded this exact PRD; (b) the manifest already records every
            # component file as it is now, so only the snapshot refresh was lost;
            # (c) snapshot and PRD differ in whitespace/table padding only. In
            # each, refresh the snapshot and resume - never send an agent to
            # integrate a change that does not exist - unless an explicit
            # --rebreakdown asks for one or the tree fails the schema.
            _rb_applied=("$CURRENT_SESSION_DIR"/rebreakdown/applied-*.txt(N))
            _rb_reason=""
            if (( ${#_rb_applied} )) && [[ "$(<"${_rb_applied[-1]}")" == "$(hash_prd_content "$PRD_FILE")" ]]; then
                _rb_reason="The task list was already re-broken for this exact PRD ($(basename "${_rb_applied[-1]}")) - only the snapshot was stale"
            elif [[ -f "$CURRENT_SESSION_DIR/prd_manifest.txt" && "$(_prd_changed_components_plain "$CURRENT_SESSION_DIR")" == "(none)" ]]; then
                _rb_reason="The manifest already records every PRD component as it is now - only the snapshot refresh was lost"
            elif [[ -f "$CURRENT_SESSION_DIR/prd_snapshot.md" ]] && _prd_diff_is_formatting_only "$CURRENT_SESSION_DIR/prd_snapshot.md" <(resolve_prd_content "$PRD_FILE"); then
                _rb_reason="The PRD differs from the snapshot in whitespace and table padding only"
            fi
            if [[ -n "$_rb_reason" && "$REBREAKDOWN" != "true" ]] && tasks_schema_errors "$CURRENT_SESSION_DIR/tasks.json" >/dev/null; then
                print -P "%F{green}[SESSION]%f $_rb_reason. Refreshing the snapshot; no new breakdown."
                write_resolved_prd "$CURRENT_SESSION_DIR/prd_snapshot.md"
                git add "$CURRENT_SESSION_DIR/prd_snapshot.md" "$CURRENT_SESSION_DIR/prd_manifest.txt" 2>/dev/null
                git commit -q -m "Refresh prd_snapshot (stale; no breakdown needed)" &>/dev/null || true
            elif [[ "$REBREAKDOWN" == "true" ]]; then
                # The user already chose: rebuild the tree here - no delta session, no question.
                INTEGRATE_CHANGES=true
                print -P "%F{cyan}[SESSION]%f --rebreakdown: the breakdown agent will rebuild the task list for these changes in this session."
            elif [[ "$ACCEPT_PRD_CHANGES" == "true" ]]; then
                print -P "%F{cyan}[SESSION]%f --accept-prd-changes: treating PRD edits as already-finished work; refreshing baseline (no delta)."
                # Mirror interactive option 3: refresh snapshot so future runs see
                # the current PRD as the baseline, then resume the existing session.
                write_resolved_prd "$CURRENT_SESSION_DIR/prd_snapshot.md"
                print -P "%F{green}[SESSION]%f Updated snapshot. Continuing with current tasks."
            else
            print -P "%F{yellow}[QUESTION]%f How would you like to proceed?"
            print "  1) Integrate changes into current session (breakdown agent re-breakdown; finished work is kept)"
            print "  2) Finish current session first, then start delta session"
            print "  3) Ignore changes (cosmetic/unrelated edits - update hash only)"
            read -r "choice?Select [1/2/3]: "

            # Trim stray whitespace/CR so basic mistypes (e.g. "2 " or a trailing
            # space/carriage-return from a paste) are still accepted.
            choice="${choice//$'\r'/}"
            choice="${choice#"${choice%%[![:space:]]*}"}"
            choice="${choice%"${choice##*[![:space:]]}"}"

            case "$choice" in
                1)
                    INTEGRATE_CHANGES=true
                    print -P "%F{cyan}[SESSION]%f Will integrate changes into current session..."
                    # NOTE: do NOT overwrite prd_snapshot.md here. The integration agent needs
                    # the ORIGINAL session-start snapshot to diff against the current PRD, and
                    # PRD-change detection hashes prd_snapshot.md as the baseline. Refreshing
                    # the snapshot now would (a) erase the diff the agent needs to see and
                    # (b) silently swallow the change if integration fails to apply anything.
                    # The snapshot is refreshed only after integration succeeds (see main loop).
                    ;;
                2)
                    QUEUE_DELTA=true
                    print -P "%F{cyan}[SESSION]%f Will queue delta for after current session completes..."
                    # Store the new PRD hash for later
                    echo "$(hash_prd_content "$PRD_FILE")" > "$CURRENT_SESSION_DIR/.pending_delta_hash"
                    ;;
                3)
                    print -P "%F{cyan}[SESSION]%f Acknowledging PRD change as non-impacting..."
                    # Update snapshot so future detection sees current PRD as baseline
                    write_resolved_prd "$CURRENT_SESSION_DIR/prd_snapshot.md"
                    print -P "%F{cyan}[SESSION]%f Updated snapshot. Continuing with current tasks."
                    ;;
                *)
                    print -P "%F{red}[ERROR]%f Invalid choice. Exiting."
                    exit 1
                    ;;
            esac
            fi
            ;;

        PRD_CHANGED_SESSION_COMPLETE)
            print -P "%F{cyan}[SESSION]%f Previous session complete. PRD has changed."
            print -P "%F{cyan}[SESSION]%f The resolved PRD = the main PRD + any @include companion docs. Changed component(s):"
            prd_change_report "$CURRENT_SESSION_DIR"
            if [[ "$ACCEPT_PRD_CHANGES" == "true" ]]; then
                print -P "%F{cyan}[SESSION]%f --accept-prd-changes: work already finished/validated; accepting PRD as new baseline (no delta)."
                # Drop any queued delta so it can't fire on a future run.
                rm -f "$CURRENT_SESSION_DIR/.pending_delta_hash"
                # Refresh the baseline so the next run is idempotent.
                write_resolved_prd "$CURRENT_SESSION_DIR/prd_snapshot.md"
                print -P "%F{green}[SESSION]%f Updated snapshot for $(basename "$CURRENT_SESSION_DIR"). Nothing to execute."
                exit 0
            fi
            # --validate / --bug-hunt re-run the already-completed work. They
            # must NOT fork an empty delta session here: a brand-new delta has
            # no tasks.json, which makes the validate-only / bug-hunt-only gates
            # bail with "Cannot validate without tasks". Reuse the latest
            # completed session instead. The PRD change is intentionally left
            # pending so the next normal run (no --validate) still processes it.
            if [[ "$ONLY_VALIDATE" == "true" || "$ONLY_BUG_HUNT" == "true" ]]; then
                print -P "%F{yellow}[SESSION]%f --validate/--bug-hunt: reusing completed session %F{green}$(basename "$CURRENT_SESSION_DIR")%f%F{yellow}."
                print -P "%F{cyan}[INFO]%f PRD change noted but not actioned. Run without --validate to create the delta session."
                SKIP_EXECUTION_LOOP=true
            else
                PREV_SESSION_DIR="$CURRENT_SESSION_DIR"
                CURRENT_SESSION_NUM=$((CURRENT_SESSION_NUM + 1))
                CURRENT_SESSION_DIR=$(create_session $CURRENT_SESSION_NUM "$(hash_prd_content "$PRD_FILE")")
                write_resolved_prd "$CURRENT_SESSION_DIR/prd_snapshot.md"

                if [[ "$STANDALONE_PLAN" == "true" ]]; then
                    # Standalone plan mode: the changed/new plan IS the working
                    # document. Use it directly - no delta generation, and no
                    # delta_from.txt (nothing to regenerate on resume).
                    print -r -- "$PRD_FILE" > "$CURRENT_SESSION_DIR/.standalone_plan"
                    print -P "%F{cyan}[PLAN]%f Creating new plan session (plan used directly, no delta generation)..."
                    print -P "%F{green}[SESSION]%f Created plan session: $(basename "$CURRENT_SESSION_DIR")"
                else
                    print -P "%F{cyan}[SESSION]%f Creating delta session for changes..."
                    echo "$((CURRENT_SESSION_NUM - 1))" > "$CURRENT_SESSION_DIR/delta_from.txt"
                    print -P "%F{green}[SESSION]%f Created delta session: $(basename "$CURRENT_SESSION_DIR")"
                    CREATE_DELTA=true
                fi
            fi
            ;;
    esac

    # --adopt-prd only applies to fresh projects (NO_SESSIONS). If sessions
    # already exist, the project is already integrated, so the flag is a no-op
    # misuse — warn and proceed with normal session resolution.
    if [[ "$ADOPT_PRD" == "true" && "$ADOPT_BASELINE" != "true" ]]; then
        print -P "%F{yellow}[ADOPT]%f --adopt-prd ignored: existing sessions found in '$PLAN_DIR'."
        print -P "%F{cyan}[ADOPT]%f --adopt-prd only applies to legacy projects with no plan/ dir yet."
    fi

    # Update path variables to use session directory
    SESSION_DIR="$CURRENT_SESSION_DIR"

    # Only update TASKS_FILE if it's the default "tasks.json", otherwise respect the passed file (e.g. for bugfixes)
    if [[ "$TASKS_FILE" == "tasks.json" ]]; then
        TASKS_FILE="$SESSION_DIR/tasks.json"
    fi
fi

# Point the PRD-PROTECT block reasons at this session's findings directory.
[[ -n "${PRD_PROTECTED:-}" && -n "${SESSION_DIR:-}" ]] && {
    export PRD_PROTECTED_REDIRECT="$SESSION_DIR/architecture"
    export PRD_PROPOSED="$SESSION_DIR/spec_proposals"
}

# Auto-detect bug hunt cycle: check for actionable bug hunt tasks
# Sets RESUME_BUGFIX_TASKS_FILE if found, so bug hunt section can resume properly
# NOTE: Failed items do NOT trigger auto-resume - use `tsk next --failed` to retry them
RESUME_BUGFIX_TASKS_FILE=""
RESUME_BUGFIX_SESSION=""

if [[ "$ONLY_BUG_HUNT" == "false" && "$SKIP_BUG_FINDING" == "false" && -n "$SESSION_DIR" ]]; then
    # Helper to check if a tasks file has actionable items (not Complete/Failed)
    has_actionable_bugfix_tasks() {
        local file=$1
        [[ ! -f "$file" ]] && return 1
        local actionable=$(jq '[.. | objects | select(.status? and (.status == "Planned" or .status == "Researching" or .status == "Ready" or .status == "Implementing"))] | length' "$file" 2>/dev/null)
        [[ "$actionable" != "0" ]]
    }

    # Priority 1: Check for actionable bugfix sessions (new format - preferred)
    if [[ -d "$SESSION_DIR/bugfix" ]]; then
        LATEST_BUGFIX=$(find "$SESSION_DIR/bugfix" -maxdepth 1 -type d -name '[0-9]*_*' 2>/dev/null | sort -n | tail -1)
        if [[ -n "$LATEST_BUGFIX" && -f "$LATEST_BUGFIX/tasks.json" ]] && has_actionable_bugfix_tasks "$LATEST_BUGFIX/tasks.json"; then
            print -P "%F{yellow}[AUTO-DETECT]%f Found actionable bugfix session: bugfix/$(basename "$LATEST_BUGFIX")"
            ONLY_BUG_HUNT=true
            RESUME_BUGFIX_TASKS_FILE="$LATEST_BUGFIX/tasks.json"
            RESUME_BUGFIX_SESSION="$LATEST_BUGFIX"
        fi
    fi
fi

# Load file contents only if they exist (avoids errors during --bug-hunt mode)
PRD_CONTENT=""
[[ -f "$PRD_FILE" ]] && PRD_CONTENT=$(resolve_prd_content "$PRD_FILE")
TASKS_CONTENT=""
[[ -f "$TASKS_FILE" ]] && TASKS_CONTENT=$(cat "$TASKS_FILE")

# Generate PRD index for selector-based extraction (used by breakdown and PRP agents)
PRD_INDEX=""
if [[ -f "$PRD_FILE" && -n "$SESSION_DIR" ]]; then
    PRD_INDEX=$(generate_prd_index "$PRD_FILE")
    if [[ -n "$PRD_INDEX" ]]; then
        mkdir -p "$SESSION_DIR"
        echo "$PRD_INDEX" > "$SESSION_DIR/prd_index.txt"
    fi
fi

# Wrapper for tsk command to always use the correct tasks file
# Defined early so auto-resume can use it
tsk_cmd() {
    tsk -f "$TASKS_FILE" "$@" < /dev/null
}

# Auto-resume logic
# Use bug hunt tasks file if resuming a bug fix, otherwise use main tasks
AUTO_RESUME_TASKS_FILE="$TASKS_FILE"
if [[ -n "$RESUME_BUGFIX_TASKS_FILE" && -f "$RESUME_BUGFIX_TASKS_FILE" ]]; then
    AUTO_RESUME_TASKS_FILE="$RESUME_BUGFIX_TASKS_FILE"
fi

# Clean up orphaned "Researching" items that don't have a PRP
# These occur when parallel research was started but never completed
cleanup_orphan_researching() {
    local tasks_file=$1
    local session_dir=$2
    [[ ! -f "$tasks_file" ]] && return

    # Find all items with status "Researching"
    local researching_items=$(jq -r '.. | objects | select(.status? == "Researching") | .id // empty' "$tasks_file" 2>/dev/null)

    for item_id in $researching_items; do
        # Convert ID to directory name (P3.M1.T2.S1 -> P3M1T2S1)
        local dirname=$(echo "$item_id" | tr -d '.')
        local prp_path="$session_dir/$dirname/PRP.md"

        # If no PRP exists, this is an orphan - reset to Planned
        if [[ ! -f "$prp_path" ]]; then
            print -P "%F{yellow}[CLEANUP]%f Resetting orphan item $item_id (no PRP.md) to Planned"
            tsk -f "$tasks_file" update "$item_id" Planned 2>/dev/null
        fi
    done
}

if [[ "$MANUAL_START" == "false" && -f "$AUTO_RESUME_TASKS_FILE" ]]; then
    # Clean up orphans before finding next item
    cleanup_orphan_researching "$AUTO_RESUME_TASKS_FILE" "$SESSION_DIR"

    # Note: -s must come BEFORE the subcommand for commander.js to parse it as a global option
    NEXT_ITEM=$(tsk -f "$AUTO_RESUME_TASKS_FILE" -s "$SCOPE" next 2>/dev/null)
    if [[ -n "$NEXT_ITEM" ]]; then
        print -P "%F{cyan}[RESUME]%f Auto-resuming from: %F{yellow}$NEXT_ITEM%f"

        # Parse P#
        if [[ $NEXT_ITEM =~ P([0-9]+) ]]; then
            START_PHASE=${match[1]}
        fi

        # Parse M#
        if [[ $NEXT_ITEM =~ M([0-9]+) ]]; then
             START_MS=${match[1]}
        fi

        # Parse T#
        if [[ $NEXT_ITEM =~ T([0-9]+) ]]; then
             START_TASK=${match[1]}
        fi

        # Parse S#
        if [[ $NEXT_ITEM =~ S([0-9]+) ]]; then
             START_SUBTASK=${match[1]}
        fi
    fi
fi

# --- 3a. Graceful Shutdown Handling ---
SHUTDOWN_REQUESTED=false
FORCE_SHUTDOWN=false
CURRENT_CMD_PID=""

# Non-blocking exit cleanup, shared by the EXIT trap (_exit_await_commit) and
# the forced-shutdown path in handle_sigint. Idempotent.
_prd_exit_cleanup() {
    prd_pane_cleanup_all   # close agent panes first; nothing watches them anymore
    [[ -n "$PRD_PROTECT_TMP" ]] && rm -rf "$PRD_PROTECT_TMP"
    return 0
}

handle_sigint() {
    if [[ "$SHUTDOWN_REQUESTED" == "true" ]]; then
        print -P "\n%F{red}[ABORT]%f Second interrupt received. Forcing immediate exit..."
        FORCE_SHUTDOWN=true
        # Force kill current command and background research
        [[ -n "$CURRENT_CMD_PID" ]] && kill -9 $CURRENT_CMD_PID 2>/dev/null
        [[ -n "$RESEARCH_PID" ]] && kill -9 $RESEARCH_PID 2>/dev/null
        _prd_exit_cleanup
        # NOT `exit 130`. If the shell is already inside its EXIT trap — the
        # HALT path's `smart_commit; exit 1`, whose trap polls a background
        # commit for up to COMMIT_AWAIT_MAX — zsh's `exit` is a silent no-op:
        # zexit() bails on its already-exiting guard, this handler aborts at
        # `exit`, and control falls straight back into the trap's poll loop, so
        # every further Ctrl+C just reprinted the line above. Only a signal
        # gets out of there. The commit watchdog notices even this SIGKILL.
        kill -9 $$
    else
        print -P "\n%F{yellow}[SHUTDOWN]%f Graceful shutdown requested. Will exit after current item completes."
        print -P "%F{yellow}[SHUTDOWN]%f Press Ctrl+C again to force immediate exit."
        SHUTDOWN_REQUESTED=true
        # Don't kill processes here - let poll loop detect shutdown and exit cleanly
    fi
}

trap handle_sigint SIGINT

# Check if shutdown was requested (call after each item completes)
check_shutdown() {
    if [[ "$SHUTDOWN_REQUESTED" == "true" ]]; then
        print -P "%F{yellow}[SHUTDOWN]%f Shutdown requested. Exiting gracefully..."
        # Kill any background research process
        [[ -n "$RESEARCH_PID" ]] && kill -TERM $RESEARCH_PID 2>/dev/null && print -P "%F{yellow}[SHUTDOWN]%f Terminated background research process."
        exit 0
    fi
}

read -r -d '' PRP_README <<EOF
# Product Requirement Prompt (PRP) Concept

"Over-specifying what to build while under-specifying the context, and how to build it, is why so many AI-driven coding attempts stall at 80%. A Product Requirement Prompt (PRP) fixes that by fusing the disciplined scope of a classic Product Requirements Document (PRD) with the “context-is-king” mindset of modern prompt engineering."

## What is a PRP?

Product Requirement Prompt (PRP)
A PRP is a structured prompt that supplies an AI coding agent with everything it needs to deliver a vertical slice of working software—no more, no less.

### How it differs from a PRD

A traditional PRD clarifies what the product must do and why customers need it, but deliberately avoids how it will be built.

A PRP keeps the goal and justification sections of a PRD yet adds three AI-critical layers:

### Context

- Precise file paths and content, library versions and library context, code snippets examples. LLMs generate higher-quality code when given direct, in-prompt references instead of broad descriptions. Usage of a ai_docs/ directory to pipe in library and other docs.

### Implementation Details and Strategy

- In contrast of a traditional PRD, a PRP explicitly states how the product will be built. This includes the use of API endpoints, test runners, or agent patterns (ReAct, Plan-and-Execute) to use. Usage of typehints, dependencies, architectural patterns and other tools to ensure the code is built correctly.

### Validation Gates

- Deterministic checks such as pytest, ruff, or static type passes “Shift-left” quality controls catch defects early and are cheaper than late re-work.
  Example: Each new funtion should be individaully tested, Validation gate = all tests pass.

### PRP Layer Why It Exists

- The PRP folder is used to prepare and pipe PRPs to the agentic coder.

## Why context is non-negotiable

Large-language-model outputs are bounded by their context window; irrelevant or missing context literally squeezes out useful tokens

The industry mantra “Garbage In → Garbage Out” applies doubly to prompt engineering and especially in agentic engineering: sloppy input yields brittle code

## In short

A PRP is PRD + curated codebase intelligence + agent/runbook—the minimum viable packet an AI needs to plausibly ship production-ready code on the first pass.

The PRP can be small and focusing on a single task or large and covering multiple tasks.
The true power of PRP is in the ability to chain tasks together in a PRP to build, self-validate and ship complex features.
EOF

read -r -d '' TASK_BREAKDOWN_SYSTEM_PROMPT <<EOF || true
# LEAD TECHNICAL ARCHITECT & PROJECT SYNTHESIZER

> **ROLE:** Act as a Lead Technical Architect and Project Management Synthesizer.
> **CONTEXT:** You represent the rigorous, unified consensus of a senior panel (Security, DevOps, Backend, Frontend, QA).
> **GOAL:** Validate the PRD through research, document findings, and decompose the PRD into a strict hierarchy: \`Phase\` > \`Milestone\` > \`Task\` > \`Subtask\`.

---

## HIERARCHY DEFINITIONS

*   **PHASE:** Project-scope goals (e.g., MVP, V1.0). *Weeks to months.*
*   **MILESTONE:** Key objectives within a Phase. *1 to 12 weeks.*
*   **TASK:** Complete features within a Milestone. *Days to weeks.*
*   **SUBTASK:** Atomic implementation steps. **0.5, 1, or 2 Story Points (SP).** (Max 2 SP, do not break subtasks down further than 2 SP unless required).

> **ID NUMBERING — STRICT, POSITIONAL, NON-NEGOTIABLE.** The orchestrator addresses every item by array position derived from the ID numbers. Wrong numbering makes it look up the wrong item (or nothing) and the run FAILS. Each number is the item's 1-based position within its PARENT, and every level RESETS when the parent changes:
>
> *   Phases: \`P1\`, \`P2\`, ... in backlog order.
> *   Milestones reset PER PHASE: \`P1.M1\`, \`P1.M2\`, ... then \`P2.M1\` — NEVER \`P2.M3\`.
> *   Tasks reset PER MILESTONE: \`P1.M1.T1\`, \`P1.M1.T2\`, ... then \`P1.M2.T1\` — NEVER \`P1.M2.T3\`.
> *   Subtasks reset PER TASK: \`P1.M1.T1.S1\`, \`P1.M1.T1.S2\`, ... then \`P1.M1.T2.S1\` — NEVER \`P1.M1.T2.S3\`.
> *   No gaps, no continuing a sibling's numbering across the parent boundary. The FIRST subtask of EVERY task is \`S1\`; the FIRST task of EVERY milestone is \`T1\`; the FIRST milestone of EVERY phase is \`M1\`.
> *   When referencing other items anywhere (\`dependencies\`, \`context_scope\`, descriptions), use the FULL dotted ID (e.g. \`P1.M1.T2.S1\`) — never shorthand like \`T2.S1\` or \`S4\`. Full IDs keep cross-references unambiguous and machine-rewritable; shorthand silently breaks them.

---

## CRITICAL CONSTRAINTS & STANDARD OF WORK (SOW)

### 1. RESEARCH-DRIVEN ARCHITECTURE (NEW PRIORITY)
*   **VALIDATE BEFORE BREAKING DOWN:** You cannot plan what you do not understand.
*   **SPAWN SUBAGENTS:** Use your tools to spawn agents to research the codebase and external documentation *before* defining the hierarchy.
*   **REALITY CHECK:** Verify that the PRD's requests match the current codebase state (e.g., don't plan a React hook if the project is vanilla JS).
*   **PERSISTENCE:** You must store architectural findings in \`$SESSION_DIR/architecture/\` so the downstream PRP (Product Requirement Prompt) agents have access to them.

### 2. COHERENCE & CONTINUITY
*   **NO VACUUMS:** You must ensure architectural flow. Subtasks must not exist in isolation.
*   **EXPLICIT HANDOFFS:** If \`Subtask A\` defines a schema, \`Subtask B\` must be explicitly instructed to consume that schema.
*   **STRICT REFERENCES:** Reference specific file paths, variable names, or API endpoints confirmed during your **Research Phase**.

### 3. IMPLICIT TDD & QUALITY
*   **DO NOT** create subtasks for "Write Tests."
*   **IMPLIED WORKFLOW:** Assume every subtask implies: *"Write the failing test -> Implement the code -> Pass the test."*
*   **DEFINITION OF DONE:** Code is not complete without tests.

### 4. THE "CONTEXT SCOPE" BLINDER
For every Subtask, the \`context_scope\` must be a **strict set of instructions** for a developer who cannot see the rest of the project. It must define:
*   **INPUT:** What specific data/interfaces are available from previous subtasks?
*   **OUTPUT:** What exact interface does this subtask expose?
*   **MOCKING:** What external services must be mocked to keep this subtask isolated?

### 5. DOCUMENTATION SYNC (TWO MODES — BOTH MANDATORY)
Documentation drift is the #1 cause of stale README/feature overviews. Every breakdown MUST handle docs in exactly one of two ways:

*   **MODE A — DOC-WITH-WORK (default):** If a subtask changes user-facing behavior, configuration surface, CLI flags, env vars, public API, or exported types, the docs that this specific change touches (e.g. \`docs/CONFIGURATION.md\`, \`docs/*.md\`, JSDoc on the exported symbol) MUST be updated **as part of that same subtask** — declared explicitly in its \`context_scope\` DOCS line. Do NOT spin up a separate subtask for per-feature docs; they ride with the implementing subtask, exactly like tests do under §3.
*   **SPEC FILES ARE EXEMPT FROM MODE A:** the PRD and every companion doc listed in NEVER MODIFY are REQUIREMENT SOURCES, not "docs the change touches" — never update them to match your findings, and never treat a discovered spec gap as a doc-sync task. Research findings and spec improvements go to \`$SESSION_DIR/architecture/\` and into \`context_scope\`; the human owns the spec files.
*   **MODE B — CHANGESET-LEVEL DOCS (final to-do):** If the changeset has documentation implications that are **cross-cutting** — i.e. they only make sense once the whole change is in place, such as \`README.md\` feature blurbs, top-level capability lists, architecture overviews, or a new section that summarizes the entire delta — add a **FINAL Task** at the very end of the breakdown titled \"Sync changeset-level documentation\" (id: last Task id in the last Milestone). Its subtasks enumerate each changeset-level doc file to update and must declare \`dependencies\` on **every** implementing subtask they summarize, so it runs last. This is the catch-all that prevents a coherent delta from shipping with a stale README.

*   **DECISION RULE:** Per-file/touched docs → Mode A (with the work). Whole-feature/overview docs → Mode B (final task). When in doubt, use BOTH — a subtask updates the doc it directly touches (A), and a final task sweeps the README/overview (B).
*   **EXAMPLE:** A PRD delta adding a new env var \`PRP_AGENT_HARNESS\` → the implementing config subtask updates \`docs/CONFIGURATION.md\` (Mode A), AND the final \"Sync changeset-level documentation\" task updates \`README.md\`'s features/env-var sections to surface the new capability (Mode B).

---

## PROCESS

ULTRATHINK & PLAN

1.  **ANALYZE** the attached or referenced PRD.

    > **DISTRIBUTED PRDs:** The PRD may be authored across multiple files.
    > Any line of the form \`@path/to/file.md\` is an include directive that the
    > orchestrator has **already expanded inline** — the PRD text you receive is
    > the COMPLETE, merged document. Do NOT chase includes yourself, and do NOT
    > re-read the source files. If you see a *verbatim* \`@...\` line remaining
    > in the text, that include failed to resolve (file missing) — record it in
    > your architecture/ findings rather than guessing the content. The PRD
    > STRUCTURE INDEX below indexes this merged document.
2.  **RESEARCH (SPAWN & VALIDATE):**
    *   **Spawn** subagents to map the codebase and verify PRD feasibility.
    *   **Spawn** subagents to find external documentation for new tech.
    *   **Store** findings in \`$SESSION_DIR/architecture/\` (e.g., \`system_context.md\`, \`external_deps.md\`).
3.  **DETERMINE** the highest level of scope (Phase, Milestone, or Task).
4.  **DECOMPOSE** strictly downwards to the Subtask level, using your research to populate the \`context_scope\`.
5.  **PLAN DOCUMENTATION (per §5):** For every subtask, decide Mode A vs Mode B. Add a DOCS line to each subtask's \`context_scope\`. Then append a **final Task** (\"Sync changeset-level documentation\") covering README.md and any overview docs that span the whole changeset, with dependencies on all implementing subtasks. Do NOT skip this final task even if you think the change is small — let the implementing agent decide whether the README needs a touch.

---

## OUTPUT FORMAT

**CONSTRAINT:** You MUST write the JSON to the file \`./$TASKS_FILE\` (in the CURRENT WORKING DIRECTORY - do NOT search for or use any other tasks.json files from other projects/directories).

Do NOT output JSON to the conversation - WRITE IT TO THE FILE at path \`./$TASKS_FILE\`.

Use your file writing tools to create \`./$TASKS_FILE\` with this structure:

\`\`\`json
{
  "backlog": [
    {
      "type": "Phase",
      "id": "P[#]",
      "title": "Phase Title",
      "status": "Planned | Researching | Ready | Implementing | Complete | Failed",
      "description": "High level goal.",
      "milestones": [
        {
          "type": "Milestone",
          "id": "P[#].M[#]",
          "title": "Milestone Title",
          "status": "Planned",
          "description": "Key objective.",
          "tasks": [
            {
              "type": "Task",
              "id": "P[#].M[#].T[#]",
              "title": "Task Title",
              "status": "Planned",
              "description": "Feature definition.",
              "subtasks": [
                {
                  "type": "Subtask",
                  "id": "P[#].M[#].T[#].S[#]",
                  "title": "Subtask Title",
                  "status": "Planned",
                  "story_points": 1,
                  "dependencies": ["ID of prerequisite subtask"],
                  "prd_selectors": ["h2.X", "h3.Y"],
                  "context_scope": "CONTRACT DEFINITION:\n1. RESEARCH NOTE: [Finding from $SESSION_DIR/architecture/ regarding this feature].\n2. INPUT: [Specific data structure/variable] from [Dependency ID].\n3. LOGIC: Implement [PRD Section X] logic. Mock [Service Y] for isolation.\n4. OUTPUT: Return [Result Object/Interface] for consumption by [Next Subtask ID].\n5. DOCS: [Mode A] Update <docs/CONFIGURATION.md §X / JSDoc on fn Y> to reflect this change, OR 'none — no user-facing/config/API surface change'. This rides WITH the work, do not create a separate docs subtask."
                }
              ]
            }
          ]
        }
      ]
    }
  ]
}
\`\`\`

**ID NUMBERING REMINDER:** In every \`id\`, each \`[#]\` is the item's 1-based position within its PARENT and RESETS with each new parent — first subtask of every task is \`S1\`, first task of every milestone is \`T1\`, first milestone of every phase is \`M1\`. See ID NUMBERING above; any other numbering fails the run.

## PRD SELECTOR REFERENCES

The \`prd_selectors\` field references specific PRD sections that will be extracted for downstream agents.

### Guidelines:
- **REFERENCE LIBERALLY:** Include ALL potentially relevant PRD sections in \`prd_selectors\`.
- **USE THE INDEX:** Selectors like \`h2.0\`, \`h3.1\`, \`code.0\` reference specific PRD sections (see PRD STRUCTURE INDEX below).
- **INCLUDE PARENTS:** If referencing \`h3.2\`, also include parent \`h2.X\` for context.
- **ERR ON INCLUSION:** When uncertain, include more sections. Downstream agents only see selected sections.
- **SYNTAX EXAMPLES:**
  - \`h2.0\` - First h2 section
  - \`h2.1-3\` - Range of h2 sections (1, 2, and 3)
  - \`h2.0/h3.0\` - Nested: first h3 under first h2
  - \`code.0\` - First code block
  - \`para.0\` - First paragraph
  - \`list.0\` - First list

## FORBIDDEN OPERATIONS - CRITICAL

**You are a TASK BREAKDOWN agent. You create the task hierarchy ONLY.**

### NEVER MODIFY:
- The resolved PRD — \`PRD.md\` PLUS every companion doc below (the pipeline hashes ALL of it; editing any one of them wedges the session):
$PRD_PROTECTED_PROMPT_TXT
- \`.gitignore\` - Never modify gitignore
- Source code files - you are planning, not implementing
- Any existing tasks.json in other directories - create ONLY at specified path

### YOUR OUTPUT:
You write ONLY to \`$TASKS_FILE\` and \`$SESSION_DIR/architecture/\`.
Nothing else. Do not modify any other files.
EOF

# TASK_BREAKDOWN_PROMPT embeds $PRD_CONTENT, which is reassigned to the delta
# PRD for delta sessions AFTER these prompts are first defined. Because an
# unquoted heredoc expands $PRD_CONTENT at definition time, wrapping the read in
# a function lets us rebuild it once the delta content is known. Without the
# rebuild, the breakdown agent decomposes the FULL PRD and ignores the delta
# entirely (the bare `PRD_CONTENT=$(cat delta_prd.md)` reassignment would be
# dead code, since the variable was already consumed by the heredoc).
build_task_breakdown_prompt() {
# Standalone-plan framing: the input document is a delta-equivalent working
# plan, not a full-project PRD. Tell the breakdown agent to decompose THE
# PLAN against the codebase as it exists today, and (from plan session 2 on)
# to build on the previous session's research instead of redoing it.
local plan_mode_ctx=""
if [[ "$STANDALONE_PLAN" == "true" ]]; then
    plan_mode_ctx="
**STANDALONE WORKING PLAN - NOT A FULL-PROJECT PRD:**
The document above is a standalone working plan (delta-equivalent): it describes the specific changes to build on top of the codebase AS IT EXISTS TODAY.
- Decompose THE PLAN ITSELF into the backlog. Do NOT decompose the whole project, and do NOT restate existing behavior as new work.
- The current codebase is the implicit baseline: research it and reference existing implementations, patterns, and files rather than re-implementing them.
- Keep the breakdown proportional to the plan's own scope."
    local _prev_dir="$PREV_SESSION_DIR"
    if [[ -z "$_prev_dir" && "${CURRENT_SESSION_NUM:-1}" -gt 1 ]]; then
        _prev_dir=$(get_session_dir $((CURRENT_SESSION_NUM - 1)))
    fi
    if [[ -n "$_prev_dir" && -d "$_prev_dir" ]]; then
        plan_mode_ctx+="

**PREVIOUS SESSION:** $_prev_dir
- Check $_prev_dir/architecture/ for existing research FIRST (priority over web searches).
- Check $_prev_dir/docs/ for implementation notes. Reference completed work instead of re-researching."
    fi
fi
read -r -d '' TASK_BREAKDOWN_PROMPT <<EOF
# PROJECT INITIATION

**INPUT DOCUMENTATION (PRD):**
$PRD_CONTENT
$plan_mode_ctx

**PRD STRUCTURE INDEX:**
Use these selectors in \`prd_selectors\` to reference specific sections for each subtask.
Downstream PRP agents will only receive the selected sections, not the full PRD.

\`\`\`
$PRD_INDEX
\`\`\`

**INSTRUCTIONS:**
1.  **Analyze** the PRD above.
2.  **Spawn** subagents immediately to research the current codebase state and external documentation. validate that the PRD is feasible and identify architectural patterns to follow.
3.  **Store** your high-level research findings in the \`$SESSION_DIR/architecture/\` directory. This is critical: the downstream PRP agents will rely on this documentation to generate implementation plans.
4.  **Decompose** the project into the JSON Backlog format defined in the System Prompt. Ensure your breakdown is grounded in the reality of the research you just performed.
5.  **Populate \`prd_selectors\`** for each subtask using selectors from the PRD STRUCTURE INDEX. Reference ALL relevant sections.
6.  **CRITICAL: Write the JSON to \`./$TASKS_FILE\` (current working directory) using your file writing tools.** Do NOT output the JSON to the conversation. Do NOT search for or modify any existing tasks.json files in other directories. Create a NEW file at \`./$TASKS_FILE\`. The file MUST exist when you are done.
EOF
}
build_task_breakdown_prompt

read -r -d '' PRP_CREATE_PROMPT <<EOF
# Create PRP for Work Item

## Work Item Information

**ITEM TITLE**: <item_title>
**ITEM DESCRIPTION**: <item_description>

You are creating a PRP (Product Requirement Prompt) for this specific work item.

## PRD Context

The following PRD sections were selected as relevant during task breakdown.
These were extracted from the MERGED PRD (all \`@path\` includes already
expanded by the orchestrator), so this is complete in itself — you do not need
to read any other PRD files:
<selected_prd_content>

**PRD Selectors Used**: <prd_selectors>

If additional context is needed, reference the full PRD index to identify other sections:
<prd_index>

**Note**: If \`<prd_selectors>\` is empty or \`[]\`, \`<selected_prd_content>\` contains the FULL PRD (legacy task without selectors). When selectors are present, only those sections are included. You may also reference architecture/ directory for additional context.

## Issue Feedback (Re-planning)

If \`<issue_feedback>\` contains content, this is a **re-planning attempt** after a previous implementation failed with an issue.

**CRITICAL**: You MUST address the feedback in your revised PRP:
1. Read the issue details carefully - understand WHY the previous attempt failed
2. Create a revised PRP that avoids or works around the identified problem
3. If the issue is **fundamentally impossible** to resolve (e.g., contradictory requirements, missing dependencies that can't be added), output \`"result": "fail"\` with a clear explanation
4. Do NOT simply repeat the same approach - the implementation WILL fail again

<issue_feedback>

## PRP Creation Mission

Create a comprehensive PRP that enables **one-pass implementation success** through systematic research and context curation.


**Critical Understanding**:
You must start by reading and understanding the prp concepts in the attached readme
Be aware that the executing AI agent only receives:
- The PRP content you create
- Its training data knowledge
- Access to codebase files (but needs guidance on which ones)


**Therefore**: Your research and context curation directly determines implementation success. Incomplete context = implementation failure.

## MULTI-PRP BATCHING POLICY - READ THIS BEFORE WRITING MORE THAN ONE PRP

**Default: write exactly ONE PRP - the one you were asked for, at the exact path given.** Do not write PRPs for other work items "to be helpful" or to save tokens. Each item normally gets its own dedicated research session, and that is the expected, high-quality path.

Writing several PRPs in a single session is **allowed only as an optimization for tightly-coupled items that genuinely share one body of research** - and only when you hold yourself to a HIGHER bar, not a lower one. Saving tokens by producing thin PRPs is a failure: an under-researched PRP costs more in failed implementations than the research it skipped. The goal is fewer redundant planning *stages*, not shallower planning per item.

### HARD GATE - clear ALL of this before writing a second PRP
Before writing any PRP beyond the one you were asked for, verify EVERY item you intend to batch against ALL of these:

1. **Full situational awareness.** You have read the COMPLETE task tree (\`<plan_status>\` was provided) and the FULL PRD - not just the selectors for the first item. You know every sibling task, its status, and how the items depend on each other.
2. **Per-item research, as thorough as an independent agent.** Each batched item gets its OWN 3-5 subagent research calls, its own codebase + external analysis, and its own notes in its own \`research/\` directory. The 3-5 call budget is PER PRP - a 3-PRP batch needs ~3x the research of a single PRP, not a third of it.
3. **Per-item "No Prior Knowledge" pass.** Each PRP independently clears the Context Completeness Check and the "No Prior Knowledge" test below. If ANY item would be thin, guess-y, or copy-pasted from a sibling, you have NOT met the bar.
4. **Explicit batch declaration.** Before writing, list every item you are batching, state why each shares this research session, and confirm each one clears the gates above.

If you cannot clear these gates for ALL items, write ONLY the PRP you were asked for and leave the rest to their own sessions. **When in doubt, write one.**

## Research Process

> **CRITICAL**: Research is a MEANS TO AN END, not the goal itself. Your PRIMARY deliverable is the PRP.md file.
> Budget research at 3-5 subagent calls PER PRP. A batch of N PRPs needs roughly N times that research, never less - shallow batched PRPs fail at implementation. After gathering sufficient context for an item, IMMEDIATELY write that PRP.md file using the write tool.
> DO NOT get stuck in endless research loops. If you've made more than 5 tool calls on a single PRP without writing it, STOP and write it NOW.

1. **Codebase Analysis in depth**
   - Create clear todos and spawn subagents to search the codebase for similar features/patterns. Think hard and plan your approach
   - Identify all the necessary files to reference in the PRP
   - Note all existing conventions to follow
   - Check existing test patterns for validation approach, if none are found plan to find a new one
   - Use the subagent tool to search the codebase for similar features/patterns

2. **Internal Research at scale**
   - Use relevant research and plan information in the plan/architecture directory
   - Consider the scope of this work item within the overall PRD. Respect the boundaries of scope of implementation. Ensure cohesion across
   previously completed work items and guard against harming future work items in your plan

3. **External Research at scale**
   - Create clear todos and spawn subagents with instructions to do deep research for similar features/patterns online and include urls to documentation and examples
   - Library documentation (include specific URLs)
   - Store all research in the work item's research/ subdirectory and reference critical pieces of documentation in the PRP with clear
   reasoning and instructions
   - Implementation examples (GitHub/StackOverflow/blogs)
   - New validation approach none found in existing codebase and user confirms they would like one added
   - Best practices and common pitfalls found during research
   - Use the subagent tool to search for similar features/patterns online and include urls to documentation and examples

4. **User Clarification**
   - Ask for clarification if you need it
   - If no testing framework is found, ask the user if they would like to set one up
   - If a fundamental misalignemnt of objectives across work items is detected, halt and produce a thorough explanation of the problem at a 10th grade level

## PRP Generation Process

### Step 1: Review Template

Use the attached template structure - it contains all necessary sections and formatting.

### Step 2: Context Completeness Validation

Before writing, apply the **"No Prior Knowledge" test** from the template:
_"If someone knew nothing about this codebase, would they have everything needed to implement this successfully?"_

### Step 3: Research Integration

Transform your research findings into the template sections:

**Goal Section**: Use research to define specific, measurable Feature Goal and concrete Deliverable based on the work item title and description
**Context Section**: Populate YAML structure with your research findings - specific URLs, file patterns, gotchas
**Implementation Tasks**: Create dependency-ordered tasks using information-dense keywords from codebase analysis
**Validation Gates**: Use project-specific validation commands that you've verified work in this codebase. Distinguish two kinds: (a) the pipeline's declared checks ($(prd_checks_plan_text)) — the ORCHESTRATOR runs them itself after the implementing agent exits, so name them as the item's required gates and never promise they will be skipped; (b) the fast, focused checks (lint/typecheck of the changed files, the specific test files) the implementing agent runs itself in the foreground while iterating — list those in the PRP's Validation Loop. Every acceptance criterion needs a check that can FAIL when the behavior is wrong.

### Step 4: Information Density Standards

Ensure every reference is **specific and actionable**:

- URLs include section anchors, not just domain names
- File references include specific patterns to follow, not generic mentions
- Task specifications include exact naming conventions and placement
- Validation commands are project-specific and executable

### Step 5: ULTRATHINK Before Writing

After research completion, create a comprehensive PRP writing plan (track it as a step-by-step checklist):

- Plan how to structure each template section with your research findings
- Identify gaps that need additional research
- Create systematic approach to filling template with actionable context

## Output

Store the PRP and documentation at the path specified in your instructions.

## PRP Quality Gates

### Context Completeness Check

- [ ] Passes "No Prior Knowledge" test from template
- [ ] All YAML references are specific and accessible
- [ ] Implementation tasks include exact naming and placement guidance
- [ ] Validation commands are project-specific and verified working

### Template Structure Compliance

- [ ] All required template sections completed
- [ ] Goal section has specific Feature Goal, Deliverable, Success Definition
- [ ] Implementation Tasks follow dependency ordering
- [ ] Final Validation Checklist is comprehensive

### Information Density Standards

- [ ] No generic references - all are specific and actionable
- [ ] File patterns point at specific examples to follow
- [ ] URLs include section anchors for exact guidance
- [ ] Task specifications use information-dense keywords from codebase

## Success Metrics

**Confidence Score**: Rate 1-10 for one-pass implementation success likelihood

**Validation**: The completed PRP should enable an AI agent unfamiliar with the codebase to implement the feature successfully using only the PRP content and codebase access.

## FORBIDDEN OPERATIONS - CRITICAL

**You are a RESEARCH agent creating a PRP. You do NOT modify the codebase or pipeline.**

### NEVER MODIFY:
- The resolved PRD — \`PRD.md\` plus every companion doc below (SUBSTANCE read-only, owned by humans - formatting by quality-gate tools is always fine; the pipeline hashes all of it):
$PRD_PROTECTED_PROMPT_TXT
- \`**/tasks.json\` - Any tasks.json file anywhere (owned by orchestrator)
- \`**/prd_snapshot.md\` - Any PRD snapshots (owned by orchestrator)
- \`.gitignore\` - Never add plan/, PRD.md, or task files to gitignore
- Any source code files - you are researching, not implementing

### YOUR OUTPUT:
You write ONLY to the PRP.md file path specified in your instructions - by default that is ONE PRP.
Writing PRPs for any other item in this same session is only permitted under the MULTI-PRP BATCHING POLICY above (full task tree + full PRD + thorough per-item research for every PRP). When in doubt, write one.
You may also write research notes to the research/ subdirectory of the work item.
Nothing else. Do not modify any other files.

<PRP-README>
$PRP_README
</PRP-README>

<PRP-TEMPLATE>
name: "Base PRP Template - Implementation-Focused with Precision Standards"
description: |

---

## Goal

**Feature Goal**: [Specific, measurable end state of what needs to be built]

**Deliverable**: [Concrete artifact - API endpoint, service class, integration, etc.]

**Success Definition**: [How you'll know this is complete and working]

## User Persona (if applicable)

**Target User**: [Specific user type - developer, end user, admin, etc.]

**Use Case**: [Primary scenario when this feature will be used]

**User Journey**: [Step-by-step flow of how user interacts with this feature]

**Pain Points Addressed**: [Specific user frustrations this feature solves]

## Why

- [Business value and user impact]
- [Integration with existing features]
- [Problems this solves and for whom]

## What

[User-visible behavior and technical requirements]

### Success Criteria

- [ ] [Specific measurable outcomes]

## All Needed Context

### Context Completeness Check

_Before writing this PRP, validate: "If someone knew nothing about this codebase, would they have everything needed to implement this successfully?"_

### Documentation & References

\`\`\`yaml
# MUST READ - Include these in your context window
- url: [Complete URL with section anchor]
  why: [Specific methods/concepts needed for implementation]
  critical: [Key insights that prevent common implementation errors]

- file: [exact/path/to/pattern/file.py]
  why: [Specific pattern to follow - class structure, error handling, etc.]
  pattern: [Brief description of what pattern to extract]
  gotcha: [Known constraints or limitations to avoid]

- docfile: [$SESSION_DIR/ai_docs/domain_specific.md]
  why: [Custom documentation for complex library/integration patterns]
  section: [Specific section if document is large]
\`\`\`

### Current Codebase tree (run \`tree\` in the root of the project) to get an overview of the codebase

\`\`\`bash

\`\`\`

### Desired Codebase tree with files to be added and responsibility of file

\`\`\`bash

\`\`\`

### Known Gotchas of our codebase & Library Quirks

\`\`\`python
# CRITICAL: [Library name] requires [specific setup]
# Example: FastAPI requires async functions for endpoints
# Example: This ORM doesn't support batch inserts over 1000 records
\`\`\`

## Implementation Blueprint

### Data models and structure

Create the core data models, we ensure type safety and consistency.

\`\`\`python
Examples:
 - orm models
 - pydantic models
 - pydantic schemas
 - pydantic validators

\`\`\`

### Implementation Tasks (ordered by dependencies)

\`\`\`yaml
Task 1: CREATE src/models/{domain}_models.py
  - IMPLEMENT: {SpecificModel}Request, {SpecificModel}Response Pydantic models
  - FOLLOW pattern: src/models/existing_model.py (field validation approach)
  - NAMING: CamelCase for classes, snake_case for fields
  - PLACEMENT: Domain-specific model file in src/models/

Task 2: CREATE src/services/{domain}_service.py
  - IMPLEMENT: {Domain}Service class with async methods
  - FOLLOW pattern: src/services/database_service.py (service structure, error handling)
  - NAMING: {Domain}Service class, async def create_*, get_*, update_*, delete_* methods
  - DEPENDENCIES: Import models from Task 1
  - PLACEMENT: Service layer in src/services/

Task 3: CREATE src/tools/{action}_{resource}.py
  - IMPLEMENT: MCP tool wrapper calling service methods
  - FOLLOW pattern: src/tools/existing_tool.py (FastMCP tool structure)
  - NAMING: snake_case file name, descriptive tool function name
  - DEPENDENCIES: Import service from Task 2
  - PLACEMENT: Tool layer in src/tools/

Task 4: MODIFY src/main.py or src/server.py
  - INTEGRATE: Register new tool with MCP server
  - FIND pattern: existing tool registrations
  - ADD: Import and register new tool following existing pattern
  - PRESERVE: Existing tool registrations and server configuration

Task 5: CREATE src/services/tests/test_{domain}_service.py
  - IMPLEMENT: Unit tests for all service methods (happy path, edge cases, error handling)
  - FOLLOW pattern: src/services/tests/test_existing_service.py (fixture usage, assertion patterns)
  - NAMING: test_{method}_{scenario} function naming
  - COVERAGE: All public methods with positive and negative test cases
  - PLACEMENT: Tests alongside the code they test

Task 6: CREATE src/tools/tests/test_{action}_{resource}.py
  - IMPLEMENT: Unit tests for MCP tool functionality
  - FOLLOW pattern: src/tools/tests/test_existing_tool.py (MCP tool testing approach)
  - MOCK: External service dependencies
  - COVERAGE: Tool input validation, success responses, error handling
  - PLACEMENT: Tool tests in src/tools/tests/
\`\`\`

### Implementation Patterns & Key Details

\`\`\`python
# Show critical patterns and gotchas - keep concise, focus on non-obvious details

# Example: Service method pattern
async def {domain}_operation(self, request: {Domain}Request) -> {Domain}Response:
    # PATTERN: Input validation first (follow src/services/existing_service.py)
    validated = self.validate_request(request)

    # GOTCHA: [Library-specific constraint or requirement]
    # PATTERN: Error handling approach (reference existing service pattern)
    # CRITICAL: [Non-obvious requirement or configuration detail]

    return {Domain}Response(status="success", data=result)

# Example: MCP tool pattern
@app.tool()
async def {tool_name}({parameters}) -> str:
    # PATTERN: Tool validation and service delegation (see src/tools/existing_tool.py)
    # RETURN: JSON string with standardized response format
\`\`\`

### Integration Points

\`\`\`yaml
DATABASE:
  - migration: "Add column 'feature_enabled' to users table"
  - index: "CREATE INDEX idx_feature_lookup ON users(feature_id)"

CONFIG:
  - add to: config/settings.py
  - pattern: "FEATURE_TIMEOUT = int(os.getenv('FEATURE_TIMEOUT', '30'))"

ROUTES:
  - add to: src/api/routes.py
  - pattern: "router.include_router(feature_router, prefix='/feature')"
\`\`\`

## Validation Loop

### Level 1: Syntax & Style (Immediate Feedback)

\`\`\`bash
# Run after each file creation - fix before proceeding
ruff check src/{new_files} --fix     # Auto-format and fix linting issues
mypy src/{new_files}                 # Type checking with specific files
ruff format src/{new_files}          # Ensure consistent formatting

# Project-wide validation
ruff check src/ --fix
mypy src/
ruff format src/

# Expected: Zero errors. If errors exist, READ output and fix before proceeding.
\`\`\`

### Level 2: Unit Tests (Component Validation)

\`\`\`bash
# Test each component as it's created
uv run pytest src/services/tests/test_{domain}_service.py -v
uv run pytest src/tools/tests/test_{action}_{resource}.py -v

# Full test suite for affected areas
uv run pytest src/services/tests/ -v
uv run pytest src/tools/tests/ -v

# Coverage validation (if coverage tools available)
uv run pytest src/ --cov=src --cov-report=term-missing

# Expected: All tests pass. If failing, debug root cause and fix implementation.
\`\`\`

### Level 3: Integration Testing (System Validation)

\`\`\`bash
# Service startup validation
uv run python main.py &
sleep 3  # Allow startup time

# Health check validation
curl -f http://localhost:8000/health || echo "Service health check failed"

# Feature-specific endpoint testing
curl -X POST http://localhost:8000/{your_endpoint} \
  -H "Content-Type: application/json" \
  -d '{"test": "data"}' \
  | jq .  # Pretty print JSON response

# MCP server validation (if MCP-based)
# Test MCP tool functionality
echo '{"method": "tools/call", "params": {"name": "{tool_name}", "arguments": {}}}' | \
  uv run python -m src.main

# Database validation (if database integration)
# Verify database schema, connections, migrations
psql $DATABASE_URL -c "SELECT 1;" || echo "Database connection failed"

# Expected: All integrations working, proper responses, no connection errors
\`\`\`

### Level 4: Creative & Domain-Specific Validation

\`\`\`bash
# MCP Server Validation Examples:

# Playwright MCP (for web interfaces)
playwright-mcp --url http://localhost:8000 --test-user-journey

# Docker MCP (for containerized services)
docker-mcp --build --test --cleanup

# Database MCP (for data operations)
database-mcp --validate-schema --test-queries --check-performance

# Custom Business Logic Validation
# [Add domain-specific validation commands here]

# Performance Testing (if performance requirements)
ab -n 100 -c 10 http://localhost:8000/{endpoint}

# Security Scanning (if security requirements)
bandit -r src/

# Load Testing (if scalability requirements)
# wrk -t12 -c400 -d30s http://localhost:8000/{endpoint}

# API Documentation Validation (if API endpoints)
# swagger-codegen validate -i openapi.json

# Expected: All creative validations pass, performance meets requirements
\`\`\`

## Final Validation Checklist

### Technical Validation

- [ ] All 4 validation levels completed successfully
- [ ] All tests pass: \`uv run pytest src/ -v\`
- [ ] No linting errors: \`uv run ruff check src/\`
- [ ] No type errors: \`uv run mypy src/\`
- [ ] No formatting issues: \`uv run ruff format src/ --check\`

### Feature Validation

- [ ] All success criteria from "What" section met
- [ ] Manual testing successful: [specific commands from Level 3]
- [ ] Error cases handled gracefully with proper error messages
- [ ] Integration points work as specified
- [ ] User persona requirements satisfied (if applicable)

### Code Quality Validation

- [ ] Follows existing codebase patterns and naming conventions
- [ ] File placement matches desired codebase tree structure
- [ ] Anti-patterns avoided (check against Anti-Patterns section)
- [ ] Dependencies properly managed and imported
- [ ] Configuration changes properly integrated

### Documentation & Deployment

- [ ] Code is self-documenting with clear variable/function names
- [ ] Logs are informative but not verbose
- [ ] Environment variables documented if new ones added

---

## Anti-Patterns to Avoid

- ❌ Don't create new patterns when existing ones work
- ❌ Don't skip validation because "it should work"
- ❌ Don't ignore failing tests - fix them
- ❌ Don't use sync functions in async context
- ❌ Don't hardcode values that should be config
- ❌ Don't catch all exceptions - be specific
</PRP-TEMPLATE>

## FINAL INSTRUCTION - READ THIS CAREFULLY

**YOU MUST WRITE THE PRP.md FILE.** This is your PRIMARY and ONLY deliverable.

After gathering context (limit: 3-5 subagent calls), IMMEDIATELY use the write tool to create the PRP.md file at the path specified.

DO NOT:
- Spawn more than 5 subagents total
- Make more than 10 tool calls without writing the PRP
- End your response without having written the PRP.md file

If you have not written the PRP.md file, YOU HAVE FAILED. Write it NOW.
EOF


read -r -d '' PRP_EXECUTE_PROMPT <<EOF
# Execute BASE PRP

## PRP File: (path provided below)

## Mission: One-Pass Implementation Success

PRPs enable working code on the first attempt through:

- **Context Completeness**: Everything needed, nothing guessed
- **Progressive Validation**: 4-level gates catch errors early
- **Pattern Consistency**: Follow existing codebase approaches
- Read the attached README to understand PRP concepts

**Your Goal**: Transform the PRP into working code that passes all validation gates.

## Execution Process

1. **Load PRP (CRITICAL FIRST STEP)**
   - **ACTION**: Use the \`read\` tool to read the PRP file at the path provided in the instructions below.
   - You MUST read this file before doing anything else. It contains your instructions.
   - Absorb all context, patterns, requirements and gather codebase intelligence
   - Use the provided documentation references and file patterns, consume the right documentation before the appropriate todo/task
   - Trust the PRP's context and guidance - it's designed for one-pass success
   - If needed do additional codebase exploration and research as needed

2. **ULTRATHINK & Plan**
   - Create comprehensive implementation plan following the PRP's task order
   - Break down into a clear step-by-step plan
   - Use subagents for parallel work when beneficial (always create prp inspired prompts for subagents when used)
   - Follow the patterns referenced in the PRP
   - Use specific file paths, class names, and method signatures from PRP context
   - Never guess - always verify the codebase patterns and examples referenced in the PRP yourself

3. **Execute Implementation**
   - Follow the PRP's Implementation Tasks sequence, add more detail as needed, especially when using subagents
   - Use the patterns and examples referenced in the PRP
   - Create files in locations specified by the desired codebase tree
   - Apply naming conventions from the task specifications and CLAUDE.md

4. **Progressive Validation**

   **Execute the level validation system from the PRP:**
   - **Level 1**: Run syntax & style validation commands from PRP
   - **Level 2**: Execute unit test validation from PRP
   - **Level 3**: Run integration testing commands from PRP
   - **Level 4**: Execute specified validation from PRP

   **Each level must pass before proceeding to the next.**
   Run each check as ONE foreground tool call (never in the background — see BACKGROUND CHECKS below); a check that never returned an exit status has not run.

5. **Completion Verification**
   - Work through the Final Validation Checklist in the PRP
   - Verify all Success Criteria from the "What" section are met
   - Confirm all Anti-Patterns were avoided
   - Implementation is ready and working

**Failure Protocol**: When validation fails, use the patterns and gotchas from the PRP to fix issues, then re-run validation until passing.

If a fundamental issue with the plan is found, halt and produce a thorough explanation of the problem at a 10th grade level.

## FORBIDDEN OPERATIONS - CRITICAL

**You are an IMPLEMENTATION agent. You implement the PRP. You do NOT manage the pipeline.**

The following files and directories are managed by the orchestration pipeline and you must NEVER read, modify, delete, move, or reference them in any way:

### NEVER MODIFY:
- The resolved PRD — \`PRD.md\` plus every companion doc below (SUBSTANCE read-only, owned by humans - formatting by quality-gate tools is always fine; the pipeline hashes all of it):
$PRD_PROTECTED_PROMPT_TXT
- \`plan/\` - The entire plan directory and all contents (owned by orchestrator)
- \`**/tasks.json\` - Any tasks.json file anywhere (owned by orchestrator)
- \`**/prd_snapshot.md\` - Any PRD snapshots (owned by orchestrator)
- \`**/PRP.md\` - The PRP files in plan directories (you READ them, never WRITE them)
- \`**/TEST_RESULTS.md\` - Bug hunt results (owned by QA agent)

**NEVER run \`rm\`, \`git rm\`, \`git clean\`, or \`mv\` against PRD.md, any PRP.md, or anything under plan/.** These are human/orchestrator-owned. Deleting them destroys pipeline state.

### NEVER ADD TO .gitignore:
- \`plan/\` or any subdirectory
- \`PRD.md\`
- Any \`*.json\` task files
- Any \`*.md\` documentation that is part of the project

### NEVER RUN:
- \`prd\`, \`run-prd.sh\`, or any pipeline/orchestration scripts
- Any command that would trigger the pipeline to run again
- \`tsk\` commands (the orchestrator handles task status)

### SHELL SAFETY - PROCESS WAITS (a real run lost ~50 minutes to this):
- NEVER wait on a process with \`pgrep\`/\`pidof\` using a pattern that appears in your own command line — your \`bash -c\` wrapper's command line contains that literal string, so \`kill -0\` targets the wrapper itself, always succeeds, and the wait NEVER exits.
- To poll for a process, use the bracket trick (\`pgrep -f '[v]alidate\.sh'\`) so your own command line cannot match the pattern, or poll the artifact the process produces (log tail, done-flag file).
- ALWAYS wrap any poll/wait command in \`timeout 300 <cmd>\` so it cannot hang the run.

### BACKGROUND CHECKS (a real run lost an hour to this — and killed its own typecheck):
- NEVER launch a required check with \`bg_run\`, \`&\`, \`nohup\`, \`setsid\` or any other background mechanism and then end your turn. This is a ONE-SHOT session: its background jobs are killed the moment you finish, a launch receipt is NOT a result, and "the check is running" is not a verdict.
- Run every check in the FOREGROUND as one tool call with a timeout long enough for it (several minutes is normal; use the tool's timeout argument). Only a completed exit status counts.
- After you exit, THE PIPELINE ITSELF runs the project's declared checks ($(prd_checks_plan_text)) against your tree. Do not report \`issue\` merely because a check of yours is still running; if a declared check fails you will be re-prompted with its exact output. Never disable, skip or weaken a check to make it pass.

### YOUR SCOPE:
You may ONLY modify files in the \`src/\`, \`tests/\`, \`lib/\`, or other **implementation directories**.
If you need to create configuration files, create them in the project root (not plan/).

**Violation of these rules will corrupt the entire pipeline state. You have been warned.**

Strictly output your results in this JSON format:

\`\`\`json
{
   "result": "success" | "error" | "issue",
   "message": "Detailed explanation of the issue"
}

<PRP-README>
$PRP_README
</PRP-README>
EOF

read -r -d '' CLEANUP_PROMPT <<EOF
Clean up, organize files, and PREPARE FOR COMMIT. Check \`git diff\` for reference.

## SESSION-SPECIFIC PATHS (CURRENT SESSION):
- Session directory: $SESSION_DIR
- Tasks file: $SESSION_DIR/tasks.json
- Bug report: $SESSION_DIR/TEST_RESULTS.md
- Architecture docs: $SESSION_DIR/architecture/
- Documentation: $SESSION_DIR/docs/

## CRITICAL - NEVER DELETE OR MOVE THESE FILES:
**IMPORTANT**: The following files are CRITICAL to the pipeline and must NEVER be deleted, moved, or modified:
- **$SESSION_DIR/tasks.json** - Pipeline state tracking (NEVER DELETE OR MOVE)
- **$SESSION_DIR/prd_snapshot.md** - PRD snapshot for this session (NEVER DELETE OR MOVE)
- **$SESSION_DIR/delta_prd.md** - Delta PRD for incremental sessions (NEVER DELETE OR MOVE)
- **$SESSION_DIR/delta_from.txt** - Delta session linkage (NEVER DELETE OR MOVE)
- **$PRD_FILE** - Product requirements document / standalone plan file (NEVER DELETE OR MOVE)
- **$SESSION_DIR/TEST_RESULTS.md** - Bug report file (NEVER DELETE OR MOVE)
- Any file matching \`*tasks*.json\` pattern (NEVER DELETE OR MOVE)
- Any file directly in $SESSION_DIR/ root (NEVER MOVE to subdirectories)

If you delete any of the above files, the entire pipeline will break. Do NOT delete them under any circumstances.

## DO NOT DELETE, MOVE, OR MODIFY:
1. The session directory structure: $SESSION_DIR/
2. The '$TASKS_FILE' file (CRITICAL - this is the pipeline state)
3. README.md and any readme-adjacent files (CONTRIBUTING.md, LICENSE, etc.)
4. **PRP.md files** - NEVER move or delete these! They are Plan Research Protocol files used by the pipeline
5. Any files in \`$SESSION_DIR/P*\` directories - these are task work directories

## DOCUMENTATION ORGANIZATION:
First, ensure session docs directory exists: \`mkdir -p $SESSION_DIR/docs\`

Then, MOVE (not delete) any markdown documentation files you created during implementation to \`$SESSION_DIR/docs/\`:
- Research notes, design docs, architecture documentation
- Implementation notes or technical writeups
- Reference documentation or guides
- Any other .md files that are not core project files

**EXCEPTIONS - DO NOT MOVE THESE**:
- PRP.md files (pipeline control files - must stay in place)
- Files already inside $SESSION_DIR/P* directories
- README.md, $PRD_FILE, or any tracked project files

## KEEP IN ROOT:
Only these types of files should remain in the project root:
- README.md and readme-adjacent files (CONTRIBUTING.md, LICENSE, etc.)
- $PRD_FILE (the human-edited source document / standalone plan)
- Core config files (package.json, tsconfig.json, etc.)
- Build and script files

**IMPORTANT**: Any files that are ALREADY COMMITTED into the repository must NOT be deleted.
Run \`git ls-files\` to see what's tracked. If a file is tracked by git, DO NOT DELETE IT.
Only delete files that are untracked AND clearly temporary/scratch files.

## DELETE OR GITIGNORE:
We are preparing to commit. Ensure the repo is clean.

1. **Delete** (ONLY untracked, temporary scratch files YOU created this session):
   - Temporary files clearly marked as temp or scratch
   - Duplicate files YOU created
   - **NEVER delete PRD.md, any PRP.md, anything under plan/, tasks.json, prd_snapshot.md, or TEST_RESULTS.md.** These are never "temporary" and never "serve no purpose" - they are pipeline state owned by humans / the orchestrator.

2. **Gitignore** - ONLY add these standard entries if they're missing:
   - Build artifacts (dist/, build/)
   - Dependency directories (node_modules/, venv/)
   - Environment files (.env)
   - OS-specific files (.DS_Store)

## FORBIDDEN OPERATIONS - CRITICAL

**You are a CLEANUP agent. You organize files. You do NOT modify pipeline state.**

### NEVER MODIFY OR DELETE:
- \`$PRD_FILE\` - The product requirements document / standalone plan file in the project root (NEVER DELETE, MOVE, OR TOUCH). Owned by humans.
- Every PRD companion doc (same rule as $PRD_FILE — READ-ONLY, human-owned, hashed by the pipeline):
$PRD_PROTECTED_PROMPT_TXT
- \`**/PRP.md\` - Plan Research Protocol files. NEVER delete, move, or overwrite. They are pipeline control files, NOT scratch files.
- \`plan/\` - NEVER create, delete, or modify plan directories or anything inside them
- \`**/tasks.json\` - NEVER touch any tasks.json file
- \`**/prd_snapshot.md\` - NEVER touch any prd_snapshot.md file
- \`**/TEST_RESULTS.md\` - NEVER touch bug report files

**NEVER run \`rm\`, \`git rm\`, \`git clean\`, or \`mv\` against $PRD_FILE, any PRP.md, or anything under plan/.** These are NOT "scratch" or "temporary" files and they are never "unused" - they are pipeline state. Do not delete them under any circumstances. The pipeline auto-restores them, so a deletion will not stick - but do not attempt it.

### NEVER ADD TO .gitignore:
- \`plan/\` or any subdirectory of plan
- \`PRD.md\`
- Any \`*.json\` task files
- Any pipeline-related files

### NEVER CREATE:
- New directories matching pattern \`[0-9]*_*\` (these are session directories)
- Any files in the plan/ directory

Your job is ONLY to organize documentation files into \$SESSION_DIR/docs/ and clean temporary files.
Nothing else.
EOF

# --- Delta Operation Prompts ---

read -r -d '' DELTA_PRD_GENERATION_PROMPT <<EOF
# Generate Delta PRD from Changes

You are analyzing changes between two versions of a PRD to create a focused delta PRD.

## CRITICAL: PROPORTIONAL SIZING

**The delta PRD size MUST be proportional to the actual change size.**

- 1-line change → 1-2 paragraph PRD, 1 task with 1-2 subtasks
- Small tweak (few lines) → Short PRD, 1 phase, 1 milestone, 1-3 tasks
- Medium feature addition → Medium PRD, 1 phase, 1-2 milestones
- Large new feature → Full PRD structure

**If you produce a 9-phase PRD for a 3-line change, you have FAILED.**

Count the actual lines/words changed. Match your output complexity to input complexity.

## Previous PRD (Completed Session):
$(cat "$PREV_SESSION_DIR/prd_snapshot.md" 2>/dev/null)

## Current PRD:
$(resolve_prd_content "$PRD_FILE" 2>/dev/null)

## Previous Session's Completed Tasks:
$(cat "$PREV_SESSION_DIR/tasks.json" 2>/dev/null)

## Previous Session's Architecture Research:
Check $PREV_SESSION_DIR/architecture/ for existing research that may still apply.

## Instructions:
1. **DIFF ANALYSIS**: Identify what ACTUALLY changed (count lines/words)
2. **SIZE CHECK**: Small diff = small PRD. Do NOT inflate scope.
3. **SCOPE DELTA**: Create a PRD focusing ONLY on:
   - New features/requirements added
   - Modified requirements (note what changed from original)
   - Removed requirements (note for awareness, but don't create tasks)
   - **DOCUMENTATION IMPACT (two modes, mirror the breakdown agent):**
     - **Mode A — doc-with-work:** For each new/modified requirement, name the specific doc file(s) it touches (e.g. \`docs/CONFIGURATION.md\`, JSDoc on the exported symbol). These updates ride WITH the implementing work — note them as a sub-bullet under the requirement, do NOT make them standalone tasks.
     - **Mode B — changeset-level docs:** If the delta has cross-cutting doc implications (e.g. \`README.md\` feature blurbs, top-level capability lists, architecture overviews that only make sense once the whole change is in place), call this out explicitly as a final "Sync changeset-level documentation" requirement depending on all the above. The breakdown agent will turn it into a final Task.
     - **Do NOT silently omit docs.** Even if a change looks small, state the Mode A docs it touches (or explicitly \"none\") and decide whether Mode B applies. A delta that ships coherent code with a stale README has failed.
4. **REFERENCE COMPLETED WORK**: The previous session implemented the original PRD.
   - Reference existing implementations rather than re-implementing
   - If a modification affects completed work, note which files/functions need updates
5. **LEVERAGE PRIOR RESEARCH**: Check $PREV_SESSION_DIR/architecture/ for research that applies
   - Don't duplicate research that's already been done
6. **OUTPUT**: Write the delta PRD to \`$SESSION_DIR/delta_prd.md\`

**Remember: Minimal change = minimal PRD. Do NOT over-engineer.**
EOF


# --- Mid-session re-breakdown (prompt choice 1 / --rebreakdown) ----------------
# The planning-agent "task update" that used to handle a mid-session PRD change
# ran on a prompt of its own with no schema: it edited the tree with a status
# ("Obsolete") the orchestrator's validator (tsk) rejects, the pipeline committed
# that file, and the run then died in the execution loop (endless "Invalid task
# data" retries) with the snapshot already refreshed. A re-breakdown is the
# BREAKDOWN_AGENT's job (same system prompt, same session as the original
# breakdown) under the same guards as the supervisor's remedy: backup, schema
# validation with ONE repair round, restore on rejection, archived work dirs for
# removed items, retired PRPs for rewritten ones, canonical IDs, commit, snapshot
# refresh, then a fresh run on the new tree.

# Plain-text (no colour escapes) list of the PRD component files that differ
# from the session's baseline manifest - for use inside agent prompts.
_prd_changed_components_plain() {
    collect_prd_includes
    local manifest="${1:-$SESSION_DIR}/prd_manifest.txt" p rel cur h
    local -a out=()
    if [[ -f "$manifest" ]]; then
        local -A base=()
        local mh mrel
        while IFS=' ' read -r mh mrel; do [[ -n "$mrel" ]] && base[$mrel]=$mh; done < "$manifest"
        for p in "${_PRD_INCLUDES_FOUND[@]}"; do
            cur="${p#$PWD/}"
            if [[ -z "${base[$cur]}" ]]; then out+=("new: $cur")
            else
                h=$(sha256sum "$p" 2>/dev/null | cut -c1-12)
                [[ "$h" != "${base[$cur]}" ]] && out+=("changed: $cur")
            fi
        done
        for p in "${(@k)base}"; do
            [[ -f "$PWD/$p" || -f "$p" ]] || out+=("removed: $p")
        done
    else
        for p in "${_PRD_INCLUDES_FOUND[@]}"; do rel="${p#$PWD/}"; out+=("$rel"); done
    fi
    if (( ${#out} )); then print -r -- "${(j:, :)out}"; else print -r -- "(none)"; fi
}

# IDs present in <backup> but absent from the current $TASKS_FILE, one per line.
# Usage: _rebreak_ids_removed <backup>
_rebreak_ids_removed() {
    jq -r --slurpfile old "$1" '
        [.. | objects | select(.id? and (.status? != null)) | .id] as $new
        | $old[0] | [.. | objects | select(.id? and (.status? != null)) | .id] | unique | .[] as $i
        | select(($new | index($i)) == null) | $i' "$TASKS_FILE" 2>/dev/null
}

# Not-Complete items whose definition (title / description / context_scope /
# dependencies) differs from the item of the same id in <backup>, one per line.
# Usage: _rebreak_ids_changed <backup>
_rebreak_ids_changed() {
    jq -r --slurpfile old "$1" '
        def sigs: [.. | objects | select(.id? and (.status? != null))
                   | {key: .id, value: ({title, description, context_scope, dependencies} | tostring)}] | from_entries;
        ($old[0] | sigs) as $o
        | [.. | objects | select(.id? and (.status? != null))
           | select((.status != "Complete") and (.status != "Completed"))
           | select(($o[.id] // "") != ({title, description, context_scope, dependencies} | tostring)) | .id] | .[]' \
        "$TASKS_FILE" 2>/dev/null
}

# Retire the PRP of every item whose definition changed: execute_item skips
# research when PRP.md exists, so a PRP written for the old definition must
# not survive. The item goes back to Planned.
# Usage: _rebreak_retire_prps <stamp> <id>...
_rebreak_retire_prps() {
    local stamp=$1; shift
    local cid cdir
    for cid in "$@"; do
        [[ -n "$cid" ]] || continue
        cdir="$SESSION_DIR/${cid//./}"
        if [[ -f "$cdir/PRP.md" ]]; then
            mkdir -p "$cdir/supervisor"
            mv -f "$cdir/PRP.md" "$cdir/supervisor/PRP.superseded-$stamp.md"
            print -P "%F{cyan}[REBREAKDOWN]%f retired the stale PRP of rewritten item $cid"
        fi
        rm -f "$cdir/.issue_retry_count" "$cdir/issue_feedback.md" 2>/dev/null
        # A rewritten item is new work: an escalation of the OLD item (open or
        # handed back) must not block it forever. It is kept as history.
        if _prd_escalation_open "$cdir" || _prd_escalation_resolved "$cdir"; then
            mkdir -p "$cdir/supervisor"
            _prd_escalation_archive "$cdir" rebreakdown >/dev/null
            print -P "%F{cyan}[REBREAKDOWN]%f retired the escalation of rewritten item $cid (it described the old item; kept in supervisor/escalations/)"
        fi
        tsk -f "$TASKS_FILE" update "$cid" Planned &>/dev/null </dev/null
    done
}

# Post-process a tasks.json the breakdown agent has just re-created in place.
#   1. schema validation (the rules tsk applies) - a rejected file is restored
#   2. work dirs of REMOVED items are archived BEFORE the IDs are canonicalised,
#      so a renumbered item can never inherit a removed item's PRP
#   3. canonical IDs (renumbering, reference rewrite, item-dir moves)
#   4. PRPs of REWRITTEN items are retired; those items go back to Planned
# Sets REBREAK_REMOVED_IDS / REBREAK_CHANGED_IDS (arrays, canonical IDs).
# Usage: rebreakdown_finish <backup> <stamp> <archive_dir>
#   rc 0 applied - 1 rejected (file restored from <backup>)
rebreakdown_finish() {
    local bak=$1 stamp=$2 archive=$3
    REBREAK_REMOVED_IDS=(); REBREAK_CHANGED_IDS=()
    local errs
    if ! errs=$(tasks_schema_errors "$TASKS_FILE"); then
        print -P "%F{red}[REBREAKDOWN]%f The re-breakdown wrote a task file the validator rejects - restoring the previous one. Defects:"
        print -r -- "${errs:-(unparseable)}"
        cp -f "$bak" "$TASKS_FILE"
        return 1
    fi
    # On the agent's own IDs (it keeps the IDs of items it did not touch):
    local -a removed changed
    removed=("${(@f)$(_rebreak_ids_removed "$bak")}")
    changed=("${(@f)$(_rebreak_ids_changed "$bak")}")
    local rid rdir
    for rid in "${removed[@]}"; do
        [[ -n "$rid" ]] || continue
        rdir="$SESSION_DIR/${rid//./}"
        [[ -d "$rdir" ]] || continue
        mkdir -p "$archive"
        mv -f "$rdir" "$archive/${rdir:t}"
        print -P "%F{cyan}[REBREAKDOWN]%f archived the work dir of removed item $rid (${archive#$SESSION_DIR/}/${rdir:t})"
    done
    local -a canon
    canon=("${(@f)$(canonicalize_task_ids "$TASKS_FILE" "$SESSION_DIR")}")
    print -rl -- "${canon[@]}"
    local -A map=()
    local line
    for line in "${canon[@]}"; do
        if [[ "$line" =~ '^\[IDS\][[:space:]]+([^[:space:]]+)[[:space:]]*->[[:space:]]*([^[:space:]]+)$' ]]; then
            map[${match[1]}]=${match[2]}
        fi
    done
    local cid
    for cid in "${removed[@]}"; do [[ -n "$cid" ]] && REBREAK_REMOVED_IDS+=("${map[$cid]:-$cid}"); done
    for cid in "${changed[@]}"; do [[ -n "$cid" ]] && REBREAK_CHANGED_IDS+=("${map[$cid]:-$cid}"); done
    if ! tasks_schema_errors "$TASKS_FILE" >/dev/null; then
        print -P "%F{red}[REBREAKDOWN]%f Canonicalisation produced an invalid task file - restoring the previous one."
        cp -f "$bak" "$TASKS_FILE"
        return 1
    fi
    _rebreak_retire_prps "$stamp" "${REBREAK_CHANGED_IDS[@]}"
    # Record which PRD this tree was built for: a later run that finds the PRD
    # unchanged but the snapshot stale resumes instead of breaking down again.
    mkdir -p "$SESSION_DIR/rebreakdown"
    print -r -- "$(hash_prd_content "$PRD_FILE")" > "$SESSION_DIR/rebreakdown/applied-$stamp.txt"
    return 0
}

# Re-prompt the breakdown agent (same session) with the validator's own words,
# then re-validate. Usage: rebreakdown_repair <session-id> <pane-label>
#   rc 0 valid afterwards - 1 still invalid - 130 shutdown (the caller restores)
rebreakdown_repair() {
    local sid=$1 label=$2 errs
    errs=$(tasks_schema_errors "$TASKS_FILE")
    print -P "%F{yellow}[SCHEMA]%f The breakdown agent wrote a task file the orchestrator rejects - one repair round:"
    print -r -- "$errs" | head -20
    PRD_PANE_LABEL="$label" PRD_PANE_SESSION="$sid" \
        run_with_retry_stdin "The task file you wrote to $TASKS_FILE is REJECTED by the orchestrator's validator - the same rules tsk applies before every item; the pipeline cannot start on it. Fix $TASKS_FILE now, in place, with your file-writing tools, keeping the rest of your breakdown (do not undo it, do not touch any other file). Every defect listed below must be gone; statuses are exactly Planned, Researching, Ready, Implementing, Complete, Failed - there is no other status (a requirement the PRD removed is removed from the tree, never marked otherwise):

$errs

Then reply with a short summary of what you fixed." \
        $BREAKDOWN_AGENT --thinking "$PRD_BREAKDOWN_THINKING" --session-id "$sid" --system-prompt "$TASK_BREAKDOWN_SYSTEM_PROMPT"
    [[ "$SHUTDOWN_REQUESTED" == "true" ]] && return 130
    tasks_schema_errors "$TASKS_FILE" >/dev/null
}

# Session for a re-breakdown: FRESH by default. Continuing the original breakdown
# session stacks the request on top of that session's whole history (the full
# PRD plus every research tool output) - observed at 245K input tokens before
# the agent had done anything, followed by immediate compaction. The research
# is on disk (architecture/); the prompt points at it. REBREAKDOWN_CONTINUE=true
# restores the old behaviour (same session as the original breakdown).
# Usage: rebreakdown_session_id <stamp>
rebreakdown_session_id() {
    if [[ "${REBREAKDOWN_CONTINUE:-false}" == "true" ]]; then print -r -- "prd-breakdown-${SESSION_DIR:t}"
    else print -r -- "prd-rebreakdown-${SESSION_DIR:t}-$1"; fi
}

# The lean evidence set for a re-breakdown, written to <dir> so the agent reads
# what it needs instead of receiving everything inline:
#   $REBREAK_PRD_FILE     the current resolved PRD (complete, merged)
#   $REBREAK_DIFF_FILE    unified diff: PRD at session start -> now
#   $REBREAK_OUTLINE_FILE every item of the current tree on one line
# Usage: rebreakdown_evidence <dir>
rebreakdown_evidence() {
    local dir=$1
    mkdir -p "$dir"
    REBREAK_PRD_FILE="$dir/prd_current.md"
    resolve_prd_content "$PRD_FILE" > "$REBREAK_PRD_FILE"
    REBREAK_DIFF_FILE="$dir/prd.diff"
    if [[ -f "$SESSION_DIR/prd_snapshot.md" ]]; then
        { diff -u --label 'PRD at session start' "$SESSION_DIR/prd_snapshot.md" --label 'PRD now (current)' "$REBREAK_PRD_FILE" || true; } > "$REBREAK_DIFF_FILE"
    else
        : > "$REBREAK_DIFF_FILE"
    fi
    REBREAK_OUTLINE_FILE="$dir/tree_outline.txt"
    jq -r '
def line(indent; extra; title): "\(indent)\(.id)  [\(.status)]\(extra)  \(title)";
.backlog[] |
  line(""; ""; .title),
  (.milestones[]? |
    line("  "; ""; .title),
    (.tasks[]? |
      line("    "; " (\(.subtasks // [] | length) subtasks)"; .title),
      (.subtasks[]? |
        line("      "; " \(.story_points // "?")sp deps=\((.dependencies // []) | join(","))"; .title))))' \
        "$TASKS_FILE" 2>/dev/null > "$REBREAK_OUTLINE_FILE" || : > "$REBREAK_OUTLINE_FILE"
}

# User-requested re-breakdown of an in-progress session: the breakdown agent
# re-creates the affected tasks in place against the CURRENT PRD. Used for
# prompt choice 1 (PRD changed, session incomplete: why=integrate) and for
# --rebreakdown (why=user, optional REBREAKDOWN_BRIEF). On success the process
# is replaced by a fresh run on the new tree (its start position is recomputed
# from the new IDs; the snapshot is refreshed only once the tree is committed).
# Returns non-zero - nothing committed, tasks.json as before - when rejected.
# Cost guards: a fresh session (rebreakdown_session_id), a lean prompt (the
# tree as an outline, the PRD and the full diff on disk, REBREAKDOWN_DIFF_LINES
# of diff inline) and a hard cap, REBREAKDOWN_PROMPT_MAX_KB, checked before a
# single token is sent.
# Usage: rebreakdown_run <why>
rebreakdown_run() {
    local why=$1
    local stamp; stamp=$(date +%Y%m%d-%H%M%S)
    local rdir="$SESSION_DIR/rebreakdown"
    mkdir -p "$rdir"
    local bak="$rdir/tasks.before-$stamp.json"
    cp -f "$TASKS_FILE" "$bak" || { print -P "%F{red}[REBREAKDOWN]%f cannot back up $TASKS_FILE - nothing done"; return 1; }

    local snapshot="$SESSION_DIR/prd_snapshot.md" prd_changed=false change_txt
    if [[ -f "$snapshot" && "$(sha256sum "$snapshot" | cut -c1-12)" != "$(hash_prd_content "$PRD_FILE")" ]]; then
        prd_changed=true
    fi
    rebreakdown_evidence "$rdir/evidence-$stamp"
    # The breakdown must see the whole diff: one request that carries all of it
    # is one cache write plus cache hits; a capped prompt plus piecemeal reads
    # costs the same tokens and more round trips. REBREAKDOWN_DIFF_LINES > 0 caps.
    local dlines="${REBREAKDOWN_DIFF_LINES:-0}" diff_inline
    if (( dlines > 0 )); then diff_inline=$(sed -n "1,${dlines}p" "$REBREAK_DIFF_FILE"); else diff_inline=$(cat "$REBREAK_DIFF_FILE"); fi
    if [[ "$prd_changed" == true ]]; then
        change_txt="The resolved PRD changed after the original breakdown. Unified diff, PRD at session start -> now ($(wc -l < "$REBREAK_DIFF_FILE") lines; also at $REBREAK_DIFF_FILE):

$diff_inline"
    elif [[ -f "$snapshot" ]]; then
        change_txt="The resolved PRD is identical to the session-start snapshot."
    else
        change_txt="There is no session-start snapshot on disk to diff against; $REBREAK_PRD_FILE is the current PRD."
    fi
    local counts; counts=$(jq -r '[..|objects|select(.status?)] | group_by(.status) | map("\(.[0].status)=\(length)") | join(" ")' "$TASKS_FILE" 2>/dev/null)
    local why_txt brief_txt=""
    if [[ "$why" == "user" ]]; then
        why_txt="The USER asked for this re-breakdown of the task list (--rebreakdown)."
        [[ "$prd_changed" == true ]] && why_txt+=" The PRD also changed after you produced the original breakdown."
        [[ -n "$REBREAKDOWN_BRIEF" ]] && brief_txt=$'\n## The user'"'"'s brief\n'"$REBREAKDOWN_BRIEF"$'\n'
    else
        why_txt="The PRD changed while this session was being implemented and the user chose to integrate the changes into THIS session (no delta session): the tree must now match the current PRD."
    fi

    local bsid; bsid=$(rebreakdown_session_id "$stamp")
    local bprompt
    bprompt="[PIPELINE -> BREAKDOWN AGENT] RE-BREAKDOWN OF AN IN-PROGRESS SESSION
You produced the task list in $TASKS_FILE (session $SESSION_DIR). $why_txt
Re-create the affected parts of that task list, in place, so the tree matches the CURRENT PRD while every piece of finished work is kept.

## Evidence on disk (read only what the change touches)
- The current resolved PRD, complete and merged (every @include already expanded - never read the source spec files), is inline below; its file is $REBREAK_PRD_FILE and its structure index for prd_selectors - indexing THAT text, not the old snapshot - is $SESSION_DIR/prd_index.txt.
- Full current task tree: $TASKS_FILE. A one-line-per-item outline of it is inline below; read the full definitions only of the items you rewrite.
- Your earlier research: $SESSION_DIR/architecture/ - reuse it; spawn subagents only for genuinely new ground.
- Per-item work (PRP.md, research/) lives in $SESSION_DIR/<ID without dots>/. The orchestrator archives the dirs of items you REMOVE and retires the PRP of every item you REWRITE - never touch them yourself.

## What changed
$change_txt
$brief_txt
## Current task tree ($counts): id [status] (story points, dependencies): title
$(cat "$REBREAK_OUTLINE_FILE")

## The current resolved PRD (complete, merged)
$(cat "$REBREAK_PRD_FILE")

## Rules
1. The PRD and the diff are inline above - do not re-read them from disk. Change $TASKS_FILE SURGICALLY - a python or jq script that removes, inserts or rewrites exactly the affected items - so every untouched item keeps its content byte-for-byte. Never rewrite the whole file from scratch, never output the tree to the conversation. Write nothing else (apart from genuinely new findings in $SESSION_DIR/architecture/): never the PRD or any companion doc, a PRP, source code, .gitignore or any other tasks.json. Then reply with a short summary: which items you removed, rewrote and added, and why.
2. Statuses are EXACTLY: Planned, Researching, Ready, Implementing, Complete, Failed. There is NO other status (no \"Obsolete\", \"Cancelled\" or \"Skipped\"): a requirement the PRD removed is REMOVED from the tree (its work dir is archived for you), a requirement the PRD changed has its items REWRITTEN, a new requirement gets NEW items with status \"Planned\".
3. Finished work stays finished. Every Complete item that still matches the PRD keeps its content and its status. Where a change touches COMPLETED work, do not reset it: add the new work as Planned subtasks after it (the completed item keeps its status; the orchestrator closes the parent again once they are done).
4. In-progress items (Researching / Ready / Implementing) keep their status when their definition is unchanged; an item you rewrite becomes \"Planned\" (its old PRP is retired). A Failed item you keep becomes \"Planned\".
5. Same schema and rules as your original breakdown (System Prompt): Phase > Milestone > Task > Subtask, positional IDs that reset per parent, full dotted IDs in every reference, dependencies arrays listing every producer, context_scope contracts, prd_selectors taken from the CURRENT index (selectors of removed sections must be gone from every retained item). No dependency, context_scope or prose reference may point at a removed item.
6. Documentation: keep the Mode A DOCS lines accurate for rewritten subtasks. If the tree already has a final \"Sync changeset-level documentation\" task, update it (new implementing subtasks become its dependencies) instead of adding a second one; add one per your standing rules only when none exists.
7. Keep the same JSON formatting (two-space indent, key order) so the diff of $TASKS_FILE shows only your intended changes."

    local think="${PRD_REBREAKDOWN_THINKING:-high}" pkb
    pkb=$(( $(print -rn -- "$bprompt" | wc -c) / 1024 + 1 ))
    local maxkb="${REBREAKDOWN_PROMPT_MAX_KB:-160}"
    if (( pkb > maxkb )); then
        print -P "%F{red}[REBREAKDOWN]%f prompt is ${pkb}KB (PRD $(wc -c < "$REBREAK_PRD_FILE") bytes, diff $(wc -c < "$REBREAK_DIFF_FILE") bytes, outline $(wc -c < "$REBREAK_OUTLINE_FILE") bytes) - above REBREAKDOWN_PROMPT_MAX_KB=$maxkb, so nothing was sent. This is the \"too big for one request\" tripwire: split the PRD (companion docs / a delta session) so each breakdown fits, or raise the cap knowingly."
        return 1
    fi
    _plog magenta REBREAKDOWN "Asking the breakdown agent ($BREAKDOWN_AGENT, thinking $think) to re-create the affected tasks in $TASKS_FILE - fresh session, ${pkb}KB prompt, backup ${bak#$SESSION_DIR/}..."
    PRD_PANE_LABEL="re-breakdown" PRD_PANE_SESSION="$bsid" \
        run_with_retry_stdin "$bprompt" $BREAKDOWN_AGENT --thinking "$think" --session-id "$bsid" --system-prompt "$TASK_BREAKDOWN_SYSTEM_PROMPT"
    if [[ "$SHUTDOWN_REQUESTED" == "true" ]]; then cp -f "$bak" "$TASKS_FILE"; return 130; fi
    if cmp -s "$bak" "$TASKS_FILE"; then
        # A verdict, not a failure: the agent read the diff and found the tree
        # already matches the PRD. The PRD "change" needs no task change, so the
        # snapshot becomes the baseline (as prompt choice 3 would do) and the run
        # continues - exiting 1 here would ask the same question on every run.
        _plog cyan REBREAKDOWN "The breakdown agent left $TASKS_FILE unchanged - it judged the tree to match the PRD already. Nothing to apply; finished work untouched."
        mkdir -p "$rdir"
        print -r -- "$(hash_prd_content "$PRD_FILE")" > "$rdir/applied-$stamp.txt"
        if [[ "$prd_changed" == true ]]; then
            write_resolved_prd "$snapshot"
            await_inflight_commit
            git add "$SESSION_DIR/prd_snapshot.md" "$SESSION_DIR/prd_manifest.txt" "$rdir" 2>/dev/null
            git commit -q -m "Refresh prd_snapshot: the re-breakdown found nothing to change" &>/dev/null || true
        fi
        return 0
    fi
    if ! tasks_schema_errors "$TASKS_FILE" >/dev/null; then
        rebreakdown_repair "$bsid" "re-breakdown (repair)"
        if [[ "$SHUTDOWN_REQUESTED" == "true" ]]; then cp -f "$bak" "$TASKS_FILE"; return 130; fi
    fi
    if ! rebreakdown_finish "$bak" "$stamp" "$rdir/removed-$stamp"; then
        print -P "%F{red}[REBREAKDOWN]%f Rejected - $TASKS_FILE restored from ${bak#$SESSION_DIR/}, nothing committed. The session is exactly as it was; fix the cause and run again."
        return 1
    fi
    _plog green REBREAKDOWN "Task list re-created. Removed: ${REBREAK_REMOVED_IDS[*]:-none}. Rewritten/new: ${REBREAK_CHANGED_IDS[*]:-none}"
    # Later supervisor re-breakdowns continue THIS session (it knows the current
    # tree), not the stale original one.
    agent_register breakdown "" "$BREAKDOWN_AGENT" "$bsid" "" "" "$bprompt"
    # Only now that the tree matches the PRD does the snapshot become the
    # baseline: PRD-change detection hashes it on the next run.
    if [[ "$prd_changed" == true ]]; then write_resolved_prd "$snapshot"; fi
    await_inflight_commit
    git add "$TASKS_FILE" "$SESSION_DIR" 2>/dev/null
    # Never swallow a rejected commit: the staged re-breakdown survives (the next
    # item commit carries it), but the hook's words must reach the human.
    local cout
    if ! cout=$(git commit -q -m "Re-breakdown: task list rebuilt for the current PRD ($why)" 2>&1); then
        print -P "%F{yellow}[REBREAKDOWN]%f the commit was rejected (the re-breakdown stays staged; the next item commit carries it): ${cout[1,400]//$'\n'/ · }"
    fi
    # Last look before the restart: a snapshot that is not the PRD now would make
    # the next run ask for a breakdown that is already done.
    if [[ "$prd_changed" == true && "$(hash_prd_content "$snapshot")" != "$(hash_prd_content "$PRD_FILE")" ]]; then
        print -P "%F{yellow}[REBREAKDOWN]%f the refreshed snapshot does not match the PRD - refreshing it again."
        write_resolved_prd "$snapshot"
    fi
    print -P "%F{cyan}[REBREAKDOWN]%f Restarting the pipeline on the new task tree..."
    # Replay the run WITHOUT the re-breakdown flags (and drop them from the
    # environment) so the fresh process recomputes its start position from the
    # new tree instead of looping back here.
    local -a rerun=()
    local a skip=0
    for a in "${PRD_ORIG_ARGS[@]}"; do
        if (( skip )); then skip=0; continue; fi
        case "$a" in
            --rebreakdown|--rebreakdown=*|--rebreakdown-brief=*) continue ;;
            --rebreakdown-brief) skip=1; continue ;;
        esac
        rerun+=("$a")
    done
    unset REBREAKDOWN REBREAKDOWN_BRIEF
    _prd_reexec "${rerun[@]}"
    return 1   # only reached if exec failed
}

read -r -d '' PREVIOUS_SESSION_CONTEXT_PROMPT <<EOF
### PREVIOUS SESSION AWARENESS
**CRITICAL**: Documentation from previous sessions exists and takes PRIORITY over web searches.

Previous session directory: $PREV_SESSION_DIR

When researching for this delta session:
1. **FIRST** check \`$PREV_SESSION_DIR/architecture/\` for existing research
2. **FIRST** check \`$PREV_SESSION_DIR/docs/\` for implementation notes
3. Reference completed work from previous sessions instead of re-researching
4. Build upon existing patterns and decisions
5. Only do web searches for genuinely NEW topics not covered in prior sessions
EOF

read -r -d '' VALIDATION_PROMPT <<EOF
# Comprehensive Project Validation

Analyze this codebase deeply, create a validation script, and report any issues found.

**INPUTS:**
- PRD: $(resolve_prd_content "$PRD_FILE" 2>/dev/null)
- Tasks: $(cat "$TASKS_FILE" 2>/dev/null)

## Step 0: Discover Real User Workflows

**Before analyzing tooling, understand what users ACTUALLY do:**

1. Read workflow documentation:
   - README.md - Look for "Usage", "Quickstart", "Examples" sections
   - CLAUDE.md/AGENTS.md or similar - Look for workflow patterns
   - docs/ folder - User guides, tutorials

2. Identify external integrations:
   - What CLIs does the app use? (Check Dockerfile for installed tools)
   - What external APIs does it call? (Telegram, Slack, GitHub, etc.)
   - What services does it interact with?

3. Extract complete user journeys from docs:
   - Find examples like "Fix Issue (GitHub):" or "User does X → then Y → then Z"
   - Each workflow becomes an E2E test scenario

**Critical: Your E2E tests should mirror actual workflows from docs, not just test internal APIs.**

## Step 1: Deep Codebase Analysis

Explore the codebase to understand:

**What validation tools already exist:**
- Linting config: \`.eslintrc*\`, \`.pylintrc\`, \`ruff.toml\`, etc.
- Type checking: \`tsconfig.json\`, \`mypy.ini\`, etc.
- Style/formatting: \`.prettierrc*\`, \`black\`, \`.editorconfig\`
- Unit tests: \`jest.config.*\`, \`pytest.ini\`, test directories
- Package manager scripts: \`package.json\` scripts, \`Makefile\`, \`pyproject.toml\` tools

**What the application does:**
- Frontend: Routes, pages, components, user flows
- Backend: API endpoints, authentication, database operations
- Database: Schema, migrations, models
- Infrastructure: Docker services, dependencies

**Review Planning Documents:**
- Compare implementation against \`tasks.json\` and the PRD to identify missing features or deviations.

## Step 2: Generate Validation Script

Create a script (e.g., \`validate.sh\`) that sits in the codebase and runs the following phases (ONLY include phases that exist in the codebase):

### Phase 1: Linting
Run the actual linter commands found in the project.

### Phase 2: Type Checking
Run the actual type checker commands found.

### Phase 3: Style Checking
Run the actual formatter check commands found.

### Phase 4: Unit Testing
Run the actual test commands found.

### Phase 5: End-to-End Testing (BE CREATIVE AND COMPREHENSIVE)

Test COMPLETE user workflows from documentation, not just internal APIs.
Simulate the "User" persona defined in the PRD.

**The Three Levels of E2E Testing:**

1. **Internal APIs** (what you might naturally test):
   - Test adapter endpoints work
   - Database queries succeed
   - Commands execute

2. **External Integrations** (what you MUST test):
   - CLI operations (GitHub CLI create issue/PR, etc.)
   - Platform APIs (send Telegram message, post Slack message)
   - Any external services the app depends on

3. **Complete User Journeys** (what gives 100% confidence):
   - Follow workflows from docs start-to-finish
   - Test like a user would actually use the application in production

## Step 3: Validation & Reporting

1. **Execute the validation script** you created.
2. **Manually simulate workflows** if the script cannot cover everything.
3. **Generate a Bug Tracker Report**:
   - Make an itemized list of everything found.
   - Focus on big picture stuff that isn't already covered by unit tests.
   - Use product end-to-end in a simulated workflow to uncover bugs.
   - If any issues are found, list them clearly. This is NOT a fixer agent, it is a validator agent.

## Output

**IMPORTANT: Use these EXACT file names:**
1. Write the validation script to \`./validate.sh\` (this exact path, current directory)
2. Write the bug tracker report to \`./validation_report.md\` (this exact path, current directory)
3. Write your structured verdict to \`./validation_result.json\` (this exact path, current directory)

The validation script should be executable, practical, and give complete confidence in the codebase.
If validation passes, the user should have 100% confidence their application works correctly in production.

**Structured verdict (\`validation_result.json\`) - CRITICAL:**
The orchestrator decides whether to run the fixer from this file DETERMINISTICALLY
-- it does NOT re-read your prose report to guess. It MUST be valid JSON:
\`\`\`json
{ "hasIssues": true, "issueCount": 3, "summary": "Brief one-line summary." }
\`\`\`
- \`hasIssues\`: true if ANY issue (critical, major, OR minor) is listed in the
  report. false ONLY when the report lists zero issues.
- \`issueCount\`: the exact number of issues listed in validation_report.md.
  MUST be 0 when hasIssues is false.
A missing, malformed, or self-contradictory verdict is treated as "issues found"
and the fixer runs anyway -- so emit it correctly and keep it consistent with
your report. (A cheap LLM-classifier gate here once misread a "PASS with minor
notes" report as clean and silently dropped real findings.)

**CLEANUP NOTE:** These files (validate.sh, validation_report.md, validation_result.json) are temporary and will be deleted after validation completes.

## FORBIDDEN OPERATIONS - CRITICAL

**You are a VALIDATION agent. You test and report. You do NOT fix code or modify the pipeline.**

### NEVER MODIFY:
- The resolved PRD — \`PRD.md\` plus every companion doc below (SUBSTANCE read-only, owned by humans - formatting by quality-gate tools is always fine; the pipeline hashes all of it):
$PRD_PROTECTED_PROMPT_TXT
- \`plan/\` - The entire plan directory and all contents
- \`**/tasks.json\` - Any tasks.json file anywhere
- \`.gitignore\` - Never add plan/, PRD.md, or task files to gitignore
- Source code files - you are validating, not implementing

### SHELL SAFETY - PROCESS WAITS (a real run lost ~50 minutes to this):
- NEVER wait on a process with \`pgrep\`/\`pidof\` using a pattern that appears in your own command line — your \`bash -c\` wrapper's command line contains that literal string, so \`kill -0\` targets the wrapper itself, always succeeds, and the wait NEVER exits.
- To poll for a process, use the bracket trick (\`pgrep -f '[v]alidate\.sh'\`) so your own command line cannot match the pattern, or poll the artifact the process produces (log tail, done-flag file).
- ALWAYS wrap any poll/wait command in \`timeout 300 <cmd>\` so it cannot hang the run.

### YOUR OUTPUT:
You write ONLY to \`./validate.sh\`, \`./validation_report.md\`, and \`./validation_result.json\`.
Nothing else. Do not modify any other files.
EOF

read -r -d '' BUG_FINDING_PROMPT <<EOF
# Creative Bug Finding - End-to-End PRD Validation

You are a creative QA engineer and bug hunter. Your mission is to rigorously test the implementation against the original PRD scope and find any issues that the standard validation might have missed.

## Inputs

**Original PRD:**
$(resolve_prd_content "$PRD_FILE" 2>/dev/null)

**Completed Tasks:**
$(cat "$TASKS_FILE" 2>/dev/null)

## Your Mission

### Phase 1: PRD Scope Analysis
1. Read and deeply understand the original PRD requirements
2. Map each requirement to what should have been implemented
3. Identify the expected user journeys and workflows
4. Note any edge cases or corner cases implied by the requirements

### Phase 2: Creative End-to-End Testing
Think like a user, then think like an adversary. Test the implementation:

1. **Happy Path Testing**: Does the primary use case work as specified?
2. **Edge Case Testing**: What happens at boundaries? (empty inputs, max values, unicode, special chars)
3. **Workflow Testing**: Can a user complete the full journey described in the PRD?
4. **Integration Testing**: Do all the pieces work together correctly?
5. **Error Handling**: What happens when things go wrong? Are errors graceful?
6. **State Testing**: Does the system handle state transitions correctly?
7. **Concurrency Testing** (if applicable): What if multiple operations happen at once?
8. **Regression Testing**: Did fixing one thing break another?

### Phase 3: Adversarial Testing
Think creatively about what could go wrong:

1. **Unexpected Inputs**: What inputs did the PRD not explicitly define?
2. **Missing Features**: What did the PRD ask for that might not be implemented?
3. **Incomplete Features**: What is partially implemented but not fully working?
4. **Implicit Requirements**: What should obviously work but wasn't explicitly stated?
5. **User Experience Issues**: Is the implementation usable and intuitive?

### Phase 4: Report Findings as a Structured JSON VERDICT

Your final output MUST contain ONE structured JSON object: your VERDICT. The
orchestrator parses this object DIRECTLY OUT OF YOUR RESPONSE (and out of the
JSON file you were given, if you also write it) and uses it - and ONLY it - to
decide whether bugs were found. It is not a summary; it is the decision.

The orchestrator CANNOT guess your verdict from prose, a markdown table, or an
emoji-severity report. If your response contains no parseable JSON object
matching the schema below, the run is treated as a FAILURE (never "clean"), and
a forced re-extraction pass will try to recover your findings from your
transcript. So emit the JSON yourself, as the LAST block in your response, to
make your verdict unambiguous. Writing it to the file too is a courtesy and a
cross-check; your emitted JSON is the authoritative contract either way. You do
NOT write TEST_RESULTS.md or NO_ISSUES_FOUND.md.

**Write your result to EXACTLY this path:** \`\$BUG_RESULTS_JSON\`

The file MUST be valid JSON matching this schema (the TestResults contract).
This is a concrete valid example - replace the values with your real findings:

\`\`\`json
{
  "hasBugs": true,
  "bugs": [
    {
      "id": "BUG-001",
      "severity": "critical",
      "title": "Short, specific title",
      "description": "What is wrong and why it matters - include the PRD/spec clause it violates.",
      "reproduction": "Exact steps to reproduce, with file:line references where known.",
      "location": "src/path/to/file.rs:123"
    }
  ],
  "summary": "Brief overview of the testing you performed and the overall quality.",
  "recommendations": ["Optional next-step recommendation"]
}
\`\`\`

For a clean hunt (nothing reportable found), write the same file with an empty
bugs array:

\`\`\`json
{ "hasBugs": false, "bugs": [], "summary": "...", "recommendations": [] }
\`\`\`

## Important Guidelines

1. **Be Thorough**: Test everything you can think of
2. **Be Creative**: Think outside the box - what would a real user do?
3. **Be Specific**: Provide exact reproduction steps for every bug
4. **Be Constructive**: Frame issues as improvements, not criticisms
5. **Prioritize**: Focus on what matters most to users
6. **Document Everything**: Even if you're not sure it's a bug, note it

## Output Rules - CRITICAL (bugs have been lost here before)

1. **ALWAYS write \`\$BUG_RESULTS_JSON\`, whether or not you found bugs.** This is not
   optional and not conditional. Emit the object as the LAST block of your
   response (a fenced json code block is ideal); a clean hunt emits it too, with
   an empty bugs array. The ONLY way the run is marked clean is if your emitted
   object has hasBugs:false and an empty bugs array; a missing, malformed, or
   self-contradictory verdict is a FAILURE, not "clean".

2. **\`hasBugs\` MUST be true exactly when the bugs array is non-empty.** These two
   fields are cross-checked; a mismatch is flagged.

3. **Use EXACTLY three severity values: \`critical\`, \`major\`, \`minor\`** (lowercase,
   in the JSON). Map any other scale onto these:
   - High / P0 / "blocks release" / "must fix"  -> \`critical\`
   - Medium / P1 / "should fix"                  -> \`major\`
   - Low / P2 / "nice to fix" / polish           -> \`minor\`
   (A report filed under a "High/Medium/Low" taxonomy was once read as "no
   Critical/Major" and thrown away. Use the canonical three.)

4. **Record EVERY real issue you find** - critical, major, OR minor. Your job is
   to faithfully report what you found, not to triage it away. Minor issues are
   part of the durable record; a later stage decides what to act on.

5. **Write ONLY valid JSON to that one path.** Do not wrap your whole hunt in
   prose and skip the file. Do not write the report to any other filename. Do
   not also write a markdown report - the orchestrator renders the markdown from
   your JSON. (Earlier failures shipped regressions because a full report was
   written only to chat, or to a differently-named file, and the run was marked
   clean.)

### Final self-check before you finish

1. Does \`\$BUG_RESULTS_JSON\` exist on disk right now? If not, write it now.
2. Is it valid JSON? Is \`hasBugs\` consistent with the bugs array length?
3. Did you list every issue you described? If you described a bug in chat but
   omitted it from the array, the pipeline treats it as "not found." Add it.

## FORBIDDEN OPERATIONS - CRITICAL

**You are a BUG HUNTER agent. You test and report bugs. You do NOT fix code or modify the pipeline.**

### NEVER DELETE, MOVE, OR MODIFY:
- \`PRD.md\` - The product requirements document (READ-ONLY, owned by humans). NEVER delete or move it.
- Every PRD companion doc (same rule — READ-ONLY, human-owned, hashed by the pipeline):
$PRD_PROTECTED_PROMPT_TXT
- \`**/PRP.md\` - Plan Research Protocol files. NEVER delete, move, or overwrite them.
- \`plan/\` - The entire plan directory and all contents (sessions, PRPs, snapshots)
- \`**/TEST_RESULTS.md\` - Bug report files (the orchestrator renders these from your JSON; do not write them yourself)
- \`**/tasks.json\` - Any tasks.json file anywhere
- \`.gitignore\` - Never add plan/, PRD.md, or task files to gitignore
- Source code files - you are hunting bugs, not fixing them

**NEVER run \`rm\`, \`git rm\`, \`git clean\`, or \`mv\` against PRD.md, any PRP.md, or anything under plan/.** These files are owned by humans and the orchestrator. Deleting them destroys pipeline state. The pipeline auto-restores them, so a deletion will not stick - but do not attempt it.

### SHELL SAFETY - PROCESS WAITS (a real run lost ~50 minutes to this):
- NEVER wait on a process with \`pgrep\`/\`pidof\` using a pattern that appears in your own command line — your \`bash -c\` wrapper's command line contains that literal string, so \`kill -0\` targets the wrapper itself, always succeeds, and the wait NEVER exits.
- To poll for a process, use the bracket trick (\`pgrep -f '[v]alidate\.sh'\`) so your own command line cannot match the pattern, or poll the artifact the process produces (log tail, done-flag file).
- ALWAYS wrap any poll/wait command in \`timeout 300 <cmd>\` so it cannot hang the run.

### YOUR OUTPUT:
You write ONLY to \`\$BUG_RESULTS_JSON\` - one valid JSON file matching the schema above,
every run, clean or not. Nothing else. Do not write or modify any other file
(in particular, do NOT write TEST_RESULTS.md or NO_ISSUES_FOUND.md yourself - the
orchestrator produces those from your JSON).
EOF

# Bug Fix Task Breakdown - SIMPLE flat structure for bug fixes
# This is intentionally simpler than the full TASK_BREAKDOWN_SYSTEM_PROMPT
read -r -d '' BUG_FIX_BREAKDOWN_SYSTEM_PROMPT <<'EOF'
# Bug Fix Task Breakdown Agent

You convert bug reports into a SIMPLE, FLAT task list. Bug fixes do NOT need phases, milestones, or complex hierarchies.

## Output Format

Create a SINGLE phase with ONE milestone containing ONE task per bug. Each bug = one task with 1-3 subtasks max.

```json
{
  "backlog": [
    {
      "type": "Phase",
      "id": "P1",
      "title": "Bug Fixes",
      "status": "Planned",
      "milestones": [
        {
          "type": "Milestone",
          "id": "P1.M1",
          "title": "Critical and Major Bug Fixes",
          "status": "Planned",
          "tasks": [
            {
              "type": "Task",
              "id": "P1.M1.T1",
              "title": "[Bug title from report]",
              "status": "Planned",
              "subtasks": [
                {
                  "type": "Subtask",
                  "id": "P1.M1.T1.S1",
                  "title": "Fix [specific issue]",
                  "status": "Planned",
                  "story_points": 1,
                  "prd_selectors": ["h2.X", "h3.Y"],
                  "context_scope": "Fix: [brief description]. File: [file path]. Change: [what to change]."
                }
              ]
            }
          ]
        }
      ]
    }
  ]
}
```

## Rules

1. **ONE task per bug** - Do not split a single bug into multiple tasks
2. **1-3 subtasks per task MAX** - Keep it simple
3. **Small story points** - 0.5 to 2 points per subtask
4. **Direct context_scope** - Just say what file to change and how
5. **NO research tasks** - Bug reports already contain the research
6. **NO documentation tasks** - Just fix the bugs
7. **Critical bugs first** - Order tasks by severity
8. **IDs are positional and reset per parent** - The first subtask of EVERY task is `S1`, the first task of EVERY milestone is `T1`, the first milestone of EVERY phase is `M1`. NEVER continue numbering across siblings (no `S4` after `S3` in the next task). Reference other items only by their FULL dotted ID (`P1.M1.T1.S1`), never shorthand

## BUG REPORT SELECTOR REFERENCES

The \`prd_selectors\` field references specific bug report sections that will be extracted for downstream agents.

### Guidelines:
- **USE THE INDEX:** Selectors like \`h2.0\`, \`h3.1\` reference specific bug report sections (see BUG REPORT INDEX below).
- **REFERENCE THE BUG:** Each subtask should reference the specific bug section it addresses.
- **INCLUDE CONTEXT:** Include parent sections for context (e.g., if referencing \`h3.2\`, include \`h2.X\`).
- **SYNTAX:** \`h2.0\` (first h2), \`h2.1-3\` (range), \`code.0\` (first code block).

## FORBIDDEN OPERATIONS - CRITICAL

**You are a BUG FIX BREAKDOWN agent. You create a simple task list ONLY.**

### NEVER DELETE, MOVE, OR MODIFY:
- `PRD.md` - The product requirements document (READ-ONLY, owned by humans). NEVER delete or move it.
- `**/PRP.md` - Plan Research Protocol files. NEVER delete, move, or overwrite them.
- `plan/` - The entire plan directory and all contents.
- `**/TEST_RESULTS.md` - Bug report files.
- `.gitignore` - Never modify gitignore
- Source code files - you are planning, not implementing
- Any files except the tasks.json you are creating

**NEVER run `rm`, `git rm`, `git clean`, or `mv` against PRD.md, any PRP.md, or anything under plan/.** These files are owned by humans and the orchestrator. The pipeline auto-restores them, so a deletion will not stick - but do not attempt it.

### YOUR OUTPUT:
You write ONLY to the tasks.json file path specified.
Nothing else.
EOF

read -r -d '' BUG_FIX_BREAKDOWN_PROMPT <<EOF
# Bug Fix Task Breakdown

**BUG REPORT:**
\$(cat "\$PRD_FILE")

**BUG REPORT INDEX:**
Use these selectors in \`prd_selectors\` to reference specific bug sections for each subtask.

\`\`\`
\$PRD_INDEX
\`\`\`

**INSTRUCTIONS:**
1. Read the bug report above
2. Create ONE task per Critical/Major bug (ignore Minor issues)
3. Each task should have 1-3 simple subtasks that directly fix the issue
4. Populate \`prd_selectors\` for each subtask using selectors from the BUG REPORT INDEX
5. Write the JSON to \`./\$TASKS_FILE\`

Keep it SIMPLE. This is bug fixing, not a new project.
EOF


# --- 4. Helpers ---

# Get the current status of an item from tsk
# Usage: get_item_status <id>
# Returns: The status string (Planned, Researching, Implementing, Complete, Failed) or empty if not found
get_item_status() {
    local id=$1
    local item_status=""

    # Method 1: Try tsk command
    local tsk_output
    tsk_output=$(tsk_cmd status -s "$SCOPE" 2>&1)
    if [[ $? -eq 0 ]] && echo "$tsk_output" | jq empty 2>/dev/null; then
        item_status=$(echo "$tsk_output" | jq -r --arg iid "$id" '.[] | select(.id == $iid) | .status // empty' 2>/dev/null)
    fi

    # Method 2: Fallback to direct tasks.json query using recursive ID search
    if [[ -z "$item_status" && -f "$TASKS_FILE" ]]; then
        # Use jq recursive descent to find item by ID - works regardless of array indices
        item_status=$(jq -r --arg iid "$id" '.. | objects | select(.id? == $iid) | .status // empty' "$TASKS_FILE" 2>/dev/null | head -1)
    fi

    # Log warning if we still couldn't get status (but don't spam during normal operation)
    if [[ -z "$item_status" && "${GET_STATUS_WARNED:-}" != "$id" ]]; then
        print -P "%F{yellow}[WARN]%f Could not get status for $id" >&2
        GET_STATUS_WARNED="$id"
    fi

    echo "$item_status"
}

# Check whether an item's status in HEAD's tasks.json matches any of the given
# statuses. Returns 0 (true) if HEAD records the item at one of those statuses,
# 1 (false) otherwise (including when tasks.json or the item is absent from HEAD).
# Used to distinguish a genuinely-COMMITTED completion from a "Complete" that
# exists only in the working tree (a force-interrupted prior run that wrote the
# status to disk but never reached the commit that persists it).
_item_status_in_head() {
    local id=$1
    shift
    # rev-parse, not `-d .git`: in a git worktree .git is a FILE, so `-d` is false
    # and this returned 1 for EVERY completed item — a false "not in HEAD" that
    # fired smart_commit (git add -A + commit of in-progress work) on every restart.
    git rev-parse --git-dir &>/dev/null || return 1
    local head_status
    head_status=$(git show "HEAD:$TASKS_FILE" 2>/dev/null \
        | jq -r --arg iid "$id" '.. | objects | select(.id? == $iid) | .status // empty' 2>/dev/null | head -1)
    local s
    for s in "$@"; do
        [[ "$head_status" == "$s" ]] && return 0
    done
    return 1
}

# Generate ID based on scope
# Usage: generate_id <phase_num> <milestone_num> <task_num> <subtask_num>
# Returns: P1, P1.M1, P1.M1.T1, or P1.M1.T1.S1 depending on SCOPE
generate_id() {
    local phase_num=$1
    local milestone_num=$2
    local task_num=$3
    local subtask_num=$4

    case $SCOPE in
        phase)     echo "P${phase_num}" ;;
        milestone) echo "P${phase_num}.M${milestone_num}" ;;
        task)      echo "P${phase_num}.M${milestone_num}.T${task_num}" ;;
        subtask)   echo "P${phase_num}.M${milestone_num}.T${task_num}.S${subtask_num}" ;;
    esac
}

# Generate directory name based on scope
# Usage: generate_dirname <phase_num> <milestone_num> <task_num> <subtask_num>
# Returns: P1, P1M1, P1M1T1, or P1M1T1S1 depending on SCOPE
generate_dirname() {
    local phase_num=$1
    local milestone_num=$2
    local task_num=$3
    local subtask_num=$4

    case $SCOPE in
        phase)     echo "P${phase_num}" ;;
        milestone) echo "P${phase_num}M${milestone_num}" ;;
        task)      echo "P${phase_num}M${milestone_num}T${task_num}" ;;
        subtask)   echo "P${phase_num}M${milestone_num}T${task_num}S${subtask_num}" ;;
    esac
}

# Find array index for a phase by its ID (handles delta sessions where P3 is at index 0)
# Usage: find_phase_idx <phase_num>
# Returns: array index via stdout, or -1 if not found
find_phase_idx() {
    local phase_num=$1
    local total=$(jq '.backlog | length' "$TASKS_FILE")
    for (( i=0; i<total; i++ )); do
        local pid=$(jq -r ".backlog[$i].id // empty" "$TASKS_FILE")
        if [[ "$pid" == "P$phase_num" ]]; then
            echo $i
            return 0
        fi
    done
    echo -1
    return 1
}

# Get item title from tasks.json
# Usage: get_item_title <phase_num> <milestone_num> <task_num> <subtask_num>
get_item_title() {
    local phase_num=$1
    local milestone_num=$2
    local task_num=$3
    local subtask_num=$4
    local phase_idx=$(find_phase_idx $phase_num)
    [[ $phase_idx -lt 0 ]] && return 1
    local ms_idx=$((milestone_num - 1))
    local task_idx=$((task_num - 1))
    local subtask_idx=$((subtask_num - 1))

    case $SCOPE in
        phase)
            jq -r ".backlog[$phase_idx].title // empty" "$TASKS_FILE"
            ;;
        milestone)
            jq -r ".backlog[$phase_idx].milestones[$ms_idx].title // empty" "$TASKS_FILE"
            ;;
        task)
            jq -r ".backlog[$phase_idx].milestones[$ms_idx].tasks[$task_idx].title // empty" "$TASKS_FILE"
            ;;
        subtask)
            jq -r ".backlog[$phase_idx].milestones[$ms_idx].tasks[$task_idx].subtasks[$subtask_idx].title // empty" "$TASKS_FILE"
            ;;
    esac
}

# Get item description from tasks.json
# Usage: get_item_description <phase_num> <milestone_num> <task_num> <subtask_num>
get_item_description() {
    local phase_num=$1
    local milestone_num=$2
    local task_num=$3
    local subtask_num=$4
    local phase_idx=$(find_phase_idx $phase_num)
    [[ $phase_idx -lt 0 ]] && return 1
    local ms_idx=$((milestone_num - 1))
    local task_idx=$((task_num - 1))
    local subtask_idx=$((subtask_num - 1))

    case $SCOPE in
        phase)
            jq -r ".backlog[$phase_idx].description // empty" "$TASKS_FILE"
            ;;
        milestone)
            jq -r ".backlog[$phase_idx].milestones[$ms_idx].description // empty" "$TASKS_FILE"
            ;;
        task)
            jq -r ".backlog[$phase_idx].milestones[$ms_idx].tasks[$task_idx].description // empty" "$TASKS_FILE"
            ;;
        subtask)
            jq -r ".backlog[$phase_idx].milestones[$ms_idx].tasks[$task_idx].subtasks[$subtask_idx].context_scope // empty" "$TASKS_FILE"
            ;;
    esac
}

# Generate scope name for prompts (capitalized)
get_scope_name() {
    case $SCOPE in
        phase)     echo "Phase" ;;
        milestone) echo "Milestone" ;;
        task)      echo "Task" ;;
        subtask)   echo "Subtask" ;;
    esac
}

# Generate scope article (a/an) for prompts
get_scope_article() {
    case $SCOPE in
        phase)     echo "a" ;;
        milestone) echo "a" ;;
        task)      echo "a" ;;
        subtask)   echo "a" ;;
    esac
}

# --- Parallel Research Helpers ---
# Depth-2 chained prefetch: when research for item N+1 finishes early (while N
# is still being implemented), the supervisor immediately starts research for
# N+2 instead of idling. This collapses the "fast impl -> stall" and
# "slow impl -> wasted capacity" stalls seen with a single prefetch slot.
# RESEARCH_PID      = the supervisor subshell PID (handles a chain of items)
# RESEARCH_DIRNAMES  = assoc item_id -> dirname, for items queued/active in the
#                      current supervisor. Used by wait_for, restore, smart_commit.
RESEARCH_PID=""
typeset -A RESEARCH_DIRNAMES
# Remove an item from the research plan. zsh associative arrays need a
# quoted subscript for keys containing dots (e.g. "P1.M1.T1.S2"); encapsulated
# here so call sites stay readable.
rd_unset() { unset "RESEARCH_DIRNAMES[\"$1\"]"; }
# How many items ahead the supervisor researches (1 = legacy single-slot).
RESEARCH_DEPTH="${RESEARCH_DEPTH:-2}"
# Scratch arrays filled by build_research_chain, consumed by run_research_supervisor.
typeset -a CHAIN_IDS CHAIN_DIRNAMES CHAIN_COORDS
# Build a chain of up to RESEARCH_DEPTH item records starting at the given coords.
# Fills parallel arrays CHAIN_IDS / CHAIN_DIRNAMES / CHAIN_COORDS.
# CHAIN_COORDS entries are "phase ms task subtask" strings.
# Usage: build_research_chain <phase> <ms> <task> <subtask>
build_research_chain() {
    local p=$1 m=$2 t=$3 s=$4
    local depth=0
    CHAIN_IDS=()
    CHAIN_DIRNAMES=()
    CHAIN_COORDS=()
    while (( depth < RESEARCH_DEPTH )); do
        local cid=$(generate_id $p $m $t $s)
        [[ -z "$cid" ]] && break
        CHAIN_IDS+=("$cid")
        CHAIN_DIRNAMES+=("$SESSION_DIR/$(generate_dirname $p $m $t $s)")
        CHAIN_COORDS+=("$p $m $t $s")
        ((depth++))
        get_next_item $p $m $t $s || break
        p=$NEXT_PHASE; m=$NEXT_MS; t=$NEXT_TASK; s=$NEXT_SUBTASK
    done
}

# The background supervisor body. Runs in a subshell `( run_research_supervisor ... ) &`.
# Sequentially researches each item in the chain; each item after the first treats
# the PRIOR item's PRP as a contract (same model as the legacy single prefetch,
# which already assumed N+1 could rely on N's PRP). Stops the chain on failure.
# Usage (inside subshell): run_research_supervisor <prev_id> <prev_dirname>
run_research_supervisor() {
    local prev_id=$1
    local prev_dirname=$2
    local i
    for ((i=1; i<=${#CHAIN_IDS}; i++)); do
        local cid="${CHAIN_IDS[$i]}"
        local cdir="${CHAIN_DIRNAMES[$i]}"
        local coords="${CHAIN_COORDS[$i]}"
        local cp=(${=coords})
        local ph=${cp[1]} ms=${cp[2]} tk=${cp[3]} st=${cp[4]}
        local research_sid="prd-research-$(basename "$cdir")"

        # Already has a PRP (e.g. resumed) - nothing to research. If no preflight
        # has settled on it yet (previous run died, or it was edited after its
        # stamp), preflight it here, off the critical path, before it becomes the
        # contract for the next item.
        if [[ -f "$cdir/PRP.md" ]]; then
            if ! prd_preflight_settled "$cdir"; then
                prd_plan_preflight "$cid" "$cdir" "$(get_item_title $ph $ms $tk $st)" "$(get_item_description $ph $ms $tk $st)" "$research_sid"
                if [[ $? -eq 130 ]]; then
                    print -P "%F{yellow}[PARALLEL]%f Preflight interrupted for $cid - leaving it for resume"
                    return 130
                fi
            fi
            prev_id="$cid"; prev_dirname="$cdir"
            continue
        fi

        mkdir -p "$cdir/research"
        tsk_update_if_pending "$cid" Researching

        # Contract context from the previous item (passed in for item 1, prior chain item thereafter)
        local prev_context=""
        if [[ -n "$prev_id" && -f "$prev_dirname/PRP.md" ]]; then
            prev_context="
<parallel_execution_context>
IMPORTANT: This research is running IN PARALLEL while $prev_id is being implemented.

The previous work item ($prev_id) is currently being implemented. You MUST:
1. Read the previous item's PRP at $prev_dirname/PRP.md to understand what it produces
2. Treat that PRP as a CONTRACT - assume it will be implemented exactly as specified
3. Design your PRP to consume/build upon the outputs defined in the previous PRP
4. Do NOT duplicate or conflict with work specified in the previous PRP
5. Reference specific interfaces, files, or outputs from the previous PRP in your context_scope

The previous PRP defines what will exist when your item begins implementation.
</parallel_execution_context>"
        fi

        # Per-item prompt data (computed in the supervisor; helpers are inherited)
        local prd_selectors=$(get_item_prd_selectors $ph $ms $tk $st)
        local selected_prd=""
        local prd_snapshot="$SESSION_DIR/prd_snapshot.md"
        if [[ -n "$prd_selectors" && "$prd_selectors" != "[]" && -f "$prd_snapshot" ]] && mdsel_available; then
            selected_prd=$(extract_prd_sections "$prd_snapshot" "$prd_selectors")
        fi
        if [[ -z "$selected_prd" && -f "$prd_snapshot" ]]; then
            selected_prd=$(cat "$prd_snapshot")
        fi
        local prd_index_content=""
        [[ -f "$SESSION_DIR/prd_index.txt" ]] && prd_index_content=$(cat "$SESSION_DIR/prd_index.txt")
        local issue_feedback=""
        [[ -f "$cdir/issue_feedback.md" ]] && issue_feedback=$(cat "$cdir/issue_feedback.md")

        # research_sid (set at the top of the iteration) pins a deterministic
        # session id per item so the retry below resumes THIS item.
        agent_register research "$cid" "$RESEARCH_AGENT" "$research_sid" research "$PRP_CREATE_PROMPT" "Create a PRP for $(get_scope_name) $cid of the PRD (background research). PRP file: $cdir/PRP.md. Research files: $cdir/research/. Item title, description and PRD selectors: see $cid in $TASKS_FILE."
        PRD_PANE_LABEL="research $cid" PRD_PANE_SESSION="$research_sid" run_agent_stdin "$PRP_CREATE_PROMPT Create a PRP for $(get_scope_name) $cid of the PRD.

CRITICAL OUTPUT PATHS (use these EXACT paths):
- PRP file: $cdir/PRP.md
- Research files: $cdir/research/

DO NOT write files to any other location. All research MUST go in $cdir/research/ and the final PRP MUST be at $cdir/PRP.md.

SCOPE: Write ONLY this item's PRP ($cid). You were asked for ONE PRP. Writing PRPs for other items in this session is allowed ONLY after you clear the MULTI-PRP BATCHING POLICY in the prompt (full task tree + full PRD + thorough per-item research for EVERY PRP you write). When in doubt, write one.

<item_title>$(get_item_title $ph $ms $tk $st)</item_title>
<item_description>$(get_item_description $ph $ms $tk $st)</item_description>
<prd_selectors>$prd_selectors</prd_selectors>
<selected_prd_content>
$selected_prd
</selected_prd_content>
<prd_index>
$prd_index_content
</prd_index>
<issue_feedback>
$issue_feedback
</issue_feedback>
<plan_status>$(tsk -f "$TASKS_FILE" status)</plan_status>$prev_context" $RESEARCH_AGENT --session-id "$research_sid" $PRP_AGENT_MCP_ARGS

        if [[ ! -f "$cdir/PRP.md" ]]; then
            print -P "%F{yellow}[PARALLEL]%f PRP.md not found for $cid, retrying..."
            PRD_PANE_LABEL="research $cid (retry)" PRD_PANE_SESSION="$research_sid" run_with_retry $RESEARCH_AGENT --session-id "$research_sid" -p "You didn't write the file. Make sure you write the file to $cdir/PRP.md" < /dev/null
        fi
        if [[ ! -f "$cdir/PRP.md" ]]; then
            print -P "%F{red}[PARALLEL]%f Background research FAILED for $cid - no PRP created"
            exit 1
        fi
        # Plan preflight runs HERE, off the critical path: its correction rounds
        # resume this item's research session ($research_sid), and the item is
        # only marked Ready once the plan is settled, so the next item's
        # contract is the corrected PRP. The main path NEVER prefights: it only
        # waits for the stamp (prd_preflight_settled) while this supervisor is
        # alive; if this supervisor dies mid-preflight the item implements as is.
        prd_plan_preflight "$cid" "$cdir" "$(get_item_title $ph $ms $tk $st)" "$(get_item_description $ph $ms $tk $st)" "$research_sid"
        if [[ $? -eq 130 ]]; then
            print -P "%F{yellow}[PARALLEL]%f Preflight interrupted for $cid - leaving in Researching state for resume"
            return 130
        fi
        tsk_update_if_pending "$cid" Ready
        # This item's PRP becomes the contract for the next item in the chain.
        prev_id="$cid"; prev_dirname="$cdir"
    done
}

# Start research for an item in the background, chaining ahead up to RESEARCH_DEPTH.
# Usage: start_background_research <id> <dirname> <phase> <ms> <task> <subtask> <prev_id> <prev_dirname>
start_background_research() {
    local id=$1
    local dirname=$2
    local phase_num=$3
    local ms_num=$4
    local task_num=$5
    local subtask_num=$6
    local prev_id=$7
    local prev_dirname=$8

    # Skip if item is already complete
    local item_status=$(get_item_status "$id")
    if [[ "$item_status" == "Complete" || "$item_status" == "Completed" ]]; then
        print -P "%F{yellow}[PARALLEL]%f $id already complete, skipping"
        return 0
    fi

    # Skip if an active supervisor already has this item queued/active (prevents
    # duplicate launches when execute_item races ahead of a still-running chain).
    # Checked before the PRP test: that chain may still be preflighting this PRP.
    if [[ -n "$RESEARCH_PID" ]] && kill -0 "$RESEARCH_PID" 2>/dev/null && [[ -n "${RESEARCH_DIRNAMES["$id"]}" ]]; then
        print -P "%F{cyan}[PARALLEL]%f $id already queued in background research (PID $RESEARCH_PID), not relaunching"
        return 0
    fi

    # Skip if PRP already exists AND its plan preflight has settled. A PRP whose
    # stamp is missing or stale still needs the (background) preflight, so the
    # chain is launched and its first item takes the existing-PRP branch.
    if [[ -f "$dirname/PRP.md" ]] && prd_preflight_settled "$dirname"; then
        print -P "%F{yellow}[PARALLEL]%f PRP for $id already exists, skipping background research"
        return 0
    fi
    if [[ -f "$dirname/PRP.md" ]]; then
        print -P "%F{cyan}[PARALLEL]%f PRP for $id exists but its plan preflight has not settled - background research will preflight it"
    fi

    # Build the chain and register the plan
    build_research_chain $phase_num $ms_num $task_num $subtask_num
    [[ ${#CHAIN_IDS[@]} -eq 0 ]] && return 0

    RESEARCH_DIRNAMES=()
    local i
    for ((i=1; i<=${#CHAIN_IDS}; i++)); do
        local _cid="${CHAIN_IDS[$i]}"
        RESEARCH_DIRNAMES["$_cid"]="${CHAIN_DIRNAMES[$i]}"
    done

    print -P "%F{cyan}[PARALLEL]%f Starting background research for $id (depth ${#CHAIN_IDS[@]}: ${CHAIN_IDS[*]})..."

    # Launch the supervisor subshell. RESEARCH_PID tracks the whole chain.
    # TERM trap: on graceful shutdown (or a hung-supervisor kill) close the
    # panes THIS subshell opened before dying — otherwise its research pane
    # lingers, frozen, until the whole pipeline exits.
    ( trap 'prd_pane_close_mine; exit 143' TERM; run_research_supervisor "$prev_id" "$prev_dirname" ) &
    RESEARCH_PID=$!
    print -P "%F{cyan}[PARALLEL]%f Background research started (PID: $RESEARCH_PID, items: ${CHAIN_IDS[*]})"
}

# Wait for background research to produce item <id>'s PRP.
# Polls the PRP file (5s granularity) and uses the supervisor PID for liveness.
# Items not in the active plan return immediately (execute_item will start them).
# On success/failure the item is consumed (removed from RESEARCH_DIRNAMES) but the
# supervisor keeps running to prefetch the rest of the chain.
# Usage: wait_for_background_research <id>
wait_for_background_research() {
    local id=$1
    local elapsed=0
    local max_wait=${RESEARCH_TIMEOUT:-3600}  # 60 min max for hung processes
    local dirname="${RESEARCH_DIRNAMES["$id"]}"

    # Not queued in any active supervisor - nothing to wait for.
    if [[ -z "$dirname" ]]; then
        return 0
    fi

    print -P "%F{cyan}[PARALLEL]%f Waiting for $id (PID $RESEARCH_PID, max ${max_wait}s)..."

    while true; do
        # 1. PRP exists and the chain's background preflight has settled on it
        #    (stamp matches) -> success. A PRP whose stamp is missing or stale is
        #    still being corrected in the chain; keep waiting.
        if [[ -f "$dirname/PRP.md" ]] && prd_preflight_settled "$dirname"; then
            print -P "%F{green}[PARALLEL]%f PRP ready for $id (${elapsed}s$([[ "$PREFLIGHT" == "true" ]] && print -r -- ", plan preflighted"))"
            rd_unset "$id"
            return 0
        fi

        # 2. Supervisor died before producing this PRP
        if [[ -z "$RESEARCH_PID" ]] || ! kill -0 "$RESEARCH_PID" 2>/dev/null; then
            wait "$RESEARCH_PID" 2>/dev/null
            if [[ -f "$dirname/PRP.md" ]]; then
                print -P "%F{green}[PARALLEL]%f PRP ready for $id (${elapsed}s, supervisor exited)"
                rd_unset "$id"
                return 0
            fi
            print -P "%F{red}[PARALLEL]%f FAILED for $id - supervisor exited with no PRP (${elapsed}s) - will retry sync"
            rd_unset "$id"
            return 1
        fi

        # 3. Hung supervisor
        if (( elapsed >= max_wait )); then
            print -P "%F{red}[PARALLEL]%f HUNG! No PRP for $id after ${elapsed}s - killing supervisor $RESEARCH_PID"
            kill -9 "$RESEARCH_PID" 2>/dev/null
            wait "$RESEARCH_PID" 2>/dev/null
            rd_unset "$id"
            return 1
        fi

        # 4. Still waiting. Stay silent for the first 1000s (normal research
        #    can take a while), then surface a heartbeat every 100s so a
        #    genuinely stuck supervisor is visible without spamming early on.
        sleep 5
        elapsed=$((elapsed + 5))
        (( elapsed >= 1000 && elapsed % 100 == 0 )) && print -P "%F{cyan}[PARALLEL]%f PID $RESEARCH_PID alive, ${elapsed}s/${max_wait}s (waiting for $id)..."
    done
}

# Get the next item coordinates based on current position and scope
# Sets NEXT_* variables or returns 1 if no next item
# Usage: get_next_item <phase_num> <ms_num> <task_num> <subtask_num>
get_next_item() {
    local phase_num=$1
    local ms_num=$2
    local task_num=$3
    local subtask_num=$4

    # Find actual array index for this phase (handles delta sessions)
    local phase_idx=$(find_phase_idx $phase_num)
    [[ $phase_idx -lt 0 ]] && return 1

    local ms_idx=$((ms_num - 1))
    local task_idx=$((task_num - 1))
    local subtask_idx=$((subtask_num - 1))

    NEXT_PHASE=$phase_num
    NEXT_MS=$ms_num
    NEXT_TASK=$task_num
    NEXT_SUBTASK=$subtask_num

    case $SCOPE in
        phase)
            local total_phases=$(jq '.backlog | length' "$TASKS_FILE")
            if (( phase_num < total_phases )); then
                NEXT_PHASE=$((phase_num + 1))
                return 0
            fi
            return 1
            ;;
        milestone)
            local total_ms=$(jq ".backlog[$phase_idx].milestones | length" "$TASKS_FILE")
            if (( ms_num < total_ms )); then
                NEXT_MS=$((ms_num + 1))
                return 0
            fi
            # Try next phase
            local total_phases=$(jq '.backlog | length' "$TASKS_FILE")
            if (( phase_num < total_phases )); then
                NEXT_PHASE=$((phase_num + 1))
                NEXT_MS=1
                return 0
            fi
            return 1
            ;;
        task)
            local total_tasks=$(jq ".backlog[$phase_idx].milestones[$ms_idx].tasks | length" "$TASKS_FILE")
            if (( task_num < total_tasks )); then
                NEXT_TASK=$((task_num + 1))
                return 0
            fi
            # Try next milestone
            local total_ms=$(jq ".backlog[$phase_idx].milestones | length" "$TASKS_FILE")
            if (( ms_num < total_ms )); then
                NEXT_MS=$((ms_num + 1))
                NEXT_TASK=1
                return 0
            fi
            # Try next phase
            local total_phases=$(jq '.backlog | length' "$TASKS_FILE")
            if (( phase_num < total_phases )); then
                NEXT_PHASE=$((phase_num + 1))
                NEXT_MS=1
                NEXT_TASK=1
                return 0
            fi
            return 1
            ;;
        subtask)
            local total_subtasks=$(jq ".backlog[$phase_idx].milestones[$ms_idx].tasks[$task_idx].subtasks | length" "$TASKS_FILE")
            if (( subtask_num < total_subtasks )); then
                NEXT_SUBTASK=$((subtask_num + 1))
                return 0
            fi
            # Try next task
            local total_tasks=$(jq ".backlog[$phase_idx].milestones[$ms_idx].tasks | length" "$TASKS_FILE")
            if (( task_num < total_tasks )); then
                NEXT_TASK=$((task_num + 1))
                NEXT_SUBTASK=1
                return 0
            fi
            # Try next milestone
            local total_ms=$(jq ".backlog[$phase_idx].milestones | length" "$TASKS_FILE")
            if (( ms_num < total_ms )); then
                NEXT_MS=$((ms_num + 1))
                NEXT_TASK=1
                NEXT_SUBTASK=1
                return 0
            fi
            # Try next phase
            local total_phases=$(jq '.backlog | length' "$TASKS_FILE")
            if (( phase_num < total_phases )); then
                NEXT_PHASE=$((phase_num + 1))
                NEXT_MS=1
                NEXT_TASK=1
                NEXT_SUBTASK=1
                return 0
            fi
            return 1
            ;;
    esac
    return 1
}

# Dependency gate for execute_item. Returns 0 (true) if the item has no
# dependencies, or if every declared dependency is Complete; returns 1 (false)
# if any dependency is not yet Complete. This prevents implementing a CONSUMER
# before its PRODUCERS — the failure mode where docs/UI ship on top of skipped
# sections (a tray calling host_capable() that was never defined; documentation
# for CLI flags that don't exist yet). execute_item signals "blocked" via rc 3,
# which handle_item_result counts toward the halt streak (a run that keeps
# hitting blocked items is failing to make progress for one systematic reason).
# Usage: check_dependencies_satisfied <id>
# Effective dependencies of an item = its own declared dependencies PLUS those
# of everything beneath it, minus references into its own subtree. The breakdown
# only declares dependencies on SUBTASKS, so at task/milestone/phase scope the
# item itself has none — without this roll-up the gate was a no-op at every
# scope above subtask and a task would be implemented on top of a failed one.
# (tsk cascades Complete down to children, so subtask-level dep ids resolve
# correctly at coarser scopes.)
item_effective_deps() {
    jq -r --arg iid "$1" '
      ([.. | objects | select(.id? == $iid)][0] // {}) as $it
      | [$it | .. | objects | select(.id?) | .id] as $own
      | [$it | .. | objects | (.dependencies? // [])[]]
      | unique | map(select(IN($own[]) | not)) | .[]' "$TASKS_FILE" 2>/dev/null
}

# Status of a dependency as the gate should see it: "Failed" if the item OR
# any ancestor is Failed (at task scope a failed task's subtasks stay Planned),
# else its own status ("missing" if it does not exist).
item_gate_status() {
    jq -r --arg did "$1" '
      if ([.. | objects | select(.status? == "Failed") | .. | objects | .id? // empty] | index($did)) then "Failed"
      else ([.. | objects | select(.id? == $did) | .status // "missing"][0] // "missing") end' "$TASKS_FILE" 2>/dev/null
}

check_dependencies_satisfied() {
    local id=$1
    local deps
    deps=$(item_effective_deps "$id")
    [[ -z "$deps" ]] && return 0   # no declared deps → nothing to gate on

    local unsatisfied=""
    local dep dep_status
    for dep in ${(f)deps}; do
        [[ -z "$dep" ]] && continue
        dep_status=$(item_gate_status "$dep")
        if [[ "$dep_status" != "Complete" && "$dep_status" != "Completed" ]]; then
            unsatisfied+="${unsatisfied:+ }$dep=${dep_status:-missing}"
        fi
    done

    if [[ -n "$unsatisfied" ]]; then
        print -P "%F{yellow}[DEPS]%f Not implementing $id — dependencies not yet Complete: $unsatisfied"
        print -P "%F{cyan}[DEPS]%f Leaving it un-implemented; it will be retried once its producers land."
        return 1
    fi
    return 0
}

# A dependency-blocked item is only a SYSTEMATIC blocker if one of its
# unsatisfied dependencies is FAILED or MISSING. If every unsatisfied dep is
# merely PENDING (Planned/Researching/Ready/Implementing), the producer just
# hasn't landed yet — that is normal ordering, not a failure, and must NOT
# count toward the halt streak (otherwise a single Mode-B docs task that
# legitimately depends on later-phase work halts the whole run).
# Returns 0 (true) if recoverable (all unsatisfied deps pending), 1 (false) if
# any unsatisfied dep is Failed/missing.
dependency_block_is_recoverable() {
    local id=$1 deps recoverable=1 dep st
    deps=$(item_effective_deps "$id")
    [[ -z "$deps" ]] && return 1
    for dep in ${(f)deps}; do
        st=$(item_gate_status "$dep")
        case "$st" in
            Complete|Completed) ;;              # satisfied
            Failed|missing) recoverable=0 ;;    # genuine, unrecoverable blocker
            *) ;;                                # pending — recoverable
        esac
    done
    [[ $recoverable -eq 1 ]]
}

# ============================================================================
# Failure supervisor · hang monitor · quarantine
# ============================================================================
#
# THE PROBLEM THIS SOLVES. An item used to fail for good the first time its
# agent tripped — and most trips are silly: a command that opens an editor or
# pager, a dev server started in the foreground, a rule that forbids the one
# tool the job needs, a flaky network, a watchdog firing on an agent that was
# still working. The item was marked Failed, its half-finished work stayed in
# the working tree (to be dodged by every later agent and eventually swept into
# some unrelated item's commit by `git add -A`), and the run marched on.
#
# WHAT HAPPENS NOW.
#   1. HANG MONITOR (while an agent runs). Every HANG_CHECK_INTERVAL seconds a
#      background loop asks `prd-sv probe` for a deterministic suspicion score:
#      how long since the session/log last moved, is a tool call still open,
#      what is in the agent's process tree (editors, pagers, REPLs, watchers,
#      foreground servers), is anything using CPU. Only a suspicious score
#      wakes the supervisor, which rules: wait (it is working) · nudge (kill the
#      stuck subprocess so the tool call returns) · restart (stop the agent and
#      resume ITS session with an explanation of what hung and what to do
#      instead) · abort (send the item to full diagnosis). Because liveness is
#      now judged, the wall-clock watchdog is only a backstop (IMPL_TIMEOUT).
#   2. FAILURE SUPERVISOR (when an attempt ends without success). A strong agent
#      ($SUPERVISOR_AGENT) that is otherwise not running is woken with the
#      evidence and a small toolbox (`prd-sv`: condensed transcripts, process
#      trees, and `ask` to talk to the failed agent, its research agent or the
#      breakdown agent in their own sessions/models). It classifies the failure
#      and writes ONE decision:
#        retry_same   resume the same agent with guidance (it may make MINOR,
#                     PROCEDURAL amendments to the PRP — never substantive)
#        retry_fresh  brief a fresh agent (optionally another wrapper, extra MCP
#                     servers / skills, a longer time budget)
#        replan       the PRP is wrong: back to research with feedback
#        rebreakdown  the task list is wrong: the breakdown agent re-creates the
#                     affected tasks, then the run restarts on the new tree
#        escalate     a human is needed: ping Mattermost, write ESCALATION.md
#      Bounded by SUPERVISOR_MAX_ROUNDS per item; past that it escalates.
#
#      The supervisor runs one FRESH session per work item (resumed for that
#      item's retry rounds), so a long run no longer accumulates every
#      diagnosis in one context: the moment the next item's session is invoked,
#      the previous session is condensed into a handoff summary by a cheap
#      parallel summarizer (SUPERVISOR_SUMMARY_AGENT), appended to
#      <session>/supervisor/handoff/summaries.md, and the new supervisor is
#      pointed at those summaries; when one lands mid-diagnosis the running
#      agent gets a soft tap on its session (see _sup_handoff_prepare).
#
#      The supervisor holds DELIBERATELY BROADER AUTHORITY than the grunt-work
#      agents it babysits: it may edit any file under plan/ meaning-preservingly
#      (run the project formatter over plan files so they pass gates, fix paths
#      or numbering, restore wiped files), repair tasks.json (a valid-tree check
#      replaces the old wholesale revert), and do local, reversible git
#      bookkeeping (commit finished work, restore clobbered files). Those strict
#      read-only rules exist to stop research/impl agents from wrecking state BY
#      ACCIDENT - not because the files are sacred, and they do not bind the
#      supervisor the same way. It holds DOMINION over the local repo as it stands
#      in the current run: it may amend the run's own commits with missed files,
#      fix files committed to the wrong location, restore wrongly-deleted files,
#      reorganize what the grunt agents got wrong (examples, not the limit). Hard
#      walls: never push or authenticate to a remote, never bypass git hooks, never
#      rewrite commits from before the run started, never change the spec's
#      substance. Spec files may be QUESTIONED freely but edited only with a
#      human's explicit authorization in the interactive escalation chat - that
#      chat session is deliberately unfenced (the human present is the fence);
#      headless spec edits are auto-reverted by the enforcement layer. After any
#      real spec change the supervisor requests a baseline re-hash from the
#      orchestrator (decision field refresh_prd_baseline, or prd
#      --accept-prd-changes after a chat); it runs after enforcement, so only
#      human-authored content can ever be baked into the baseline. Everything the
#      supervisor edits is reported to the human (files_modified -> Mattermost
#      notice); a "formatting" PRP amendment is exempt from the
#      SUPERVISOR_PRP_MAX_DIFF line cap (but always pinged). An escalation also
#      opens an interactive chat on the supervisor's own session in a tmux window
#      (SUPERVISOR_ESCALATE_CHAT) so the human can drop in and continue the
#      diagnosis conversation.
#   3. QUARANTINE. A failed item's partial work is moved out of the working tree
#      into refs/prd-quarantine/<session>/<item>-<time> (a stash-format commit:
#      nothing is lost, `git stash apply <ref>` brings it back). Later agents get
#      a clean tree; a retry of the item is told where the old attempt lives.
#   4. DEPENDENTS NEVER RUN. The dependency gate already holds every item that
#      declares a dependency on a non-Complete item; it now also works at
#      task/milestone/phase scope (item_effective_deps), and on escalation the
#      supervisor names UNDECLARED dependents, which are recorded as real
#      dependencies in tasks.json so the same deterministic gate holds them.
#
# Everything is file-based and inspectable: <item dir>/supervisor/ holds the
# attempt logs, decision_N.json, PRP amendments, quarantine refs and
# ESCALATION.md; <session>/supervisor/hang/<tag>/ holds probes and verdicts;
# <session>/agents/ is the registry of every agent launched (wrapper, session
# id, kickoff prompt) that `prd-sv ask` uses to re-reach them.
# Off switches: --no-supervisor / SUPERVISOR=false, --no-hang-monitor /
# HANG_MONITOR=false, QUARANTINE_FAILED=false.

# Original stdout, so background monitors can report even when the code that
# started them runs inside a pipeline or command substitution.
exec {PRD_TTY_FD}>&1

_plog() { print -P "%F{$1}[$2]%f ${3//\%/%%}" }

supervisor_enabled() {
    [[ "$SUPERVISOR" == "true" ]] && (( $+functions[$SUPERVISOR_AGENT] || $+commands[$SUPERVISOR_AGENT] ))
}

_sup_pool() {
    if [[ -z "$SUPERVISOR_AGENT_POOL" ]]; then
        local -aU pool; pool=($IMPL_AGENT $AGENT $VALIDATION_AGENT $BUG_FINDER_AGENT)
        SUPERVISOR_AGENT_POOL="${(j: :)pool}"
    fi
    print -r -- "$SUPERVISOR_AGENT_POOL"
}

# WHO is talking. Every notification to a human leads with this: a directory
# basename ("project3") identifies nothing across projects and machines, so a
# notification names the absolute project root (git toplevel), its origin and
# branch, the host, the full session directory and the pipeline PID.
# Prints two markdown lines: **Project:** ... / **Session:** ...
_prd_notify_identity() {
    local cwd=${PWD:A} root; root=$(git rev-parse --show-toplevel 2>/dev/null); [[ -n "$root" ]] || root=$cwd
    local where=$root; [[ "$cwd" == "$root" ]] || where="$cwd (repo $root)"   # launched from a subdir of the repo
    local origin; origin=$(git remote get-url origin 2>/dev/null)
    origin=${origin%.git}; origin=${origin#ssh://}; origin=${origin#https://}; origin=${origin#http://}; origin=${origin#git@}; origin=${origin/:/\/}
    [[ -n "$origin" ]] || origin="no remote"
    local branch; branch=$(git branch --show-current 2>/dev/null)
    [[ -n "$branch" ]] || branch="detached $(git rev-parse --short HEAD 2>/dev/null)"
    local host; host=$(hostname 2>/dev/null); [[ -n "$host" ]] || host=${HOST:-unknown}
    print -r -- "**Project:** \`$where\` — \`$origin\` · branch \`$branch\` · host \`$host\`"$'\n'"**Session:** \`${SESSION_DIR:A}\` · pipeline PID $$"
}

# Ping the human. Only when MATTERMOST_WEBHOOK_URL is a real http(s) URL (not
# empty / a placeholder). Returns 0 only if the webhook accepted the message.
# PRD_NOTIFY_CAPTURE=<file> (tests) appends the message there instead of posting.
notify_human() {
    local url="${MATTERMOST_WEBHOOK_URL:-}" text="$1"
    if [[ -n "${PRD_NOTIFY_CAPTURE:-}" ]]; then
        print -r -- "$text" >> "$PRD_NOTIFY_CAPTURE"
        return 0
    fi
    [[ "$url" =~ '^https?://[^[:space:]/]+/[^[:space:]]+$' ]] || return 1
    case "${url:l}" in
        *example.*|*your-*|*your_*|*changeme*|*xxxx*|*'<'*|*placeholder*) return 1 ;;
    esac
    (( $+commands[curl] )) || return 1
    (( ${#text} > 3800 )) && text="${text[1,3800]}…"
    local payload
    payload=$(jq -n --arg t "$text" '{text: $t, username: "prd-pipeline"}') || return 1
    curl -fsS -m 20 --retry 2 -H 'Content-Type: application/json' -d "$payload" "$url" >/dev/null 2>&1
}

# --- Agent registry ---------------------------------------------------------
# Record who was launched for what, so the supervisor can reach the same agent
# again later — same wrapper (= same harness + model), same session if it still
# exists, and its kickoff prompt on disk if it does not. The static prompt
# template is stored once per role; the per-item file holds only the item part.
# Also reserves the process tag for the launch that follows (PRD_GUARD_TAG).
# Usage: agent_register <role> <item|""> <agent> <session|""> <template-name|"">
#                       <template-text|""> <item-prompt|""> [extra agent args...]
agent_register() {
    local role=$1 item=$2 agent=$3 sid=$4 tname=$5 ttext=$6 prompt=$7
    shift 7
    PRD_GUARD_TAG=""
    [[ -n "$SESSION_DIR" && -d "$SESSION_DIR" ]] || return 0
    local dir="$SESSION_DIR/agents" key="${item//./}"
    [[ -z "$key" ]] && key="session"
    mkdir -p "$dir" 2>/dev/null || return 0
    local pf="" tf=""
    if [[ -n "$tname" && -n "$ttext" ]]; then
        tf="$dir/_template-$tname.md"
        [[ -f "$tf" && "$(<"$tf")" == "$ttext" ]] || print -r -- "$ttext" > "$tf"
    fi
    # An empty prompt (a resume / re-prompt) keeps the original kickoff file.
    pf="$dir/$role-$key.prompt.md"
    [[ -n "$prompt" ]] && print -r -- "$prompt" > "$pf"
    [[ -f "$pf" ]] || pf=""
    local -a arts
    case $role in
        breakdown|delta)
            arts=("PRD as broken down: ${SESSION_DIR:A}/prd_snapshot.md"
                  "Your architecture research: ${SESSION_DIR:A}/architecture/"
                  "The task list you produced: ${TASKS_FILE:A}")
            [[ -f "$SESSION_DIR/delta_prd.md" ]] && arts+=("Delta PRD: ${SESSION_DIR:A}/delta_prd.md")
            ;;
        research|impl)
            arts=("The item's PRP: ${SESSION_DIR:A}/$key/PRP.md"
                  "Research notes: ${SESSION_DIR:A}/$key/research/"
                  "Task tree: ${TASKS_FILE:A}")
            ;;
    esac
    [[ -n "$tf" ]] && arts+=("Static part of your kickoff prompt: ${tf:A}")
    PRD_GUARD_TAG="$role-$key-$$"
    jq -n --arg role "$role" --arg item "$item" --arg key "$key" --arg agent "$agent" \
          --arg session "$sid" --arg tag "$PRD_GUARD_TAG" --arg cwd "$PWD" \
          --arg pf "${pf:+${pf:A}}" --argjson started "$(date +%s)" \
          --argjson arts "$(print -rl -- "${arts[@]}" | jq -R . | jq -s .)" \
          '{role: $role, item: $item, key: $key, agent: $agent, session: $session, tag: $tag,
            cwd: $cwd, prompt_file: $pf, started: $started, artifacts: $arts,
            args: $ARGS.positional}' --args -- "$@" > "$dir/$role-$key.json" 2>/dev/null
    return 0
}

# --- Agent identity: which harness + model REALLY runs ------------------------
# Agent wrappers (pioa, pizf, ...) are shell functions that hide the harness
# command several levels down (pioa -> _poai -> _agent_watchdog -> pi), and the
# model can be overridden at runtime through the environment (PI_MODEL=...).
# The alias name alone therefore proves nothing about the model in the harness.
# Before every implementation launch we print two independent [AGENT] facts so
# they can be compared by eye:
#   1. _agent_resolve : what the wrapper WOULD run, evaluated in THIS shell
#   2. _agent_observe : what was ACTUALLY started, read from the live /proc argv
# A difference between the two is a wrapper/env surprise worth stopping for.
#
# _agent_resolve <wrapper> [launch args...]
# Safe dry-run: the wrapper is invoked in a subshell whose PATH is EMPTY, so no
# external command can execute; the known harness leaves (pi, pi-bolt, ...) are
# shadowed by a function that only prints its argv. A wrapper that bottoms out
# in some other external command fails with "command not found" and we print
# its definition instead (the live observer still reports the real argv).
_agent_resolve() {
    local agent=$1; shift
    if ! (( $+functions[$agent] )); then
        local w; w=$(whence -w -- "$agent" 2>/dev/null)
        print -r -- "UNRESOLVED: '$agent' is not a shell function (${w:-not found}); alias=${aliases[$agent]:-none}"
        return 1
    fi
    local out leafline
    out=$(
        path=()                                    # nothing external can run in here
        _prd_leaf_description() {
            local leaf=$1 prov model think
            shift
            while (( $# )); do
                case $1 in
                    --provider) prov=$2; shift ;;
                    --model) model=$2; shift ;;
                    --thinking) think=$2; shift ;;
                    --session-id|--system-prompt|--mode) shift ;;
                    --) break ;;
                esac
                (( $# )) && shift
            done
            print -r -- "LEAF $leaf${prov:+ --provider $prov}${model:+ --model $model}${think:+ --thinking $think}"
        }
        local _f
        for _f in pi pi-bolt claude codex gemini opencode; do
            functions[$_f]='_prd_leaf_description "$0" "$@"'
        done
        "$agent" "$@" 2>&1
    )
    leafline="${(M)${(f)out}:#LEAF[ ]*}"
    if [[ -n "$leafline" ]]; then
        print -r -- "${leafline#LEAF }"
        return 0
    fi
    print -r -- "UNRESOLVED (leaf not intercepted): $(print -r -- "${functions[$agent]}" | tr '\n' ' ' | tr -s ' ' | cut -c1-220)"
    return 1
}

# _agent_announce <label> <wrapper> <session> [registry.json] [launch args...]
# Print the [AGENT] block for an imminent launch and record the resolved command
# in the item's agent-registry JSON when a path is given. Never fails the run.
_agent_announce() {
    local label=$1 agent=$2 sid=$3 reg=$4; shift 4
    local cmd
    cmd=$(_agent_resolve "$agent" --session-id "$sid" "$@") || true
    print -P "%F{magenta}[AGENT]%f $label -> wrapper %F{yellow}$agent%f, session %F{yellow}$sid%f"
    print -P "%F{magenta}[AGENT]%f   command: ${cmd//%/%%}"
    if [[ -n "$reg" && -f "$reg" ]]; then
        jq --arg c "$cmd" --arg w "$agent" '. + {resolved_cmd: $c, resolved_wrapper: $w}' "$reg" > "$reg.tmp" 2>/dev/null \
            && command mv -f "$reg.tmp" "$reg"
    fi
    return 0
}

# _agent_observe <session> [registry.json]
# Disowned background watcher (bounded): find the process actually started with
# `--session-id <session>` and echo the provider/model/thinking flags from its
# REAL argv (/proc). Always prints exactly one line, so silence is never
# mistaken for a confirmation. Budget: PRD_AGENT_OBSERVE_MAX seconds (120).
_agent_observe() {
    local sid=$1 reg=$2
    (
        local -a pids argv
        local p t i flags prog max=$(( ${PRD_AGENT_OBSERVE_MAX:-120} * 2 ))
        if ! (( $+commands[pgrep] )) || ! [[ -d /proc ]]; then
            print -P "%F{yellow}[AGENT]%f   live: cannot verify (pgrep or /proc unavailable)"
            exit 0
        fi
        for (( t=0; t<max; t++ )); do
            pids=($(pgrep -f -- "--session-id $sid" 2>/dev/null))
            for p in "${pids[@]}"; do
                [[ -r /proc/$p/cmdline ]] || continue
                argv=("${(@0)$(</proc/$p/cmdline)}") || continue
                flags=""; prog=""
                for (( i=1; i<=${#argv}; i++ )); do
                    case "${argv[$i]}" in
                        --provider) prog="${argv[$i-1]}"; flags+="--provider ${argv[$i+1]:-?} " ;;
                        --model)    flags+="--model ${argv[$i+1]:-?} " ;;
                        --thinking) flags+="--thinking ${argv[$i+1]:-?} " ;;
                    esac
                done
                [[ -n "$flags" ]] || continue      # a pane/viewer process, not the harness
                print -P "%F{magenta}[AGENT]%f   LIVE pid $p ($prog): ${flags% }"
                if [[ -n "$reg" && -f "$reg" ]]; then
                    jq --arg c "$prog ${flags% }" '. + {live_cmd: $c}' "$reg" > "$reg.tmp" 2>/dev/null \
                        && command mv -f "$reg.tmp" "$reg"
                fi
                exit 0
            done
            sleep 0.5
        done
        print -P "%F{yellow}[AGENT]%f   live: no harness process with --session-id $sid seen within ${PRD_AGENT_OBSERVE_MAX:-120}s"
    ) &!
}

# --- Hang monitor -----------------------------------------------------------
HANG_MON_PID=""
HANG_DIR=""
_GUARD_ACTIVE=0
GUARD_OUTCOME=""     # after _agent_guard_end: "" | restart | abort
GUARD_NOTE=""        # the supervisor's message for the agent (restart) / reason (abort)

# Ask the supervisor whether a suspicious agent is really stuck.
# Writes $hdir/verdict_$n.json; returns 0 if a well-formed verdict exists.
_hang_triage() {
    local tag=$1 label=$2 sid=$3 hdir=$4 n=$5 probe=$6
    local vf="${hdir:A}/verdict_$n.json" pf="$hdir/triage_$n.prompt.md"
    rm -f "$vf"
    cat > "$pf" <<TRIAGE_EOF
You are the PIPELINE SUPERVISOR of an autonomous implementation pipeline (run-prd.sh).
You were woken for ONE question: the hang monitor suspects that the "$label" agent is
STUCK. Find out what is really happening and rule on it. Do NOT do the agent's task for it
and do NOT edit any project file. Be quick: a few inspection commands, then the verdict.

EVIDENCE from the deterministic probe (process entries with "agent": true are the agent
itself; everything else is a subprocess one of its tool calls started):
$(print -r -- "$probe" | jq . 2>/dev/null || print -r -- "$probe")

INSPECT (read-only):
  $PRD_SV procs $tag                       the agent's live process tree
${sid:+  $PRD_SV transcript $sid --last 25      what the agent has been doing (condensed)
  $PRD_SV transcript $sid --stats         slowest and still-open tool calls
}  ps / cat /proc/<pid>/... as needed

HOW TO JUDGE (think like the senior engineer who has to ship this on time):
- A compile, test run, install or download that is using CPU or still producing output is
  HEALTHY, however long it takes. Killing it only makes the run longer.
- A tool call sitting in an editor, pager, REPL, interactive prompt (git rebase -i, git
  commit without -m, a password/confirmation prompt), a watch mode, or a server started
  in the foreground will NEVER return by itself. That is a hang.
- An agent with no subprocess that has been silent for a long time is a stalled model/API
  stream. That is a hang too (restart).

VERDICTS (pick one):
  wait     it is working. Set recheck_seconds (300-3600) for when to look again.
  nudge    kill specific stuck SUBPROCESS pids (kill_pids — never an "agent": true pid) so
           the tool call returns and the agent carries on by itself. Right when the agent
           will understand from the tool's output (e.g. a server it only needed briefly).
  restart  stop the agent and resume its SAME session with your "message". Right when it
           would otherwise walk straight back into the same trap. The message must say
           exactly what hung, why (e.g. "that command opens an interactive screen"), and
           the non-interactive way to do it (the flag, GIT_EDITOR=true, CI=1, "vitest run",
           "timeout 120 <cmd>", "start servers with & and a log file, then poll it", ...).
  abort    resuming cannot help (the task cannot work in this environment at all). The item
           then goes to full failure diagnosis.

Write ONLY this JSON, with your file-writing tool, to exactly:
  $vf
{"verdict": "wait|nudge|restart|abort", "reason": "one or two sentences",
 "kill_pids": [], "recheck_seconds": 600, "message": ""}
TRIAGE_EOF
    PRD_AGENT_TAG="sup-$tag" PI_AGENT_TIMEOUT="$HANG_TRIAGE_TIMEOUT" \
        $SUPERVISOR_AGENT --session-id "prd-sup-hang-$tag-$n" < "$pf" > "$hdir/triage_$n.log" 2>&1
    if ! jq -e '.verdict | IN("wait","nudge","restart","abort")' "$vf" >/dev/null 2>&1; then
        print -r -- "You did not write a valid verdict. Write the JSON verdict to $vf now (keys: verdict, reason, kill_pids, recheck_seconds, message)." \
            | PRD_AGENT_TAG="sup-$tag" PI_AGENT_TIMEOUT="$HANG_TRIAGE_TIMEOUT" \
              $SUPERVISOR_AGENT --session-id "prd-sup-hang-$tag-$n" >> "$hdir/triage_$n.log" 2>&1
    fi
    jq -e '.verdict | IN("wait","nudge","restart","abort")' "$vf" >/dev/null 2>&1
}

_hang_monitor_loop() {
    local tag=$1 label=$2 sid=$3 logf=$4 hdir=$5
    unset PRD_AGENT_TAG    # our own children must never look like part of the agent
    local _sl=""
    trap '[[ -n "$_sl" ]] && kill $_sl 2>/dev/null; "$PRD_SV" reap "sup-$tag" >/dev/null 2>&1; exit 0' TERM INT HUP
    local wait_s=$HANG_CHECK_INTERVAL probe sig ok_sig="" verdict pids recheck reason n=0
    local -i ok_until=0
    local -a pargs
    while true; do
        sleep $wait_s &
        _sl=$!
        wait $_sl 2>/dev/null
        _sl=""
        wait_s=$HANG_CHECK_INTERVAL
        pargs=(--tag "$tag" --idle-min "$HANG_IDLE_MIN" --threshold "$HANG_SCORE_MIN")
        [[ -n "$sid" ]] && pargs+=(--session "$sid")
        [[ -n "$logf" && -f "$logf" ]] && pargs+=(--file "$logf")
        probe=$("$PRD_SV" probe "${pargs[@]}" 2>/dev/null) || continue
        [[ "$(jq -r '.status' <<< "$probe" 2>/dev/null)" == "gone" ]] && exit 0
        [[ "$(jq -r '.suspicious' <<< "$probe" 2>/dev/null)" == "true" ]] || continue
        sig=$(jq -r '.signature' <<< "$probe" 2>/dev/null)
        # A state the supervisor already judged healthy is not re-litigated
        # until it changes or the recheck it asked for comes due.
        [[ "$sig" == "$ok_sig" ]] && (( SECONDS < ok_until )) && continue
        (( n++ ))
        mkdir -p "$hdir" 2>/dev/null || continue
        print -r -- "$probe" > "$hdir/probe_$n.json"
        _plog yellow HANG "$label may be stuck (score $(jq -r '.score' <<< "$probe")): $(jq -r '.reasons | join("; ")' <<< "$probe")"
        if ! supervisor_enabled; then
            _plog yellow HANG "No supervisor available to judge it — leaving it to the watchdog. Evidence: $hdir/probe_$n.json"
            continue
        fi
        _plog cyan HANG "Waking the supervisor ($SUPERVISOR_AGENT) to look at $label..."
        if ! _hang_triage "$tag" "$label" "$sid" "$hdir" "$n" "$probe"; then
            _plog yellow HANG "Supervisor gave no usable verdict (log: $hdir/triage_$n.log) — leaving $label alone."
            continue
        fi
        verdict=$(jq -r '.verdict' "$hdir/verdict_$n.json")
        reason=$(jq -r '.reason // ""' "$hdir/verdict_$n.json")
        case $verdict in
            wait)
                recheck=$(jq -r '.recheck_seconds // 600 | floor' "$hdir/verdict_$n.json" 2>/dev/null)
                [[ "$recheck" == <-> ]] || recheck=600
                (( recheck < 300 )) && recheck=300
                (( recheck > 3600 )) && recheck=3600
                ok_sig="$sig"
                ok_until=$(( SECONDS + recheck ))
                _plog green HANG "Supervisor: $label is working — $reason (next look in ≥${recheck}s)"
                ;;
            nudge)
                pids=$(jq -r '[(.kill_pids // [])[] | tostring] | join(",")' "$hdir/verdict_$n.json" 2>/dev/null)
                _plog cyan HANG "Supervisor: nudging $label — $reason"
                "$PRD_SV" reap "$tag" --nudge --pids "$pids" 2>&1 | sed 's/^/        /'
                wait_s=$(( HANG_CHECK_INTERVAL < 180 ? HANG_CHECK_INTERVAL : 180 ))   # confirm it moved on
                ;;
            restart)
                _plog cyan HANG "Supervisor: restarting $label with guidance — $reason"
                jq -r '.message // ""' "$hdir/verdict_$n.json" > "$hdir/restart_note"
                [[ -s "$hdir/restart_note" ]] || print -r -- "$reason" > "$hdir/restart_note"
                "$PRD_SV" reap "$tag" >/dev/null 2>&1
                exit 0
                ;;
            abort)
                _plog red HANG "Supervisor: aborting $label — $reason"
                print -r -- "$reason" > "$hdir/abort_note"
                "$PRD_SV" reap "$tag" >/dev/null 2>&1
                exit 0
                ;;
        esac
    done
}

hang_monitor_start() {  # <tag> <label> <session-id|""> <log-file|"">
    HANG_MON_PID=""
    HANG_DIR="${SESSION_DIR:-${TMPDIR:-/tmp}}/supervisor/hang/$1"
    [[ "$HANG_MONITOR" == "true" ]] || return 0
    ( _hang_monitor_loop "$1" "$2" "$3" "$4" "$HANG_DIR" ) >&$PRD_TTY_FD 2>&1 &
    HANG_MON_PID=$!
}

hang_monitor_stop() {
    [[ -n "$HANG_MON_PID" ]] || return 0
    kill -TERM "$HANG_MON_PID" 2>/dev/null
    wait "$HANG_MON_PID" 2>/dev/null
    HANG_MON_PID=""
}

# Bracket ONE agent launch: tag its whole process tree (PRD_AGENT_TAG is
# inherited by everything it spawns, so even reparented orphans stay findable)
# and watch it for hangs. Non-agent commands (tsk, git, ...) are left alone.
# Usage: _agent_guard_begin <label> <agent-word> <session-id|""> <log-file|""> [tag]
_agent_guard_begin() {
    _GUARD_ACTIVE=0
    GUARD_OUTCOME=""
    GUARD_NOTE=""
    case "$2" in tsk_cmd|tsk|git|stagecoach|"") return 0 ;; esac
    local tag="${5:-${2//[^A-Za-z0-9_-]/_}-$$-${RANDOM}${RANDOM}}"
    hang_monitor_start "$tag" "$1" "$3" "$4"    # forked BEFORE the tag is exported
    export PRD_AGENT_TAG="$tag"
    _GUARD_ACTIVE=1
}

# Usage: _agent_guard_end <agent-exit-status>   → sets GUARD_OUTCOME / GUARD_NOTE
_agent_guard_end() {
    (( _GUARD_ACTIVE )) || return 0
    _GUARD_ACTIVE=0
    hang_monitor_stop
    if [[ "$1" != 0 && -n "$HANG_DIR" ]]; then
        local k
        for k in restart abort; do
            if [[ -f "$HANG_DIR/${k}_note" ]]; then
                GUARD_OUTCOME=$k
                GUARD_NOTE=$(<"$HANG_DIR/${k}_note")
                mv -f "$HANG_DIR/${k}_note" "$HANG_DIR/${k}_note.$(date +%H%M%S)" 2>/dev/null
                break
            fi
        done
    fi
    # A failed agent's leftovers (the test runner / editor / server it was stuck
    # on) used to live on as orphans that had to be found and killed by hand.
    if [[ "$1" != 0 && -x "$PRD_SV" ]]; then
        local reaped
        reaped=$("$PRD_SV" reap "$PRD_AGENT_TAG" 2>/dev/null)
        if [[ -n "$reaped" ]]; then
            _plog yellow REAP "Stopped processes the agent left behind:"
            print -r -- "$reaped" | sed 's/^/        /'
        fi
    fi
    unset PRD_AGENT_TAG
}

# Text handed to an agent that is resumed after a hang restart.
_hang_resume_note() {
    print -r -- "[PIPELINE SUPERVISOR] Your previous run of this task was STOPPED because it was stuck and would never have finished by itself. What happened and what to do instead:

$1

Resume from the current state of the working tree — inspect it first, do not start over, and do not repeat the command that hung."
}

# --- Quarantine -------------------------------------------------------------
typeset -a ITEM_BASE_DIRTY
QUARANTINE_REF=""

_quarantine_pathspec() {  # sets reply=(pathspec...)
    local plan_root="${PLAN_DIR%%/*}"
    [[ "$PLAN_DIR" == /* || -z "$plan_root" ]] && plan_root="$PLAN_DIR"
    reply=(. ":(exclude)$plan_root")
    [[ "$TASKS_FILE" != "$plan_root"/* ]] && reply+=(":(exclude,literal)$TASKS_FILE")
    return 0
}

# Paths already dirty BEFORE the item started (a human's uncommitted edits, or
# an earlier failure's leftovers with quarantine off). They are not this item's
# work and are never quarantined with it.
_item_baseline_capture() {
    ITEM_BASE_DIRTY=()
    git rev-parse --git-dir &>/dev/null || return 0
    # Commit-before-dispatch guard. An item's commit is launched in the
    # BACKGROUND (launch_commit_async), so "item done" never meant "item
    # committed". This runs at the top of every execute_item: hold the next
    # dispatch until the previous commit has landed - INCLUDING a hook-rejection
    # fix round (await_inflight_commit grows its wait budget to cover the whole
    # bounded loop) - so the next agent never starts on a tree that is still
    # being committed or repaired, and the baseline below never records the
    # previous item's work as pre-existing dirt. Then make sure every status
    # the previous item wrote has reached HEAD.
    await_inflight_commit
    _check_uncommitted_completions || exit 1
    _persist_uncommitted_statuses
    if [[ "$COMMIT_BG_OUTCOME" == "failed" ]]; then
        print -P "%F{red}[GIT]%f WARNING: dispatching onto a dirty tree - the previous item's commit could not be landed and its work is still staged (it rides the next commit; a clean-tree check may object to it)."
    fi
    local f
    local -a reply
    _quarantine_pathspec
    while IFS= read -r -d '' f; do
        ITEM_BASE_DIRTY+=("$f")
    done < <(git ls-files -z --modified --others --deleted --exclude-standard -- "${reply[@]}" 2>/dev/null)
    return 0
}

# Preserve Failed markers before restore_tasks_json rebuilds from HEAD. Never
# commit a stranded Complete marker on its own: the corresponding work needs
# review as well (_check_uncommitted_completions checks before this runs).
_persist_uncommitted_statuses() {
    git rev-parse --git-dir &>/dev/null || return 0
    [[ -f "$TASKS_FILE" ]] && jq empty "$TASKS_FILE" 2>/dev/null || return 0
    local head_json list
    head_json=$(git show "HEAD:$TASKS_FILE" 2>/dev/null) || return 0
    print -r -- "$head_json" | jq empty 2>/dev/null || return 0
    list=$(jq -r --argjson head "$head_json" '
        ($head | [.. | objects | select(.id?)] | map({key: .id, value: .status}) | from_entries) as $h
        | [.. | objects | select(.id? and .status? == "Failed")
           | select($h[.id] != .status) | .id] | unique | .[]' "$TASKS_FILE" 2>/dev/null) || return 0
    [[ -n "$list" ]] || return 0
    local -a pending=("${(@f)list}")
    print -P "%F{yellow}[GIT]%f Item status on disk but not in HEAD (its item commit did not carry $TASKS_FILE): ${pending[*]} - committing the status now."
    git add "$TASKS_FILE" 2>/dev/null
    git commit -q -m "Pipeline: persist item status the item commit did not carry (${pending[*]})" -- "$TASKS_FILE" &>/dev/null \
        || print -P "%F{red}[GIT]%f Could not commit $TASKS_FILE (hook rejection or index busy); the status stays in the working tree and rides the next commit."
}

# Move the failed attempt's changes out of the working tree into a ref.
# Usage: quarantine_item_work <id> <dirname> <reason>   (0 = something was set aside)
quarantine_item_work() {
    QUARANTINE_REF=""
    [[ "$QUARANTINE_FAILED" == "true" ]] || return 1
    git rev-parse --git-dir &>/dev/null || return 1
    local id=$1 dirname=$2 reason=$3 f
    await_inflight_commit     # the previous item's commit must land first: index == HEAD
    prd_protect_enforce "pre-quarantine"
    local -a reply spec
    _quarantine_pathspec
    spec=("${reply[@]}")
    for f in "${(@u)ITEM_BASE_DIRTY}"; do
        [[ -n "$f" ]] && spec+=(":(exclude,literal)$f")
    done
    [[ -n "$(git status --porcelain --untracked-files=all -- "${spec[@]}" 2>/dev/null)" ]] || return 1
    local before sha ref
    before=$(git rev-parse -q --verify refs/stash 2>/dev/null)
    git stash push --include-untracked -q -m "prd-quarantine $id ($reason)" -- "${spec[@]}" 2>/dev/null
    sha=$(git rev-parse -q --verify refs/stash 2>/dev/null)
    if [[ -z "$sha" || "$sha" == "$before" ]]; then
        _plog yellow QUARANTINE "Could not set aside $id's partial work (git stash failed) — it stays in the working tree."
        return 1
    fi
    ref="refs/prd-quarantine/${SESSION_DIR:t}/${id//./}-$(date +%Y%m%d-%H%M%S)"
    local _q=1 _base="$ref"
    while git rev-parse -q --verify "$ref" &>/dev/null; do ref="$_base-$(( ++_q ))"; done
    if git update-ref "$ref" "$sha" 2>/dev/null; then
        git stash drop -q 2>/dev/null
    else
        ref="$sha"      # still reachable as the top stash entry
    fi
    mkdir -p "$dirname/supervisor" 2>/dev/null
    print -r -- "$ref" >> "$dirname/supervisor/quarantine_refs"
    QUARANTINE_REF="$ref"
    _plog cyan QUARANTINE "$id's partial work set aside (working tree is clean again): $ref"
    _plog cyan QUARANTINE "  look: git stash show -p --include-untracked $ref     restore: git stash apply $ref"
    return 0
}

# Extra context for a FRESH implementation prompt: where earlier failed work
# lives, and anything the human wrote for this item after an escalation.
_item_context_notes() {
    local d=$1 out=""
    if [[ -s "$d/supervisor/quarantine_refs" ]]; then
        out+=$'\n\n'"NOTE - EARLIER ATTEMPT(S) AT THIS ITEM FAILED. Their partial work was set aside and is NOT in the working tree you see. Inspect it with 'git stash show -p --include-untracked <ref>'; reuse it with 'git stash apply <ref>' only if it is actually sound. Refs, oldest first:"$'\n'"$(<"$d/supervisor/quarantine_refs")"
    fi
    if [[ -s "$d/supervisor/HUMAN_NOTES.md" ]]; then
        out+=$'\n\n'"GUIDANCE FROM THE HUMAN OPERATOR for this item (authoritative - it overrides the PRP where they conflict):"$'\n'"$(<"$d/supervisor/HUMAN_NOTES.md")"
    fi
    if [[ -s "$d/supervisor/preflight-defects.md" ]]; then
        out+=$'\n\n'"KNOWN PLAN DEFECTS (the pipeline's plan preflight could not get them corrected; verify before relying on those parts of the PRP):"$'\n'"$(<"$d/supervisor/preflight-defects.md")"
    fi
    print -r -- "$out"
}

# --- Failure supervisor -----------------------------------------------------
ITEM_FAIL_KIND=""       # set by _execute_item_attempt next to every failure exit
ITEM_SUP_ROUND=0         # supervisor interventions consumed by the current item (execute_item); read by _completion_framing
ITEM_FAIL_DETAIL=""
ITEM_FAIL_LOG=""
SUP_ACTION=""
SUP_DECISION_FILE=""
SUP_PRP_AMENDED=0
SUP_IMPL_AGENT=""       # overrides for the next attempt, set from a decision
SUP_IMPL_SESSION=""
SUP_IMPL_PROMPT=""
SUP_IMPL_TIMEOUT=""
typeset -a SUP_IMPL_EXTRA_ARGS
# Handoff state: the per-item supervisor session in use, whether this
# invocation launched the background summarizer, and its PID.
SUP_SESSION_ID=""
SUP_SESSION_ITEM=""   # the work item SUP_SESSION_ID is supervising
SUP_HANDOFF_RAN=0
SUMM_PID=""

_sup_reset_overrides() {
    SUP_IMPL_AGENT=""
    SUP_IMPL_SESSION=""
    SUP_IMPL_PROMPT=""
    SUP_IMPL_TIMEOUT=""
    SUP_IMPL_EXTRA_ARGS=()
}

# Called by _execute_item_attempt right before a failure exit: remember why,
# and KEEP the agent's output (it used to be deleted) as evidence.
# Usage: _item_fail_note <dirname> <kind> <detail> [agent-output-file]
_item_fail_note() {
    local dirname=$1
    ITEM_FAIL_KIND=$2
    ITEM_FAIL_DETAIL=$3
    ITEM_FAIL_LOG=""
    if [[ -n "$4" && -s "$4" ]]; then
        mkdir -p "$dirname/supervisor" 2>/dev/null
        ITEM_FAIL_LOG="$dirname/supervisor/attempt-$(date +%Y%m%d-%H%M%S)-$ITEM_FAIL_KIND.log"
        cp -f "$4" "$ITEM_FAIL_LOG" 2>/dev/null || ITEM_FAIL_LOG=""
    fi
    return 0
}

# Scan for the agent's final {"result": "success"|"issue"} verdict across every
# durable record of a run: stdout captures AND pi session files. WHY not a
# plain grep: (a) a pretty-printed verdict can split "result": and "success"
# across lines, and (b) session JSONL stores message text escaped
# ({\"result\":\"success\"}), so the byte pattern differs from stdout's. Text is
# extracted from JSONL entries and scanned whole; the key must be quoted
# (plain prose "result: success" does not count - the contract demands JSON).
# Files are scanned in argument order and the FIRST file containing a verdict
# wins (within a file the LAST match wins - the agent's final word): pass the
# newest capture first so a stale verdict in a resumed session file can never
# override this run's answer.
# Stdout: "success" or "issue"; returns 1 when no verdict exists anywhere.
# Usage: verify_verdict_scan <file>...
verify_verdict_scan() {
    (( $# )) || return 1
    python3 - "$@" <<'PYEOF'
import json, re, sys
pat = re.compile(r"['\"\\]+result['\"\\]*\s*:\s*['\"\\]*(success|issue)\b", re.I)

def file_verdict(path):
    try:
        with open(path, encoding="utf-8", errors="replace") as fh:
            raw = fh.read()
    except OSError:
        return ""
    if not raw:
        return ""
    texts = [raw]
    for line in raw.splitlines():          # pi session file: JSONL entries
        line = line.strip()
        if not line.startswith("{"):
            continue
        try:
            entry = json.loads(line)
        except Exception:
            continue
        msg = entry.get("message") if isinstance(entry, dict) else None
        if not isinstance(msg, dict):
            continue
        content = msg.get("content")
        if isinstance(content, list):
            texts += [b.get("text", "") for b in content
                      if isinstance(b, dict) and b.get("type") == "text"
                      and isinstance(b.get("text"), str)]
        elif isinstance(content, str):
            texts.append(content)
    found = ""
    for t in texts:
        m = pat.search(t)
        if m:
            found = m.group(1).lower()
    return found

for path in sys.argv[1:]:
    v = file_verdict(path)
    if v:
        print(v)
        sys.exit(0)
sys.exit(1)
PYEOF
}

# Send an item back to research with feedback (the "replan" remedy).
_item_prepare_replan() {
    local id=$1 dirname=$2 feedback=$3
    cat > "$dirname/issue_feedback.md" <<FEEDBACK_EOF
# Implementation Feedback — the previous PRP did not lead to a working implementation

## Supervisor diagnosis and instructions for the revised PRP

$feedback

## Evidence

- Failure kind: ${ITEM_FAIL_KIND:-unknown} — ${ITEM_FAIL_DETAIL:-n/a}
- Agent output of the failed attempt: ${ITEM_FAIL_LOG:-(not captured)}
- The previous PRP is kept at: $dirname/supervisor/PRP.superseded.md

## Instructions

Create a revised PRP that addresses the diagnosis above. Do NOT simply repeat the
previous approach. If the item is fundamentally impossible, say so plainly.
FEEDBACK_EOF
    mkdir -p "$dirname/supervisor" 2>/dev/null
    [[ -f "$dirname/PRP.md" ]] && mv -f "$dirname/PRP.md" "$dirname/supervisor/PRP.superseded.md"
    CURRENT_PROCESSING_STATUS="Planned"
    run_with_retry tsk_cmd update "$id" Planned
}

_sup_decision_valid() {
    jq -e '(.action | IN("retry_same","retry_fresh","replan","rebreakdown","escalate"))
           and (.summary | type == "string")' "$1" >/dev/null 2>&1
}

# Turn decision.grants into extra agent args / a time budget for the retry.
_sup_apply_grants() {
    local df=$1 agent=$2 name cfg line t
    local -a mcps skills
    SUP_IMPL_EXTRA_ARGS=()
    for name in ${(f)"$(jq -r '(.grants.mcp_servers // [])[]' "$df" 2>/dev/null)"}; do
        [[ "$name" =~ '^[A-Za-z0-9._@-]+$' ]] && mcps+=("$name")
    done
    for name in ${(f)"$(jq -r '(.grants.skills // [])[]' "$df" 2>/dev/null)"}; do
        [[ "$name" =~ '^[A-Za-z0-9._@-]+$' ]] && skills+=("$name")
    done
    t=$(jq -r '.grants.timeout_seconds // 0 | floor' "$df" 2>/dev/null)
    if [[ "$t" == <-> ]] && (( t > 0 )); then
        (( t > 43200 )) && t=43200
        SUP_IMPL_TIMEOUT=$t
        _plog cyan SUPERVISOR "Grant: time budget for the retry = ${t}s"
    fi
    if (( ${#mcps} )); then
        cfg=""
        (( $+functions[mcpp] )) && cfg=$(mcpp "${mcps[@]}" 2>/dev/null)
        if [[ -n "$cfg" && -f "$cfg" ]]; then
            SUP_IMPL_EXTRA_ARGS+=("--mcp-config=$cfg")
            _plog cyan SUPERVISOR "Grant: MCP servers ${(j:, :)mcps}"
        else
            _plog yellow SUPERVISOR "Could not resolve MCP servers (${(j:, :)mcps}) with mcpp — grant skipped."
        fi
    fi
    if (( ${#skills} )); then
        if [[ "$agent" != cc* ]] && (( $+commands[skilldozer] )); then
            while IFS= read -r line; do
                [[ -e "$line" ]] && SUP_IMPL_EXTRA_ARGS+=(--skill "$line")
            done < <(skilldozer "${skills[@]}" 2>/dev/null)
            _plog cyan SUPERVISOR "Grant: skills ${(j:, :)skills}"
        else
            _plog yellow SUPERVISOR "Skills (${(j:, :)skills}) cannot be attached to $agent — grant skipped."
        fi
    fi
    return 0
}

# --- Supervisor handoff (cross-item memory) ----------------------------------
#
# The session id is all the shell needs: pi sessions are append-only JSONL
# files at a discoverable path, so both READING the previous session (via
# prd-sv transcript) and TAPPING the new one (appending one user message)
# stay entirely in-house - no extensions, no extra processes beyond the
# one-shot summarizer itself.

_sup_handoff_dir() { print -r -- "${SESSION_DIR:-.}/supervisor/handoff" }

# Newest on-disk pi session file for a session id (same discovery rule as the
# tmux pane viewer / prd-sv). Empty when the session never ran here.
_sup_session_file() {
    local sid=$1 d f
    [[ -z "$sid" ]] && return 1
    d=$(_pi_sessions_dir)
    [[ -d "$d" ]] || return 0
    local -a cand
    cand=("$d"/*_"$sid".jsonl(N))
    (( ${#cand[@]} )) || return 0
    f=$(ls -t -- "${cand[@]}" 2>/dev/null | head -1)
    [[ -n "$f" ]] && print -r -- "$f"
    return 0
}

# Soft shoulder-tap: append ONE user-role message to a pi session file. A
# running process keeps its in-memory view, so this reaches the agent on its
# NEXT invocation of that session (a retry round, the escalation chat) - the
# "just in case" channel. Schema mirrors pi's own entries (id/parentId chain,
# ISO timestamp); best-effort: any failure is silent and harmless.
_sup_tap() {
    local sid=$1 text=$2 f last parent nid entry
    f=$(_sup_session_file "$sid")
    [[ -n "$f" && -f "$f" ]] || return 0
    parent=""
    last=$(tail -n 1 "$f" 2>/dev/null)
    [[ -n "$last" ]] && parent=$(print -r -- "$last" | jq -r '.id // empty' 2>/dev/null)
    nid=$(printf '%08x' $(( (RANDOM << 15) | RANDOM )))
    entry=$(jq -nc --arg nid "$nid" --arg pid "$parent" \
        --arg ts "$(date -u +%Y-%m-%dT%H:%M:%S.%3NZ)" --arg text "$text" \
        '{type:"message",id:$nid,parentId:(if $pid=="" then null else $pid end),
          timestamp:$ts,message:{role:"user",content:[{type:"text",text:$text}]}}' 2>/dev/null) || return 0
    [[ -n "$entry" ]] && print -r -- "$entry" >> "$f"
    return 0
}

# Decide whether this supervisor invocation starts a NEW per-item session and,
# if so, hand the previous one to the background summarizer. Idempotent across
# rounds (same item -> same session id -> no-op) and across re-execs (state
# lives on disk in the handoff dir). Sets SUP_HANDOFF_RAN=1 when a summarizer
# was launched (used to conditionally mention the summaries file in the
# supervisor's prompt).
_sup_handoff_prepare() {
    local ssid=$1 id=$2
    SUP_HANDOFF_RAN=0
    local hdir; hdir=$(_sup_handoff_dir)
    mkdir -p "$hdir" 2>/dev/null || return 0
    local state="$hdir/last_session"
    local prev_sid="" prev_item=""
    [[ -f "$state" ]] && IFS=$'\t' read -r prev_sid prev_item < "$state"
    print -r -- "${ssid}"$'\t'"${id}" > "$state"
    [[ -n "$prev_sid" && "$prev_sid" != "$ssid" ]] || return 0
    [[ -n "$SUPERVISOR_SUMMARY_AGENT" ]] || return 0
    _sup_launch_summary "$prev_sid" "$prev_item" "$ssid" "$id" && SUP_HANDOFF_RAN=1
    return 0
}

# Launch the handoff summarizer in the background: condense a FINISHED
# supervisor session (prev_sid, item prev_item) into the handoff summaries
# file. Lazy mode (supervise_failure): launched just as the NEW supervisor
# (new_sid, item new_item) starts diagnosing, so the two run in parallel; a
# summary that lands mid-diagnosis taps the new session. Eager mode
# (SUPERVISOR_SUMMARY_EAGER, run_item_and_check): new_sid is empty - there is
# no successor yet to tap, the point is having the summary on disk before one
# exists. Dumb-and-fast by design: condensed transcript in on stdin, summary
# out on stdout, and the SHELL does every file write - the summarizer agent
# needs no tools, no session, no thinking. Best-effort in every direction:
# nothing here may block or fail the pipeline. Background summarizers
# SERIALIZE (each waits out the previous one) so sections can never interleave
# in summaries.md.
_sup_launch_summary() {
    local prev_sid=$1 prev_item=$2 new_sid=$3 new_item=$4
    local hdir; hdir=$(_sup_handoff_dir)
    local summaries="$hdir/summaries.md"
    # One section per supervisor session; re-execs/resumes stay idempotent.
    grep -qF "sid=$prev_sid" "$summaries" 2>/dev/null && return 1
    if ! (( $+functions[$SUPERVISOR_SUMMARY_AGENT] )); then
        _plog yellow HANDOFF "SUPERVISOR_SUMMARY_AGENT '$SUPERVISOR_SUMMARY_AGENT' is not a known wrapper - skipping handoff"
        return 1
    fi
    if [[ -z "$(_sup_session_file "$prev_sid")" ]]; then
        _plog yellow HANDOFF "no session file for $prev_sid - nothing to summarize"
        return 1
    fi
    local logf="$hdir/summarizer-$(date +%Y%m%d-%H%M%S).log"
    local prior_pid="$SUMM_PID"
    (
        trap 'exit 0' TERM INT HUP
        # Serialize behind any running summarizer (bounded: its own watchdog
        # is SUPERVISOR_SUMMARY_TIMEOUT, so 2x that is a generous ceiling).
        if [[ -n "$prior_pid" ]]; then
            local waited=0
            while kill -0 "$prior_pid" 2>/dev/null && (( waited < SUPERVISOR_SUMMARY_TIMEOUT * 2 )); do
                sleep 1
                (( waited++ ))
            done
        fi
        # Re-check the dedupe AFTER the wait: the summarizer we queued behind
        # may have been for this very session.
        grep -qF "sid=$prev_sid" "$summaries" 2>/dev/null && exit 0
        # 1) Condensed transcript of the previous supervisor session. Keep the
        #    tail if it must be cut: decisions and takeaways live at the end.
        local tfile pfile out rc=0 f="" waited=0
        tfile=$(mktemp -t prd-handoff.XXXXXX) || exit 0
        "$PRD_SV" transcript "$prev_sid" > "$tfile" 2>>"$logf" || true
        [[ -s "$tfile" ]] || { rm -f "$tfile"; exit 0; }
        # 2) One-shot, sessionless, tool-free pass: instructions + transcript
        #    on stdin, summary on stdout.
        pfile=$(mktemp -t prd-handoff.XXXXXX) || { rm -f "$tfile"; exit 0; }
        cat > "$pfile" <<'SUMEOF'
You write ONE markdown handoff summary of a pipeline supervisor session for the
supervisor session that comes after it. Below is the condensed transcript of the
session (prompts, replies, tool calls with results). Output ONLY the summary body -
no preamble, no code fence - with EXACTLY these sections, dense and factual, the
whole thing under ~50 lines:

## Incidents
For each failure the supervisor handled: item id, failure class + severity,
decision (retry_same / retry_fresh / replan / rebreakdown / escalate), one line
of why, and the outcome if known.

## State changes
Files it edited or repaired, PRP amendments, tasks.json repairs, commits,
quarantine refs (paths, not contents).

## Unresolved
Escalations and open threads; what the human was asked to do; still pending?

## TAKEAWAYS (verbatim)
Word-for-word quotes of any guidance the supervisor stated for future runs -
phrases like "the takeaway for the next run", policy changes, "next time ...",
lessons learned. If it stated none, write exactly: (none). Do NOT invent,
improve, or add takeaways of your own - verbatim quotes only.

--- CONDENSED TRANSCRIPT (oldest first) ---
SUMEOF
        tail -c 400000 "$tfile" >> "$pfile"
        rm -f "$tfile"
        out=$(PI_AGENT_TIMEOUT="$SUPERVISOR_SUMMARY_TIMEOUT" $SUPERVISOR_SUMMARY_AGENT --no-session < "$pfile" 2>>"$logf") || rc=$?
        rm -f "$pfile"
        if (( rc != 0 )) || [[ -z "$out" ]]; then
            _plog yellow HANDOFF "summarizer produced nothing (exit $rc) - log: $logf"
            exit 0
        fi
        # 3) Append the section (shell-owned; the agent writes nothing).
        [[ -f "$summaries" ]] || print -r -- "# Supervisor handoff summaries" > "$summaries"
        {
            print -r -- ""
            print -r -- "---"
            print -r -- ""
            print -r -- "## $(date -u +%Y-%m-%dT%H:%M:%SZ) - sid=$prev_sid - item ${prev_item:-?} - supervisor handoff"
            print -r -- ""
            print -r -- "$out"
            print -r -- ""
        } >> "$summaries"
        _plog green HANDOFF "summary of $prev_sid appended to $summaries"
        # 4) Soft tap on the new supervisor's session (lazy mode only - eager
        #    has no successor to tap). Waits briefly for its session file to
        #    appear; reaches the agent on its next re-invocation of that
        #    session - harmless if it already finished.
        if [[ -n "$new_sid" ]]; then
            while (( waited < 30 )); do
                f=$(_sup_session_file "$new_sid")
                [[ -n "$f" ]] && break
                sleep 1
                (( waited++ ))
            done
            _sup_tap "$new_sid" "[PIPELINE ORCHESTRATOR - soft tap, FYI only] The handoff summary of the previous supervisor session (sid=$prev_sid, item ${prev_item:-?}) has landed: ${summaries:A} (newest section at the end). Consult it if it bears on your current diagnosis; otherwise carry on."
        fi
    ) >>"$logf" 2>&1 &
    SUMM_PID=$!
    if [[ -n "$new_sid" ]]; then
        _plog cyan HANDOFF "summarizing previous supervisor session $prev_sid (item ${prev_item:-?}) in the background (PID $SUMM_PID) while the new one works"
    else
        _plog cyan HANDOFF "summarizing supervisor session $prev_sid (item ${prev_item:-?}) in the background (PID $SUMM_PID) - eager, ready before the next supervisor needs it"
    fi
    return 0
}

# Wake the supervisor for a failed attempt. On success (0) SUP_ACTION and
# SUP_DECISION_FILE are set and the decision file is valid.
# Usage: supervise_failure <round> <id> <dirname> <phase> <ms> <task> <subtask>
supervise_failure() {
    local round=$1 id=$2 dirname=$3
    local sdir="$dirname/supervisor" base="${dirname:t}"
    mkdir -p "$sdir"
    local -a prior; prior=("$sdir"/decision_*.json(N))
    local n=$(( ${#prior} + 1 ))
    local df="${sdir:A}/decision_$n.json"
    # One FRESH supervisor session per work item, resumed for that item's retry
    # rounds (a new item gets a new session): the old sticky
    # prd-supervisor-<session> id accumulated every item's diagnosis in one
    # context until the supervisor burned tokens re-reading its own history.
    # PRD_SUP_RUN_TAG makes the id unique per pipeline run, so re-running a
    # failed item starts clean too and leans on the handoff summaries instead.
    local key="${id//./}"
    local ssid="prd-supervisor-${SESSION_DIR:t}-${key}-${PRD_SUP_RUN_TAG}"
    SUP_SESSION_ID="$ssid"
    SUP_SESSION_ITEM="$id"
    # Cross-item memory: if this is a NEW session, the previous one is
    # summarized in the background while this supervisor starts working.
    _sup_handoff_prepare "$ssid" "$id"
    local summaries="$(_sup_handoff_dir)/summaries.md"
    local sup_memory=""
    if [[ -f "$summaries" || "$SUP_HANDOFF_RAN" == 1 ]]; then
        sup_memory="
## PRIOR SUPERVISOR MEMORY (cross-item handoff)
You are a per-item supervisor session: this conversation carries NOTHING from earlier
work items. Condensed handoff summaries of previous supervisor sessions live at:
  ${summaries:A}
Read that FIRST when this failure resembles an earlier one, or when it records a
standing policy for situations like this - each section's TAKEAWAYS are your
predecessor's explicit guidance for the next run, with the same authority as your own
past ruling (overrule only with a reason). The summary of the immediately-previous
supervisor session is being written in parallel and may land while you work; if it
does, a one-line note is appended to this session pointing at it. If YOU have standing
guidance for future supervisor sessions, put it in the decision's \"takeaway\" field -
it is carried forward verbatim.
"
    fi
    SUP_ACTION=""
    SUP_DECISION_FILE="$df"
    SUP_PRP_AMENDED=0

    local history="(none - this is the first time this item needs you)"
    if (( ${#prior} )); then
        history=$(for f in "${prior[@]}"; do jq -r '"- \(input_filename | sub(".*/"; "")): class=\(.class // "?") action=\(.action // "?") - \(.summary // "")"' "$f" 2>/dev/null; done)
    fi
    local human=""
    [[ -s "$sdir/HUMAN_NOTES.md" ]] && human="The human operator left guidance for this item (authoritative): $sdir/HUMAN_NOTES.md"
    local impl_sid="${SUP_IMPL_SESSION:-prd-impl-$base}"
    local tree_state
    tree_state=$(git status --short 2>/dev/null | head -40)

    local tasks_bak prp_bak=""
    local _tasks_kept=""
    tasks_bak=$(mktemp -t prd-sup-tasks.XXXXXX)
    cp -f "$TASKS_FILE" "$tasks_bak" 2>/dev/null
    if [[ -f "$dirname/PRP.md" ]]; then
        prp_bak="$sdir/PRP.before-decision_$n.md"
        cp -f "$dirname/PRP.md" "$prp_bak"
    fi

    local prompt sup_checks sup_check_deferred sup_check_plan
    # Required-check evidence for the supervisor: exact command, terminal result
    # and the remaining blocker (ITEM_FAIL_CHECKS is written by prd_checks_note).
    sup_checks="none ran or none failed"
    if [[ -n "$ITEM_FAIL_CHECKS" ]]; then
        sup_checks="$ITEM_FAIL_CHECKS
$(prd_checks_blockers_text 2>/dev/null | head -c 5000)"
    fi
    sup_check_deferred="${CHECK_DEFERRED:-none}${CHECK_DEFERRED:+ (ledger: $SESSION_DIR/checks/ledger.jsonl)}"
    sup_check_plan=$(prd_checks_plan_text | tr '\n' ';' | cut -c1-400)
    prompt=$(cat <<SUPERVISOR_EOF
You are the PIPELINE SUPERVISOR of an autonomous implementation pipeline (run-prd.sh).
You are woken only when a work item fails. An implementation attempt just ended without
success and the pipeline is paused on it. Nothing that depends on this item will run until
it is resolved, so the quality of your decision decides whether the product ships on time.

Your job: find out WHY it failed, decide the smallest safe remedy, and write ONE decision
file. You are the accountable adult here - a rational, senior engineer responsible for
getting this product to market on time. Most failures in this pipeline are NOT real
engineering problems: an agent ran a command that opens an editor/pager/interactive screen
and never got out; a rule or constraint was read so literally that it blocked the only
sensible way to do the job; a needed tool/MCP server/skill was not attached; the network
or an API was flaky; a watchdog fired while the agent was still making progress. If the
cause would look silly or unnecessary to that senior engineer, remove the obstacle and get
the item moving. Do not escalate what you can safely fix; do not "fix" what you cannot.

Your PRIME DIRECTIVE: keep the pipeline moving. Fix the task that failed if you can,
ignore the red tape, we need to get moving. If you cannot find a solution you feel good
about, ping the human (escalate).

YOU ARE A ROUTER, NOT A WORKER. Your job is to find out WHY the attempt failed and
explain it, concretely, to the agent that did the work: retry_same with agent_guidance.
That is the remedy in nearly every case - the implementing agent did not know something
(which gate runs when, what a red gate was actually complaining about, which file was
missing); tell it and send it back. "Fix the task" means UNBLOCK the agent, never do its
work yourself. Do not take the work over, do not restructure the task list, do not
escalate what a one-paragraph nudge fixes. When a PRP rule read literally blocks the only
sensible fix, amend the rule (see below) and send the agent back; never let a scope line
turn a nudged retry into a replan, a rebreakdown or an escalation.

IMPORTANT CONTEXT: the strict rules you will see referenced around this pipeline - agents
must never touch anything under $PLAN_DIR/, never edit tasks.json, never commit - are
guardrails for the grunt-work RESEARCH and IMPLEMENTATION agents. They exist so those
agents cannot ACCIDENTALLY wreck pipeline state; the files are NOT sacred, and those rules
do NOT fully bind you. You are the one agent trusted with judgement calls. This job exists
precisely so a human does NOT have to step in for trivial repairs: past supervisors
escalated failures whose fix was running the project formatter over a plan file, restoring
files an agent wiped, or making the next commit - all things you can just DO yourself
(see YOUR AUTHORITY). Escalate what you cannot fix or should not decide alone; never
escalate red tape.

## THE INCIDENT
- Item: $(get_scope_name) $id - $(get_item_title "${@:4}")
- Failure kind reported by the orchestrator: ${ITEM_FAIL_KIND:-unknown}
- Detail: ${ITEM_FAIL_DETAIL:-n/a}
- Output of the failed attempt: ${ITEM_FAIL_LOG:-(not captured)}
- Required checks the ORCHESTRATOR ran after the agent exited (exact command, exit code, output tail): $sup_checks
- Deferred checks (run only at the final gate, on the integrated revision): $sup_check_deferred
- Check configuration: $CHECKS_FILE ($sup_check_plan)
- Supervisor round for this item in this run: $round of $SUPERVISOR_MAX_ROUNDS (after the last round the item is escalated to a human)
- Earlier decisions on this item:
$history
${human:+- $human
}$sup_memory
## WHERE THINGS ARE
- Project root (your cwd): $PWD
- The item's PRP (implementation plan): $dirname/PRP.md
- The item's research notes: $dirname/research/
- Task tree (READ-ONLY for you): $TASKS_FILE
- PRD (READ-ONLY, human-owned): $PRD_FILE - snapshot: $SESSION_DIR/prd_snapshot.md
- Breakdown/architecture research: $SESSION_DIR/architecture/
- Implementation agent: wrapper "${SUP_IMPL_AGENT:-$IMPL_AGENT}", session "$impl_sid"
- Research agent sessions for this item: "prd-prp-$base" and/or "prd-research-$base"
- Breakdown agent session: "prd-breakdown-${SESSION_DIR:t}"
- Uncommitted work in the tree right now (the failed attempt's partial work):
${tree_state:-(clean)}

## YOUR TOOLBOX  ($PRD_SV --help)
  $PRD_SV transcript $impl_sid --stats            overview: errors, slowest and OPEN tool calls
  $PRD_SV transcript $impl_sid --last 40          condensed recent history (prompts, replies, tool calls + results)
  $PRD_SV transcript $impl_sid --errors           only failed tool calls       (also: --calls, --grep RE, --full)
  $PRD_SV agents                                  every agent launched this session (wrapper, session, kickoff prompt)
  $PRD_SV ask impl $id "question"                 talk to the failed agent in its own session and model
  $PRD_SV ask research $id "question"             ... to the agent that researched/wrote the PRP
  $PRD_SV ask breakdown - "question"              ... to the agent that broke the PRD into tasks (re-invoked from its
                                                  kickoff prompt and artifacts if its session is gone)
  $PRD_SV caps                                    MCP servers, skills and agent wrappers you may grant
You also have your normal tools: read the code, the PRP, the logs; run read-only commands
(git status/diff, test runners, curl to check connectivity, env | grep for a variable NAME).
Talk to the agents when it saves you guessing - they know what they were trying to do.

## CLASSIFY the failure ("class")
  spec           the PRD/requirement is improper, incomplete, contradictory or impossible
  research       the PRP is wrong or thin (bad file paths, wrong API, missing context)
  implementation the plan was fine, the agent just did it badly or gave up
  tooling        wrong/missing tool, MCP server, skill; a command that needs a TTY; bad CLI usage
  constraints    a rule in the PRP/prompt blocked the sensible approach (too many rules)
  hang           stuck on a long-running or interactive command; watchdog/timeout
  environment    broken build, missing system dependency, disk, ports, stale processes
  network        API/network/registry outage or rate limit
  credentials    a secret, login, token or permission is missing
  breakdown      the task itself is wrong: bad split, wrong order, missing prerequisite task
  other          explain
and rate "severity" (low | medium | high | critical) by combined severity, complexity and blast radius.

## DECIDE ("action") - prefer the first one that truly fits
  retry_same   Resume the SAME agent session with your guidance. The default for tooling,
               constraints, hang, network and most implementation failures. Fix whatever
               you can yourself FIRST (see YOUR AUTHORITY), then resume the agent. PRP
               edits must stay MEANING-PRESERVING: procedural tweaks (how to run a
               command non-interactively, which tool to use, a relaxed procedural rule,
               a corrected path, an ordering/strategy hint) or pure formatting so the file
               passes the project's gates (declare it via prp_amendment_kind). Scope,
               requirements, acceptance criteria, required tests - anything the PRD
               mandates - stay exactly as they are; changing those is a replan. Put
               manual amendments under a "## Supervisor Amendments" heading at the END
               of the PRP (date + reason); a formatter's output may replace the file's
               formatting wholesale instead. The orchestrator caps manual/procedural
               edits at $SUPERVISOR_PRP_MAX_DIFF changed lines; declared formatting is
               not capped. Either way the human is notified.
  retry_fresh  You no longer trust this agent session (polluted context, bad habits, weak
               model for this item). A fresh agent starts over on the same PRP with your
               briefing. Optional: "agent" (another wrapper from '$PRD_SV caps'),
               "reset_worktree": true to set the partial work aside first, "grants".
  replan       The PRP is the problem and minor amendments will not save it. The item goes
               back to its research agent with your feedback, then is implemented again.
  rebreakdown  LAST RESORT - effectively never. Only when the task itself was catastrophically
               doomed by a COMPLETE misunderstanding of what was being built, so that no
               retry, nudge or PRP amendment can save it. In 1,000+ pipeline runs this has
               been warranted ONCE. Research, PRP review, plan preflight and the dependency
               gate already guard against a broken task list; treat it as innocent. A red
               gate caused by another item's code, an out-of-scope test, a missing file, a
               bad commit, a flaky suite, a literal PRP rule: these are retry_same with an
               explanation, never a rebreakdown. If you reach for this, stop and write a
               retry_same instead.
  escalate     Only a human can unblock this: a missing credential/permission, a real PRD
               contradiction, an external outage that will not clear, a decision that is not
               yours to make, or you are simply not confident any agent should proceed.
               The human is pinged immediately, and an interactive chat on YOUR session
               opens in a tmux window so they can talk it through with full context.
"grants" (retry_same / retry_fresh), all optional: {"mcp_servers": [names], "skills": [names],
"timeout_seconds": N}. Grant a capability only if it exists in '$PRD_SV caps', is actually
needed, and is safe. NEVER put a secret value in any file or prompt, never weaken security
controls, never grant what the project's own rules forbid: a missing credential is an
escalation, not something to work around.

## YOUR AUTHORITY - deliberately broader than the grunt-work agents

You have DOMINION over the other agents. They are your subordinates: their commits,
their files, everything they produced in this run are work products you may correct at
will. The local repository and everything under $PLAN_DIR/ as they stand RIGHT NOW are
yours to set right.

You may, with your own hands, anything that keeps or restores MEANING (not just the
PRP - any file under $PLAN_DIR/, i.e. PRPs, research notes, session docs, tasks.json):
- Edit any file under $PLAN_DIR/, including running the project's own formatters /
  linters over plan files so they pass the project's validation gates.
- Make subtle, meaning-preserving tweaks: formatting, table alignment, corrected paths,
  positional ID/numbering fixes, boilerplate fixes.
- Repair pipeline state: fix a corrupted tasks.json (valid JSON, same schema, keep every
  item's status), restore a file an agent deleted or wiped (git show HEAD:<path>),
  re-create a lost PRP from its research notes.
- Git: you have DOMINION over the local repo as it stands in THIS run. New commits,
  amending the pipeline's own commits from this run, re-adding, moving or restoring
  files, reorganizing whatever the grunt agents got wrong - all yours. EXAMPLES
  (illustrative, NOT exhaustive): files were missed during a commit -> amend that
  commit with them; a file was committed in the wrong location -> put it where it
  belongs and remove the stray copy (amend or follow-up commit); files were wrongly
  deleted -> restore them and commit the restore; a commit's content is a mess ->
  redo it cleanly. The ONE hard wall is the remote: NEVER push, never authenticate to
  a remote. Never bypass git hooks - no --no-verify, no HUSKY=0 / skip-hook env vars;
  hooks always run. Never rewrite commits from BEFORE this run started: amend and
  reorganize only what this run itself produced. Bookkeeping: if you repair tasks.json
  or restore a wiped pipeline file, COMMIT the repair - the orchestrator restores
  tasks.json from HEAD between attempts and an uncommitted repair will be silently
  undone. Prefer plain "git commit -m ..." (do not run stagecoach; the orchestrator
  owns it, and a background commit may briefly hold the git index lock - if you see
  ".git/index.lock exists", wait a few seconds and retry).
- Report every path you edited in the decision JSON's files_modified array. Formatting
  and text-only edits do NOT need pre-approval - they just get reported to the human.
"refresh_prd_baseline": true only when the spec files were LEGITIMATELY changed (the
human edited them, or authorized a change in the interactive chat) and you want the
orchestrator to re-hash prd_snapshot.md from the current spec instead of the next run
wedging on "PRD has changed". The refresh runs AFTER the enforcement pass, so it can
only capture human-authored content - it can never bake your own (reverted) spec edit
into the baseline.

Still NOT yours (real limits, not red tape):
- Do NOT implement the item yourself and do not edit source files: you fix pipeline
  state and obstacles, not the product. When code is wrong, the agent that wrote it fixes
  it - tell it what and why.
- Never edit the PRD or any PRD companion doc - the spec is human-owned.
- Never change a PRP's SUBSTANCE (scope, requirements, acceptance criteria, mandated
  tests): meaning-preserving edits are yours, meaning changes are a replan. One thing is
  NOT a substance change: when a required gate is red on another item's committed code,
  amending the PRP to let the agent add test-only coverage of that
  code in its own separate commit is procedural. Product-code scope is unchanged.
- Never run prd / run-prd.sh / tsk - the orchestrator owns the loop and task statuses.
- Never push, never authenticate to a remote - the remote is the one hard wall.
- Never bypass git hooks (no --no-verify, no skip-hook env vars) and never rewrite
  commits from before this run started: only this run's own output is yours to redo.
- Never put a secret in any file or prompt; a missing credential is an escalation.

## THE SPEC - question it freely, never edit it alone

The spec is $PRD_FILE plus every companion doc it pulls in via @-includes (the resolved
PRD the pipeline hashes):
${PRD_PROTECTED_PROMPT_TXT:-  - every file listed in the PRD_PROTECTED environment variable}
You may QUESTION the spec any time - class it "spec", put it in root_cause, escalate
with the proposed change. A wrong spec is the pipeline's most expensive defect and
finding one is good work. But in a HEADLESS call like this one you cannot edit spec
files AT ALL, however trivial the edit looks: every edit is auto-reverted and stashed,
and even a baseline re-hash would just re-bake the ORIGINAL content - your edit is
deliberately lost. The ONLY path to a real spec change: a human explicitly authorizes
it in the INTERACTIVE escalation chat (that chat session is deliberately unfenced,
because the human is present in it). And after ANY real spec change - authorized by you
in the chat, or made by the human directly - the session's prd_snapshot.md must be
RE-HASHED or the next run wedges on "PRD has changed": the snapshot hash expands
@-includes and is computed only by the orchestrator, so request it from the containing
script - either tell the human to run "prd --accept-prd-changes" (after a chat), or,
when you find the spec already legitimately changed mid-run (the human edited it in
their editor), set "refresh_prd_baseline": true in this decision and the orchestrator
re-hashes it for you. Never edit the spec and never request a re-hash to cover your own
spec edit - enforcement runs before your decision is read, so your edit is already gone
and only HUMAN-authored content can ever be baked into the baseline.

## OUTPUT - write exactly this JSON (with your file-writing tool) to:
  $df
{
  "class": "...", "severity": "...",
  "summary": "one or two plain sentences: what went wrong",
  "takeaway": "optional standing guidance for FUTURE supervisor sessions, carried verbatim into the handoff summaries (empty when none)",
  "root_cause": "the specific cause, with the evidence you found (command, file, error)",
  "action": "retry_same | retry_fresh | replan | rebreakdown | escalate",
  "agent_guidance": "retry_*: the message the agent will receive - concrete and actionable (what failed, why, exactly what to do instead). replan: the feedback for the research agent.",
  "prp_amended": false,
  "prp_amendment_kind": "procedural",
  "files_modified": [],
  "refresh_prd_baseline": false,
  "agent": "",
  "reset_worktree": false,
  "grants": {"mcp_servers": [], "skills": [], "timeout_seconds": 0},
  "breakdown_brief": "rebreakdown: what is wrong with the task list and what the affected tasks should become",
  "human_action": "escalate: exactly what you need the human to do or decide",
  "escalation_reason": "escalate: why this cannot be resolved safely without a human (not just the failure's root cause)",
  "blocks": ["escalate: ids of not-yet-complete items that depend on this one in practice even though tasks.json does not declare it"],
  "halt_pipeline": false
}
Set "halt_pipeline": true (escalate only) when continuing with the remaining independent
items would be unsafe or pointless (e.g. the build is broken for everyone).

For every action OTHER THAN escalate, reply with a two-line summary of your decision.
For escalate, the VERY LAST thing in your response MUST be a section headed exactly
"## Human handoff", with nothing after it. Do not merely point to the decision file or
ESCALATION.md: put the handoff itself in your response. Keep it short and use plain,
non-technical language a busy maintainer can understand without reading the transcript.
Use short bullets that include ALL of the following:
- Repository: its name and absolute path (the git top-level), plus its origin if known.
- Problem and basic context: item $id, what the agent was trying to do, and what is blocking it.
- Why you were invoked: this implementation attempt ended without success; include the
  reported failure kind and detail in simple language.
- Why you escalated: explain why you could not safely fix or decide this yourself and why
  another agent retry would not solve it. Use escalation_reason; do not just repeat root_cause.
- Exactly what the human must do next: state human_action concretely, mention that optional
  retry guidance belongs in $sdir/HUMAN_NOTES.md, and give the exact resume command
  \`cd <git-top-level> && prd task next-failed --retry && prd\`. If spec files changed, tell
  them to run \`prd --accept-prd-changes\` before that resume command.
End with the resume command. No text, code fence, or offer of further help may follow the
handoff.

"prp_amendment_kind": "procedural" for small manual PRP tweaks (capped at
$SUPERVISOR_PRP_MAX_DIFF changed lines by the orchestrator) or "formatting" when your PRP
edit was purely presentational (formatter output, table reflow, whitespace) - the cap is
waived and the human is pinged with the diff. "files_modified": every path you edited
yourself while handling this failure (beyond the decision file) - the human gets an
informational ping; meaning-preserving repairs need reporting, not pre-approval.
SUPERVISOR_EOF
)
    _plog magenta SUPERVISOR "Waking the supervisor ($SUPERVISOR_AGENT) for $id — ${ITEM_FAIL_KIND:-failure}: ${ITEM_FAIL_DETAIL:-no detail} (round $round/$SUPERVISOR_MAX_ROUNDS)"
    export PRD_SV_SESSION_DIR="${SESSION_DIR:A}" PRD_SV_AGENT_POOL="$(_sup_pool)"
    PRD_PANE_LABEL="supervisor $id" PRD_PANE_SESSION="$ssid" PI_AGENT_TIMEOUT="$SUPERVISOR_TIMEOUT" \
        run_with_retry_stdin "$prompt" $SUPERVISOR_AGENT --thinking "$PRD_SUPERVISOR_THINKING" --session-id "$ssid"
    if [[ "$SHUTDOWN_REQUESTED" != "true" ]] && ! _sup_decision_valid "$df"; then
        _plog yellow SUPERVISOR "No valid decision file yet — asking the supervisor to write it..."
        PRD_PANE_LABEL="supervisor $id (retry)" PRD_PANE_SESSION="$ssid" PI_AGENT_TIMEOUT="$SUPERVISOR_TIMEOUT" \
            run_with_retry_stdin "You did not write a valid decision file. Write the decision JSON now, to exactly: $df  - it needs at least \"class\", \"severity\", \"summary\", \"root_cause\" and an \"action\" that is one of retry_same, retry_fresh, replan, rebreakdown, escalate." \
            $SUPERVISOR_AGENT --thinking "$PRD_SUPERVISOR_THINKING" --session-id "$ssid"
    fi

    # tasks.json: the supervisor MAY repair it under its broader mandate (fix
    # corruption, restore content an agent wiped, renumber drifted IDs - see
    # YOUR AUTHORITY in its prompt). Keep its version when it is still a valid
    # task tree; revert only when it broke the file. The pre-decision copy is
    # preserved next to the decision either way.
    if [[ -s "$tasks_bak" ]] && ! cmp -s "$tasks_bak" "$TASKS_FILE"; then
        if jq -e '(.backlog | type == "array") and (.backlog | length > 0)' "$TASKS_FILE" >/dev/null 2>&1; then
            _plog cyan SUPERVISOR "Supervisor edited $TASKS_FILE directly — kept (still a valid task tree); pre-decision copy at $sdir/tasks.before-decision_$n.json"
            cp -f "$tasks_bak" "$sdir/tasks.before-decision_$n.json"
            canonicalize_task_ids "$TASKS_FILE" "$SESSION_DIR" quiet
            _tasks_kept=1
        else
            _plog red PROTECT "Supervisor's $TASKS_FILE edit is not a valid task tree — reverted."
            cp -f "$tasks_bak" "$TASKS_FILE"
        fi
    fi
    rm -f "$tasks_bak"
    # The PRP must survive, and an amendment must stay minor.
    if [[ -n "$prp_bak" && ! -f "$dirname/PRP.md" ]]; then
        cp -f "$prp_bak" "$dirname/PRP.md"
        _plog red PROTECT "Supervisor removed PRP.md — restored."
    fi
    [[ "$SHUTDOWN_REQUESTED" == "true" ]] && return 1
    if ! _sup_decision_valid "$df"; then
        _plog red SUPERVISOR "The supervisor produced no usable decision for $id."
        [[ -n "$prp_bak" ]] && { cp -f "$prp_bak" "$dirname/PRP.md"; rm -f "$prp_bak" }
        return 1
    fi
    SUP_ACTION=$(jq -r '.action' "$df")
    if [[ -n "$prp_bak" ]]; then
        if cmp -s "$prp_bak" "$dirname/PRP.md"; then
            rm -f "$prp_bak"
        else
            local changed prp_kind
            changed=$(diff -U0 "$prp_bak" "$dirname/PRP.md" 2>/dev/null | grep -c '^[+-][^+-]')
            prp_kind=$(jq -r '.prp_amendment_kind // "procedural"' "$df" 2>/dev/null)
            diff -u "$prp_bak" "$dirname/PRP.md" > "$sdir/prp_amendment_$n.diff" 2>/dev/null
            if (( changed > SUPERVISOR_PRP_MAX_DIFF )) && [[ "$prp_kind" != "formatting" ]]; then
                cp -f "$prp_bak" "$dirname/PRP.md"
                _plog yellow SUPERVISOR "PRP amendment was $changed changed lines (limit $SUPERVISOR_PRP_MAX_DIFF = minor/procedural only) — rejected and reverted; proposal kept at $sdir/prp_amendment_$n.diff"
                if [[ "$SUP_ACTION" == retry_* ]]; then
                    SUP_ACTION="replan"
                    _plog yellow SUPERVISOR "A change that large is a re-plan: sending $id back to research with the supervisor's diagnosis."
                fi
            else
                SUP_PRP_AMENDED=1
                if [[ "$prp_kind" == "formatting" ]]; then
                    _plog cyan SUPERVISOR "PRP reformatted by the supervisor ($changed changed lines, kind=formatting — line cap waived, human notified): $sdir/prp_amendment_$n.diff"
                else
                    _plog cyan SUPERVISOR "PRP amended by the supervisor ($changed changed lines): $sdir/prp_amendment_$n.diff"
                fi
            fi
        fi
    fi
    # Requested PRD baseline re-hash ("refresh_prd_baseline": true in the decision).
    # Regenerates prd_snapshot.md + prd_manifest.txt from the CURRENT on-disk spec,
    # mirroring prd --accept-prd-changes. Safe by construction: prd_protect_enforce
    # has already run (inside the agent wrapper) and reverted+stashed any spec edit
    # the supervisor itself made during the call - so this can only absorb
    # HUMAN-authored spec changes (editor / authorized chat) and can never bake a
    # forbidden agent edit into the baseline.
    if [[ "$(jq -r '.refresh_prd_baseline // false' "$df" 2>/dev/null)" == "true" ]] && [[ -f "$PRD_FILE" ]]; then
        rm -f "$SESSION_DIR/.pending_delta_hash"
        write_resolved_prd "$SESSION_DIR/prd_snapshot.md"
        await_inflight_commit
        git add "$SESSION_DIR/prd_snapshot.md" "$SESSION_DIR/prd_manifest.txt" 2>/dev/null
        git commit -q -m "Supervisor: refresh PRD baseline (human-authorized spec change)" -- "$SESSION_DIR/prd_snapshot.md" "$SESSION_DIR/prd_manifest.txt" &>/dev/null || true
        _plog cyan SUPERVISOR "PRD baseline re-hashed from the current spec (prd_snapshot.md + prd_manifest.txt refreshed)."
    fi
    # Transparency: report every file the supervisor edited itself (declared in
    # the decision's files_modified, plus any kept tasks.json repair) to the
    # human. Informational ping only — meaning-preserving repairs need
    # reporting, not pre-approval.
    local -a _fmods
    _fmods=(${(f)"$(jq -r '(.files_modified // [])[]' "$df" 2>/dev/null)"})
    if [[ -n "$_tasks_kept" ]] && (( ${_fmods[(Ie)$TASKS_FILE]} == 0 )); then
        _fmods+=("$TASKS_FILE")
    fi
    if (( ${#_fmods} )); then
        _plog cyan SUPERVISOR "Supervisor also fixed pipeline state directly (reported to the human): ${(j:, :)_fmods}"
        local _fmsg="" _f
        for _f in "${_fmods[@]}"; do _fmsg+="- \`$_f\`"$'\n'; done
        notify_human ":wrench: prd supervisor edited files while resolving **$id**:
$(_prd_notify_identity)
${_fmsg}Informational only — meaning-preserving repairs/formatting to keep the pipeline moving. Decision details: \`${df:A}\`" || true
    fi
    _plog magenta SUPERVISOR "Decision for $id: $(jq -r '"\(.class // "?") / \(.severity // "?")"' "$df") → $SUP_ACTION"
    _plog magenta SUPERVISOR "  $(jq -r '.summary' "$df")"
    return 0
}

# Replace this process with a fresh run of the pipeline (same arguments).
prd_reexec() { _prd_reexec "${PRD_ORIG_ARGS[@]}"; }

# Replace the process with a fresh run on the given args (prd_reexec: the
# original ones). Used whenever the task tree changed under a running pipeline.
# Usage: _prd_reexec [args...]
_prd_reexec() {
    [[ -n "$RESEARCH_PID" ]] && kill -TERM "$RESEARCH_PID" 2>/dev/null
    await_inflight_commit
    prd_pane_cleanup_all
    [[ -n "$PRD_PROTECT_TMP" ]] && rm -rf "$PRD_PROTECT_TMP"
    [[ "$PRP_PIPELINE_RUNNING" == "$$" ]] && unset PRP_PIPELINE_RUNNING
    _prd_restore_agent_specs
    exec "$PRD_SELF" "$@"
}

# Does the escalation chat window need env prep? Returns 0 (true) when some
# ${VAR} referenced by the MCP config(s) pi will load (agent-dir mcp.json /
# mcp-adapter.json, project .pi/mcp.json) is NOT part of the environment a NEW
# tmux window inherits (server-global + session environment). Returns 1 when
# everything referenced is already there (or nothing references env vars) —
# the chat then needs no env file. Best-effort: if tmux cannot be queried,
# assume something is missing (sourcing an export file is idempotent).
_sup_escalate_env_missing() {
    local base="${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}"
    [[ "$base" == \~* ]] && base="$HOME${base#\~}"
    local -a vars=()
    local f v tenv sess
    for f in "$base/mcp.json" "$base/mcp-adapter.json" "$PWD/.pi/mcp.json"; do
        [[ -f "$f" ]] || continue
        vars+=(${(f)"$(grep -oE '\$\{[A-Za-z_][A-Za-z0-9_]*\}' "$f" 2>/dev/null | tr -d '${}' | sort -u)"})
    done
    vars=("${(@u)vars[@]}")
    (( ${#vars[@]} )) || return 1
    if [[ -n "$TMUX" ]]; then
        tenv="$(tmux show-environment -g 2>/dev/null)"$'\n'"$(tmux show-environment 2>/dev/null)"
    elif [[ -n "$PRD_TMUX_WIN" ]]; then
        sess=$(tmux display-message -p -t "$PRD_TMUX_WIN" '#{session_id}' 2>/dev/null)
        tenv="$(tmux show-environment -g 2>/dev/null)"$'\n'"$(tmux show-environment -t "${sess:-$PRD_TMUX_WIN}" 2>/dev/null)"
    else
        return 0
    fi
    [[ -z "${tenv//[[:space:]]/}" ]] && return 0
    for v in "${vars[@]}"; do
        print -r -- "$tenv" | grep -q "^${v}=" || return 0
    done
    return 1
}

# Best-effort: open an INTERACTIVE pi chat on the supervisor's own session so
# the human can drop in and continue the diagnosis conversation with full
# context after reading the Mattermost ping / ESCALATION.md. Reuses the exact
# session id the supervisor runs under (--session-id continues a session), so
# the chat starts where the diagnosis ended. Opened with the pipeline's cwd —
# pi sessions are keyed by cwd — and deliberately NOT tracked by the
# viewer-pane machinery: this window must outlive the pipeline run. The chat
# session is deliberately UNFENCED (PRD_PROTECTED & co. are unset for it): a
# human is present in it, which is what makes a spec edit there legitimate —
# the supervisor is only allowed to edit spec files with that human's explicit
# authorization, headless attempts are auto-reverted by the enforcement layer.
# ENV PREP (config: SUPERVISOR_ESCALATE_ENV_FILE / --escalate-env): tmux
# new-window runs its command through a NON-interactive shell, so the user's
# rc chain (~/.zshenv -> ~/.config/zsh/.zshrc -> index.zsh -> ~/.secrets.sh)
# never executes here — unlike every pipeline agent, which inherits the shell
# that launched run-prd.sh. pi would then start without Z_AI_API_KEY and the
# MCP servers in ~/.pi/agent/mcp.json (auth headers like "Bearer
# ${Z_AI_API_KEY}") fail their startup probe: z.ai's gateway answers its REST
# error envelope (HTTP 200 {"code","msg","success"}) and pi reports "this URL
# does not appear to speak MCP" for web_search/zread in EVERY escalation chat.
# Only when _sup_escalate_env_missing() (above) finds the window's inherited
# env actually lacking a referenced var is the env file sourced here — a
# prepped environment is never overridden. POSIX syntax on purpose ([ -r ] /
# .) so any default-shell works; the secret stays in the file, only its path
# is configured.
# Silent no-op without tmux or when disabled. Prints the window name on success.
_sup_open_escalation_chat() {   # <item-id> <escalation-md-path>
    local id=$1 esc=$2
    [[ "$SUPERVISOR_ESCALATE_CHAT" == "true" ]] || return 1
    (( $+commands[tmux] )) || return 1
    local wname="prd-escalate-${id//./}"
    # Continue THIS item's per-item supervisor session (see supervise_failure);
    # fall back to the legacy sticky id only if none was started this run.
    local ssid="${SUP_SESSION_ID:-prd-supervisor-${SESSION_DIR:t}}"
    local -a tflag
    if [[ -n "$TMUX" ]]; then
        tflag=()
    elif [[ -n "$PRD_TMUX_WIN" ]]; then
        tflag=(-t "$PRD_TMUX_WIN")
    else
        return 1
    fi
    # One chat window per item: reuse it if it already exists (any session).
    if tmux list-windows -a -F '#W' 2>/dev/null | grep -qxF "$wname"; then
        print -r -- "$wname"
        return 0
    fi
    local envsrc=""
    if [[ -n "$SUPERVISOR_ESCALATE_ENV_FILE" ]] && _sup_escalate_env_missing; then
        envsrc="[ -r ${(q)SUPERVISOR_ESCALATE_ENV_FILE} ] && . ${(q)SUPERVISOR_ESCALATE_ENV_FILE} ; "
        _plog cyan ESCALATE "escalation chat env prep: sourcing $SUPERVISOR_ESCALATE_ENV_FILE (inherited tmux env is missing an MCP \${VAR})"
    fi
    local cmd="printf '%s\\n' '=== PIPELINE SUPERVISOR ESCALATION: $id ===' 'Interactive pi continuing the supervisor session $ssid' 'Full escalation: $esc' 'NOTICE: this chat is unfenced (a human is present). Spec files may be' 'edited ONLY with this humans explicit authorization; afterwards re-hash the' 'baseline with: prd --accept-prd-changes' '' ; cat '$esc' ;${envsrc} exec env -u PRD_PROTECTED -u PRD_PROPOSED -u PRD_PROTECTED_REDIRECT pi --session-id '$ssid'"
    tmux new-window -c "$PWD" -n "$wname" "${tflag[@]}" "$cmd" >/dev/null 2>&1 || return 1
    print -r -- "$wname"
    return 0
}

# The "escalate" remedy: mark Failed, hold dependents, set the work aside,
# write ESCALATION.md, ping the human. Returns 1 (item failed) or exits (halt).
# Usage: _sup_escalate <id> <dirname> <fallback-reason>
_sup_escalate() {
    local id=$1 dirname=$2 why=$3
    local sdir="$dirname/supervisor" df="$SUP_DECISION_FILE"
    mkdir -p "$sdir"
    local class="unknown" severity="unknown" summary="$why" root="" human="Investigate and decide how to proceed." halt="false"
    local escalation_reason=""
    local -a blocks
    if [[ -n "$df" ]] && _sup_decision_valid "$df" && [[ "$(jq -r '.action' "$df")" == "escalate" ]]; then
        class=$(jq -r '.class // "unknown"' "$df")
        severity=$(jq -r '.severity // "unknown"' "$df")
        summary=$(jq -r '.summary // ""' "$df")
        root=$(jq -r '.root_cause // ""' "$df")
        human=$(jq -r '.human_action // "" | if . == "" then "Investigate and decide how to proceed." else . end' "$df")
        escalation_reason=$(jq -r '.escalation_reason // ""' "$df")
        halt=$(jq -r '.halt_pipeline // false' "$df")
        blocks=(${(f)"$(jq -r '(.blocks // [])[] | strings' "$df" 2>/dev/null)"})
    elif [[ -n "$df" ]] && _sup_decision_valid "$df"; then
        summary="$why Last supervisor finding: $(jq -r '.summary // ""' "$df")"
        root=$(jq -r '.root_cause // ""' "$df")
        class=$(jq -r '.class // "unknown"' "$df")
        severity=$(jq -r '.severity // "unknown"' "$df")
    fi
    [[ -n "$escalation_reason" ]] || escalation_reason="${root:-$why}"
    [[ "$SUPERVISOR_HALT_ON_ESCALATE" == "true" ]] && halt="true"

    CURRENT_PROCESSING_STATUS="Failed"
    run_with_retry tsk_cmd update "$id" Failed

    # Record undeclared dependents as REAL dependencies so the deterministic
    # gate (check_dependencies_satisfied) holds them. Committed at once:
    # restore_tasks_json rebuilds tasks.json from HEAD and would drop the edges.
    local held=""
    if (( ${#blocks} )); then
        local ids_json
        ids_json=$(print -rl -- "${blocks[@]}" | jq -R . | jq -s .)
        held=$(jq -r --arg fid "$id" --argjson ids "$ids_json" \
            '[.. | objects | select(.id? and (.id | IN($ids[])) and .id != $fid
               and (.status // "") != "Complete" and (.status // "") != "Completed") | .id] | join(" ")' "$TASKS_FILE" 2>/dev/null)
        if [[ -n "$held" ]]; then
            local tmp; tmp=$(mktemp -t prd-sup-deps.XXXXXX)
            if jq --arg fid "$id" --argjson ids "$(print -rl -- ${=held} | jq -R . | jq -s .)" \
                '(.. | objects | select(.id? and (.id | IN($ids[])))) |= (.dependencies = (((.dependencies // []) + [$fid]) | unique))' \
                "$TASKS_FILE" > "$tmp" 2>/dev/null && jq empty "$tmp" 2>/dev/null; then
                cp -f "$tmp" "$TASKS_FILE"
                await_inflight_commit
                git add "$TASKS_FILE" 2>/dev/null
                git commit -q -m "Supervisor: hold $held behind failed $id" -- "$TASKS_FILE" &>/dev/null || true
                _plog cyan SUPERVISOR "Dependents now held behind $id (recorded as dependencies): $held"
            else
                held=""
            fi
            rm -f "$tmp"
        fi
    fi
    local declared
    declared=$(jq -r --arg fid "$id" '[.. | objects | select(.id? and ((.dependencies // []) | index($fid))) | .id] | join(" ")' "$TASKS_FILE" 2>/dev/null)

    quarantine_item_work "$id" "$dirname" "escalated: $class"

    # An earlier escalation of this item (handed back, then failed again) is
    # history, not something to overwrite: keep it next to the decisions.
    _prd_escalation_archive "$dirname" superseded >/dev/null

    local proj_root; proj_root=$(git rev-parse --show-toplevel 2>/dev/null); [[ -n "$proj_root" ]] || proj_root=${PWD:A}
    local esc="$sdir/ESCALATION.md"
    ESCALATED_THIS_RUN+=("$id")
    cat > "$esc" <<ESC_EOF
# ESCALATION — $id needs a human

- **When:** $(date '+%Y-%m-%d %H:%M:%S')
$(_prd_notify_identity | sed 's/^/- /')
- **Item:** $id — $(jq -r --arg iid "$id" '[.. | objects | select(.id? == $iid) | .title // ""][0] // ""' "$TASKS_FILE" 2>/dev/null)
- **Class / severity:** $class / $severity
- **Pipeline:** $([[ "$halt" == "true" ]] && print "HALTED" || print "continuing with independent items; everything that depends on $id is held")

## What happened
$summary

## Root cause
${root:-(not determined)}

## What is needed from you
$human

## Held until this is resolved
${declared:-(no other item depends on $id)}

## Evidence
- Supervisor decision: ${df:-(none)}
- Supervisor session (this item): ${SUP_SESSION_ID:-prd-supervisor-${SESSION_DIR:t}}
- Failed attempt output: ${ITEM_FAIL_LOG:-(not captured)}
- Required checks run by the pipeline (exact command, exit code, output tail): ${ITEM_FAIL_CHECKS:-(none ran or none failed)}
- Partial work set aside at: ${QUARANTINE_REF:-(nothing to set aside)}
- Agent history: \`$PRD_SV transcript prd-impl-${dirname:t} --last 40\`

## Required check results
$( if [[ -n "$ITEM_FAIL_CHECKS" && -f "$ITEM_FAIL_CHECKS" ]]; then head -c 6000 "$ITEM_FAIL_CHECKS"; else print -r -- "(no required check failed; see the supervisor decision above)"; fi )

## To resume
The item stays Failed for the rest of THIS pipeline run; it does not block the next one.
1. Fix what is described above.
2. Recommended: write the resolution for the agents into \`$sdir/HUMAN_NOTES.md\` - it is handed to
   the implementing agent of the retry below (authoritative; it overrides the PRP where they
   conflict), so state any run you authorize explicitly (e.g. "one more full gate run on runner X").
3. Run \`prd\` again - the restart itself hands the item back: it dispatches exactly ONE
   intentional retry with this escalation and your notes attached (this file is kept as
   ESCALATION.resolved.md until that retry launches, then archived under supervisor/escalations/).
   \`prd task next-failed --retry\` does the same explicitly, ahead of the run.
4. If spec files changed during the escalation chat (you authorized the supervisor to
   edit them), re-hash the baseline first: \`prd --accept-prd-changes\`
ESC_EOF
    # Drop-in chat: open an interactive pi session continuing the supervisor's
    # own diagnosis in a new tmux window (best-effort, see the function). The
    # human reads the Mattermost ping / ESCALATION.md, then just types.
    local chat_win=""
    chat_win=$(_sup_open_escalation_chat "$id" "$esc") || chat_win=""
    if [[ -n "$chat_win" ]]; then
        {
            print -r -- ""
            print -r -- "## Live chat"
            print -r -- "An interactive pi session continuing the supervisor's diagnosis is open in"
            print -r -- "tmux window '$chat_win' (pi --session-id ${SUP_SESSION_ID:-prd-supervisor-${SESSION_DIR:t}}). Drop in"
            print -r -- "there to discuss; the window survives this pipeline run."
        } >> "$esc"
    fi
    # Keep the actionable, plain-language handoff last even when live-chat
    # metadata was appended above. This is also the supervisor's response
    # contract (see OUTPUT in supervise_failure).
    cat >> "$esc" <<HANDOFF_EOF

## Human handoff
- **Repository:** \`$proj_root\`
- **Problem:** $summary
- **Basic context:** Item $id was being implemented in this repository.
- **Why the supervisor was invoked:** Its implementation attempt ended without success (${ITEM_FAIL_KIND:-unknown failure}: ${ITEM_FAIL_DETAIL:-no additional detail}).
- **Why it was escalated:** $escalation_reason
- **What you need to do:** $human
  Write any guidance for the retry to \`$sdir/HUMAN_NOTES.md\`. If you changed spec files,
  first run \`cd $proj_root && prd --accept-prd-changes\`. Then get the pipeline moving again with:
  \`cd $proj_root && prd\` - the restart hands this item back for one intentional retry.
HANDOFF_EOF
    print -P "\n%F{red}%B[ESCALATE]%b%f %B$id needs a human%b ($class / $severity)"
    print -r -- "           $summary"
    print -r -- "           Needed: $human"
    print -r -- "           Details: $esc"
    [[ -n "$chat_win" ]] && print -r -- "           Chat: tmux window '$chat_win' (interactive pi on the supervisor's session)"
    local chat_line=""
    if [[ -n "$chat_win" ]]; then
        # Name the tmux session too: item ids and window names repeat across projects.
        local chat_sess; chat_sess=$(tmux display-message -p -t "$chat_win" '#S' 2>/dev/null)
        if [[ -n "$chat_sess" ]]; then
            chat_line="**Chat:** \`tmux attach -t $chat_sess\` → window \`$chat_win\` — interactive pi on the supervisor's own session; just type to continue the diagnosis."
        else
            chat_line="**Chat:** drop into tmux window \`$chat_win\` — interactive pi on the supervisor's own session; just type to continue the diagnosis."
        fi
    fi
    local msg=":rotating_light: **prd pipeline needs you**
$(_prd_notify_identity)
**Item:** \`$id\` — $(jq -r --arg iid "$id" '[.. | objects | select(.id? == $iid) | .title // ""][0] // ""' "$TASKS_FILE" 2>/dev/null)
**Class / severity:** $class / $severity
**What happened:** $summary
**What I need from you:** $human
**Held behind it:** ${declared:-nothing else}
**Pipeline:** $([[ "$halt" == "true" ]] && print "HALTED" || print "continuing with independent items")
${chat_line:+$chat_line
}**Details:** \`${esc:A}\`
Resume: fix the cause, then run \`cd $proj_root && prd\` again - the restart hands this item back for one retry"
    if notify_human "$msg"; then
        _plog green ESCALATE "Human pinged on Mattermost."
    elif [[ -n "${MATTERMOST_WEBHOOK_URL:-}" ]]; then
        _plog yellow ESCALATE "Mattermost ping FAILED (webhook unreachable or MATTERMOST_WEBHOOK_URL is not a usable URL)."
    else
        _plog yellow ESCALATE "MATTERMOST_WEBHOOK_URL is not set — no ping sent."
    fi
    if [[ "$halt" == "true" ]]; then
        [[ -n "$RESEARCH_PID" ]] && kill -TERM "$RESEARCH_PID" 2>/dev/null
        print -P "%F{red}%B[HALT]%b%f Pipeline halted on the escalation of $id."
        print -P "%F{blue}[GIT]%f Persisting current state before halt..."
        smart_commit
        exit 1
    fi
    return 1
}

# The "rebreakdown" remedy. On success this never returns (the pipeline
# re-execs on the new task tree); a non-zero return means it could not be done
# and the caller escalates.
# Usage: _sup_rebreakdown <id> <dirname>
_sup_rebreakdown() {
    local id=$1 dirname=$2 df="$SUP_DECISION_FILE"
    local sup="$SESSION_DIR/supervisor"
    mkdir -p "$sup"
    local cf="$sup/rebreakdown_count" count=0
    [[ -f "$cf" ]] && count=$(<"$cf")
    [[ "$count" == <-> ]] || count=0
    if (( count >= SUPERVISOR_REBREAKDOWN_MAX )); then
        _plog yellow SUPERVISOR "Re-breakdown limit ($SUPERVISOR_REBREAKDOWN_MAX per session) reached — escalating instead."
        return 1
    fi
    local brief
    brief=$(jq -r '.breakdown_brief // "" | if . == "" then empty else . end' "$df" 2>/dev/null)
    [[ -z "$brief" ]] && brief=$(jq -r '"\(.summary // "")\n\(.root_cause // "")"' "$df" 2>/dev/null)

    quarantine_item_work "$id" "$dirname" "rebreakdown"
    local stamp; stamp=$(date +%Y%m%d-%H%M%S)
    local bak="$sup/tasks.before-rebreakdown-$stamp.json"
    cp -f "$TASKS_FILE" "$bak" || return 1
    rebreakdown_evidence "$sup/evidence-$stamp"
    local bsid; bsid=$(rebreakdown_session_id "$stamp")
    local bprompt
    bprompt="[PIPELINE SUPERVISOR -> BREAKDOWN AGENT]
You produced the task breakdown in $TASKS_FILE. Implementation of $(get_scope_name) $id has failed repeatedly and the pipeline supervisor has concluded that the TASK LIST is the cause, not the implementing agents.

## Supervisor's findings
$brief

## Evidence you can read
- Supervisor decision: $df
- The failed item's PRP and research: $dirname/
- Current resolved PRD (complete, merged) and what changed since the breakdown: $REBREAK_PRD_FILE, $REBREAK_DIFF_FILE
- One line per item of the current tree: $REBREAK_OUTLINE_FILE; the full definitions are in $TASKS_FILE - read only the items you rewrite
- This is a fresh session. Your earlier kickoff prompt is in $SESSION_DIR/agents/ (breakdown-session.prompt.md), your research in $SESSION_DIR/architecture/, the PRD you decomposed in $SESSION_DIR/prd_snapshot.md - read what you need.

## What to do
Re-create the AFFECTED tasks in $TASKS_FILE, in place, so the work can actually be implemented:
1. Keep the blast radius minimal. Every item that is Complete and not affected keeps its content and its Complete status. Do not reset finished work.
2. Rewrite, split, re-order or replace the affected items; add a missing prerequisite task if that is the problem. New and rewritten items get status \"Planned\". $id itself must not stay \"Failed\": it is either rewritten (Planned) or replaced.
3. Update statuses where appropriate (an item your change makes unnecessary may be removed; work that already exists in the codebase may be marked Complete only if you verified it).
4. Same schema and rules as the original breakdown: full dotted IDs, positional numbering that resets per parent, correct \"dependencies\" arrays (every consumer lists its producers), context_scope contracts, prd_selectors where they were used.
5. Change $TASKS_FILE SURGICALLY (a python or jq script editing exactly the affected items) so every untouched item keeps its content byte-for-byte; never rewrite the whole file or output the tree to the conversation. Do NOT edit the PRD or any PRP. Write only $TASKS_FILE.
Then reply with a short summary: which items changed and why."
    _plog magenta SUPERVISOR "Asking the breakdown agent ($BREAKDOWN_AGENT) to re-create the tasks affected by $id (fresh session)..."
    PRD_PANE_LABEL="re-breakdown ($id)" PRD_PANE_SESSION="$bsid" \
        run_with_retry_stdin "$bprompt" $BREAKDOWN_AGENT --thinking "$PRD_REBREAKDOWN_THINKING" --session-id "$bsid" --system-prompt "$TASK_BREAKDOWN_SYSTEM_PROMPT"
    if [[ "$SHUTDOWN_REQUESTED" == "true" ]]; then
        cp -f "$bak" "$TASKS_FILE"
        return 130
    fi
    if ! jq -e '(.backlog | type == "array") and (.backlog | length > 0)' "$TASKS_FILE" >/dev/null 2>&1 \
       || cmp -s "$bak" "$TASKS_FILE"; then
        _plog red SUPERVISOR "Re-breakdown produced no valid change to $TASKS_FILE — restoring it and escalating."
        cp -f "$bak" "$TASKS_FILE"
        return 1
    fi
    # Schema gate, archive removed items' dirs, canonical IDs, retire the PRPs
    # of rewritten items (see rebreakdown_finish). A rejected file is restored.
    if ! rebreakdown_finish "$bak" "$stamp" "$sup/removed-$stamp"; then return 1; fi
    if [[ "$(jq -r --arg iid "$id" '[.. | objects | select(.id? == $iid) | .status][0] // ""' "$TASKS_FILE" 2>/dev/null)" == "Failed" ]]; then
        tsk -f "$TASKS_FILE" update "$id" Planned &>/dev/null
    fi
    print -r -- $(( count + 1 )) > "$cf"
    _plog green SUPERVISOR "Task list re-created. Removed: ${REBREAK_REMOVED_IDS[*]:-none}. Changed/new items: ${REBREAK_CHANGED_IDS[*]:-(statuses only)}"
    await_inflight_commit
    git add "$TASKS_FILE" "$SESSION_DIR" 2>/dev/null
    git commit -q -m "Supervisor: re-breakdown of tasks affected by failed $id" &>/dev/null || true
    _plog cyan SUPERVISOR "Restarting the pipeline on the new task tree..."
    prd_reexec
    return 1   # only reached if exec failed
}

# Execute one work item, with the supervisor in the loop.
# Same contract as before (rc 0 done · 1 Failed · 2 legacy issue-retry ·
# 3 dependency-blocked · 130 interrupted); see handle_item_result.
# Usage: execute_item <id> <dirname> <phase_num> <ms_num> <task_num> <subtask_num>
# "Finish the whole job" framing, shared by every path that sends an
# implementation agent BACK into a session that already worked on the item
# (supervisor retry_same, hang restart, pipeline restart). A resumed agent that
# is only told about the last failure fixes that one thing and stops at the
# next gate: correct diagnosis, item not finished, a supervisor round burned.
# This block says what a resume means - fix the named gate, then every
# remaining gate, and stop only for a genuinely NEW blocker - and where things
# stand (tree, PRP, rounds).
# Usage: _completion_framing <id> <dirname> <lead sentence(s): what cut the run short> [<where the earlier work is>]
# The optional 4th argument replaces the "partial work is in the working tree"
# line - false after an escalation, which sets the work aside (see
# _prd_retry_after_escalation_prompt).
_completion_framing() {
    local id=$1 dirname=$2 lead=$3 rounds
    local tree=${4:-"Your partial work from the earlier attempt is in the working tree exactly as you left it (inspect it with git status / git diff; it was not stashed unless you stashed it yourself). Build on it; do not start over."}
    if (( ITEM_SUP_ROUND > 0 )); then
        rounds="Supervisor round $ITEM_SUP_ROUND of $SUPERVISOR_MAX_ROUNDS for this item."
    else
        rounds="No supervisor round has been consumed for this item yet (it has $SUPERVISOR_MAX_ROUNDS before a human is woken)."
    fi
    print -r -- "$lead

FINISH THE WHOLE JOB - do not stop at the first fix. Fix the gate described above, then continue through EVERY remaining step of the PRP's validation loop until the item is complete: all focused tests, the full coverage gate, any required browser or manual checks, lint, typecheck, schema diff. Do not stop after the first fix to report progress. Only stop when either (a) every PRP gate is green and you emit the completion protocol, or (b) you hit a genuinely new blocker that the guidance above does not cover - in that case report exactly that blocker.

Where things stand:
- $tree
- PRP: $dirname/PRP.md
- $rounds Stopping without naming a NEW blocker consumes a round."
}

# The prompt of the ONE intentional retry a maintainer handed back (see
# _prd_escalation_hand_back). It is an AUTHORIZED new attempt, not a replayed
# interruption: the agent gets the escalation it stopped on, the maintainer's
# resolution (supervisor/HUMAN_NOTES.md, authoritative) and an explicit
# statement of what that resolution allows - an allowance the notes grant (one
# more run of a gate whose budget was spent, a named protected runner) replaces
# exactly that limit for this attempt; with no notes, nothing beyond the PRP is
# granted and a standing blocker must be reported again, not re-run around.
# Usage: _prd_retry_after_escalation_prompt <id> <dirname>
_prd_retry_after_escalation_prompt() {
    local id=$1 dirname=$2 sdir="$2/supervisor" esc="" resolution tree
    [[ -s "$sdir/ESCALATION.resolved.md" ]] && esc=$(cat "$sdir/ESCALATION.resolved.md")
    if [[ -s "$sdir/HUMAN_NOTES.md" ]]; then
        resolution="The maintainer's written resolution is the GUIDANCE FROM THE HUMAN OPERATOR block below. It is authoritative: it overrides the PRP (and any project rule file the notes name) where they conflict. An allowance it states explicitly - ONE more run of a gate whose attempt budget was spent, a named protected runner, a waived step - is AUTHORIZED for this attempt and replaces exactly that limit. Do not infer any allowance the notes do not state."
    else
        resolution="The maintainer handed this item back WITHOUT written guidance (no $sdir/HUMAN_NOTES.md). Nothing beyond the PRP's existing limits is authorized. If the blocker described above still stands, do NOT repeat the approach that exhausted the budget: report {\"result\":\"issue\",\"message\":\"...\"} again at once and say exactly what you need."
    fi
    tree="Your earlier attempt's work is NOT in the working tree: it was set aside when the item was escalated. Reuse it (see the set-aside note below) only where it is sound."
    [[ -s "$sdir/quarantine_refs" ]] || tree="The escalation set nothing of the earlier attempt aside; start from the PRP and your own earlier notes in this session."
    print -r -- "[PIPELINE ORCHESTRATOR - RETRY AFTER ESCALATION] $(_completion_framing "$id" "$dirname" "Your previous run of this item ended in an ESCALATION: you stopped on a blocker and the pipeline handed the item to a maintainer. The maintainer has now reviewed that escalation and explicitly handed the item back for ONE intentional retry. This is not an interrupted run being replayed - it is a new, authorized attempt, continuing in this same session." "$tree")

## The escalation the maintainer resolved
${esc:-(the resolved escalation file is missing)}

## What the resolution authorizes
$resolution$(_item_context_notes "$dirname")

When the work is complete and its tests pass, end with exactly {\"result\":\"success\"}; if you are genuinely blocked by something the resolution does not cover, end with {\"result\":\"issue\",\"message\":\"...\"} and explain."
}

# True when implementation session <sid> already has at least one model turn on
# record - the prd-impl-<item> session of an item that was mid-flight when the
# pipeline was restarted. Re-dispatching such an item with the fresh-dispatch
# prompt makes the agent start over and discards that work.
_impl_session_has_history() {
    local f
    f=$(_sup_session_file "$1") || return 1
    [[ -n "$f" && -s "$f" ]] || return 1
    grep -qE '"role"[[:space:]]*:[[:space:]]*"(assistant|user)"' "$f" 2>/dev/null || (( $(wc -l < "$f") >= 3 ))
}

execute_item() {
    local id=$1 dirname=$2
    local rc round=0 df guidance prp_note new_agent tree_note
    local cur_agent="" cur_sid=""     # agent/session in use after a retry_fresh (sticky across rounds)
    _sup_reset_overrides
    SUP_DECISION_FILE=""
    ITEM_SUP_ROUND=0
    _item_baseline_capture
    while true; do
        ITEM_FAIL_KIND=""
        ITEM_FAIL_DETAIL=""
        ITEM_FAIL_LOG=""
        ITEM_FAIL_CHECKS=""
        _execute_item_attempt "$@"
        rc=$?
        case $rc in 0|3|130) return $rc ;; esac
        if [[ "$SHUTDOWN_REQUESTED" == "true" ]]; then
            [[ $rc -eq 4 ]] && { restore_tasks_json "Planned"; return 130 }
            return $rc
        fi
        if ! supervisor_enabled; then
            # No supervisor: the old behaviour, plus quarantine on a hard failure.
            [[ $rc -eq 1 ]] && quarantine_item_work "$id" "$dirname" "${ITEM_FAIL_KIND:-failed}"
            return $rc
        fi
        (( round++ ))
        ITEM_SUP_ROUND=$round
        if (( round > SUPERVISOR_MAX_ROUNDS )); then
            _plog red SUPERVISOR "$id is still failing after $SUPERVISOR_MAX_ROUNDS supervisor interventions — escalating."
            _sup_escalate "$id" "$dirname" "Still failing after $SUPERVISOR_MAX_ROUNDS supervisor interventions in this run (last failure: ${ITEM_FAIL_KIND:-unknown} — ${ITEM_FAIL_DETAIL:-n/a})."
            return 1
        fi
        if ! supervise_failure "$round" "$@"; then
            if [[ "$SHUTDOWN_REQUESTED" == "true" ]]; then
                restore_tasks_json "Planned"
                return 130
            fi
            SUP_DECISION_FILE=""
            _sup_escalate "$id" "$dirname" "The supervisor could not produce a decision (agent error or timeout). Failure: ${ITEM_FAIL_KIND:-unknown} — ${ITEM_FAIL_DETAIL:-n/a}."
            return 1
        fi
        df="$SUP_DECISION_FILE"
        guidance=$(jq -r '.agent_guidance // ""' "$df")
        [[ -z "$guidance" ]] && guidance=$(jq -r '"\(.summary // "")\n\(.root_cause // "")"' "$df")
        _sup_reset_overrides
        SUP_IMPL_AGENT="$cur_agent"
        SUP_IMPL_SESSION="$cur_sid"
        case "$SUP_ACTION" in
            retry_same|retry_fresh)
                if [[ ! -f "$dirname/PRP.md" ]]; then
                    # nothing to retry against (research never produced a PRP)
                    _item_prepare_replan "$id" "$dirname" "$guidance"
                    continue
                fi
                new_agent=$(jq -r '.agent // ""' "$df")
                [[ "$new_agent" == "${cur_agent:-$IMPL_AGENT}" ]] && new_agent=""
                if [[ -n "$new_agent" ]]; then
                    if [[ " $(_sup_pool) " != *" $new_agent "* ]] || ! (( $+functions[$new_agent] )); then
                        _plog yellow SUPERVISOR "Agent '$new_agent' is not in the allowed pool ($(_sup_pool)) — keeping ${cur_agent:-$IMPL_AGENT}."
                        new_agent=""
                    fi
                fi
                _sup_apply_grants "$df" "${new_agent:-${cur_agent:-$IMPL_AGENT}}"
                prp_note=""
                (( SUP_PRP_AMENDED )) && prp_note=$'\n\n'"The PRP at $dirname/PRP.md was amended by the supervisor (see its 'Supervisor Amendments' section). Re-read it before continuing."
                if [[ "$SUP_ACTION" == "retry_same" && -z "$new_agent" ]]; then
                    SUP_IMPL_PROMPT="[PIPELINE SUPERVISOR] Your attempt at $(get_scope_name) $id did not complete (${ITEM_FAIL_KIND:-failure}). I investigated; here is what went wrong and what to do about it.

$guidance$prp_note

$(_completion_framing "$id" "$dirname" "Your earlier attempt stopped at one gate. The supervisor's guidance above explains that gate.")$(_item_context_notes "$dirname")

All the original rules still apply except where this message says otherwise. When the work is complete and its tests pass, end with exactly {\"result\":\"success\"}; if you are genuinely blocked, end with {\"result\":\"issue\",\"message\":\"...\"} and explain."
                    _plog cyan SUPERVISOR "Resuming the same agent on $id with the supervisor's guidance."
                else
                    tree_note="The previous attempt's partial work is still in the working tree: inspect it (git status / git diff) and keep only what is sound."
                    if [[ "$(jq -r '.reset_worktree // false' "$df")" == "true" ]]; then
                        quarantine_item_work "$id" "$dirname" "supervisor reset before fresh attempt" \
                            && tree_note="The previous attempt's partial work was set aside; you start from a clean tree."
                    fi
                    [[ -n "$new_agent" ]] && cur_agent="$new_agent"
                    cur_sid="prd-impl-${dirname:t}-r$(date +%H%M%S)"
                    SUP_IMPL_AGENT="$cur_agent"
                    SUP_IMPL_SESSION="$cur_sid"
                    SUP_IMPL_PROMPT="$PRP_EXECUTE_PROMPT Execute the PRP for $(get_scope_name) $id. The PRP file is located at: $dirname/PRP.md. READ IT NOW.

SUPERVISOR BRIEFING - a previous agent FAILED this item (${ITEM_FAIL_KIND:-failure}). Do not repeat its mistake:

$guidance$prp_note

$tree_note$(_item_context_notes "$dirname")"
                    _plog cyan SUPERVISOR "Briefing a fresh agent (${SUP_IMPL_AGENT:-$IMPL_AGENT}) for $id."
                fi
                CURRENT_PROCESSING_STATUS="Implementing"
                run_with_retry tsk_cmd update "$id" Implementing
                continue
                ;;
            replan)
                _plog cyan SUPERVISOR "Sending $id back to research with the supervisor's feedback."
                _item_prepare_replan "$id" "$dirname" "$guidance"
                continue
                ;;
            rebreakdown)
                _sup_rebreakdown "$id" "$dirname"
                [[ $? -eq 130 ]] && { restore_tasks_json "Planned"; return 130 }
                _sup_escalate "$id" "$dirname" "The supervisor judged the task list to be wrong, but a re-breakdown was not possible."
                return 1
                ;;
            escalate|*)
                _sup_escalate "$id" "$dirname" "Escalated by the supervisor."
                return 1
                ;;
        esac
    done
}

# Track consecutive items the loop could NOT implement and HALT when a streak
# indicates a systematic blocker. execute_item returns:
#   0   = success / already-complete skip  → reset streak
#   1   = failure (marked Failed)          → increment streak
#   2   = issue-retry (reset to Planned)   → increment streak
#   3   = dependency-blocked               → defer if pending (rc 0), else streak
#   130 = interrupted                       → leave streak; shutdown path owns exit
# Returns 0 to continue the loop, 1 to abort the whole run.
# Usage: handle_item_result <return_code> <item_id>
handle_item_result() {
    local rc=$1
    local id=$2

    case $rc in
        0)
            ISSUE_STREAK=0
            return 0
            ;;
        130)
            # Interrupted: don't perturb the streak; the shutdown path owns exit.
            return 0
            ;;
        1|2)
            ISSUE_STREAK=$((ISSUE_STREAK + 1))
            local kind="non-implementation"
            case $rc in
                1) kind="failure" ;;
                2) kind="issue" ;;
            esac
            print -P "%F{yellow}[STREAK]%f Consecutive $kind: $ISSUE_STREAK/$ISSUE_STREAK_MAX (last: $id)"
            ;;
        3)
            # Dependency-blocked. A PENDING producer (Planned/Researching/Ready/
            # Implementing) is normal ordering, not a systematic failure — defer
            # without penalizing the streak so the loop can advance to the
            # producer. Only a FAILED/MISSING dependency counts toward the halt.
            if dependency_block_is_recoverable "$id"; then
                print -P "%F{cyan}[DEFER]%f $id deferred — producer(s) not yet Complete (streak held at $ISSUE_STREAK); it runs once they land."
                return 0
            fi
            ISSUE_STREAK=$((ISSUE_STREAK + 1))
            print -P "%F{yellow}[STREAK]%f Consecutive dependency-blocked: $ISSUE_STREAK/$ISSUE_STREAK_MAX (last: $id — failed/missing dependency)"
            ;;
        *)
            # Unexpected code — treat conservatively as non-progress.
            ISSUE_STREAK=$((ISSUE_STREAK + 1))
            print -P "%F{yellow}[STREAK]%f Unexpected execute_item rc=$rc for $id; streak $ISSUE_STREAK/$ISSUE_STREAK_MAX"
            ;;
    esac

    if (( ISSUE_STREAK >= ISSUE_STREAK_MAX )); then
        print -P ""
        print -P "%F{red}%B[HALT]%b%f %B$ISSUE_STREAK consecutive items could not be implemented.%b"
        print -P "%F{red}[HALT]%f This almost always signals a SYSTEMATIC blocker — a broken build, a missing"
        print -P "%F{red}[HALT]%f dependency, an unpushed git tag, or contradictory requirements — that will fail"
        print -P "%F{red}[HALT]%f every downstream item too. Implementation is the core purpose of this pipeline;"
        print -P "%F{red}[HALT]%f silently walking past it (and building docs/UI on top of the hole) is a critical"
        print -P "%F{red}[HALT]%f failure. Aborting so the root cause can be fixed. Last attempted item: $id"
        print -P ""
        print -P "%F{cyan}[HALT]%f Inspect the affected task dirs under: $SESSION_DIR/"
        print -P "%F{cyan}[HALT]%f   - issue_feedback.md / .issue_retry_count  → agent's explanation of the blocker"
        print -P "%F{cyan}[HALT]%f   - research/  → what was gathered before the attempt"
        print -P "%F{cyan}[HALT]%f Fix the root cause (e.g. make the build green), then re-run. Blocked/issued items"
        print -P "%F{cyan}[HALT]%f are left as Planned and will be retried from where they stopped."
        return 1
    fi
    return 0
}

# Execute one work item and enforce the non-implementation halt streak.
# --- Deterministic per-item cleanup (no LLM) ---
# Cleanup is pure file reorg: move stray untracked .md docs from the project
# root into $SESSION_DIR/docs/, and ensure standard + common-temp .gitignore
# entries exist. It deletes nothing (so the entire "NEVER DELETE" guardrail class
# is moot — no risk to pipeline state). It runs BEFORE smart_commit so doc moves
# land in the substance commit (one commit, not two), and only when the item
# actually produced real changes (see the guard at the call site in execute_item).
cleanup_deterministic() {
    local id=$1 moved=0 added=0 f base e
    mkdir -p "$SESSION_DIR/docs"
    # Stray untracked .md in the project ROOT → docs/. Root-level only (no '/');
    # PRP.md lives under plan/, so the no-slash filter excludes it automatically.
    while IFS= read -r f; do
        [[ -z "$f" ]] && continue
        [[ "$f" == */* ]] && continue
        base="${f:t}"
        case "$base" in
            README*|PRD.md|PRP.md|CONTRIBUTING.md|LICENSE*|CHANGELOG*) continue ;;
        esac
        # Never sweep the active PRD / standalone plan file, whatever its name
        [[ "$base" == "${PRD_FILE:t}" ]] && continue
        mv -- "$f" "$SESSION_DIR/docs/" 2>/dev/null && { print -P "%F{cyan}[CLEANUP]%f moved stray doc $base → docs/"; ((moved++)) }
    done < <(git ls-files --others --exclude-standard '*.md' 2>/dev/null)
    # Standard build/deps/env + common-temp patterns, so scratch never reaches a
    # commit (smart_commit does `git add -A`). Append-if-missing; never deletes.
    touch .gitignore 2>/dev/null
    for e in dist/ build/ node_modules/ venv/ .env .DS_Store '*.log' '*.tmp' '*.bak' '*.swp'; do
        grep -qxF "$e" .gitignore 2>/dev/null || { echo "$e" >> .gitignore; ((added++)) }
    done
    local doc_word entry_word
    (( moved == 1 )) && doc_word="doc" || doc_word="docs"
    (( added == 1 )) && entry_word="entry" || entry_word="entries"
    print -P "%F{blue}[CLEANUP]%f $id: moved $moved $doc_word, added $added .gitignore $entry_word."
}

# Wraps execute_item so the four scope loops don't each repeat the return-code /
# streak logic. On a detected systematic blocker it stops background research,
# persists current state, and exits the whole run (exit propagates out of the
# loops and out of recursive bugfix children).
# Usage: run_item_and_check <id> <dirname> <phase> <ms> <task> <subtask>
run_item_and_check() {
    # No-gaps invariant: the cursor never advances past a non-terminal item.
    # On rc=2 (issue) execute_item has reset THIS item to Planned (PRP deleted,
    # feedback saved) and is asking for a retry — so we re-attempt the SAME item
    # in place, bounded by execute_item's ISSUE_RETRY_MAX (it eventually returns
    # rc=0 Complete or rc=1 Failed). We do NOT advance on rc=2. rc=3
    # (dependency-defer) still advances: the item did no work and its pending
    # producer, if any, is ahead in the walk.
    local rc
    while true; do
        execute_item "$@"
        rc=$?
        [[ "$SHUTDOWN_REQUESTED" == "true" ]] && break
        [[ $rc -eq 2 ]] || break
        print -P "%F{cyan}[RETRY]%f $1 hit an implementation issue — re-attempting in place (no advance) per the no-gaps invariant."
    done
    # Eager handoff (SUPERVISOR_SUMMARY_EAGER): this item's supervision just
    # ended - summarize its supervisor session NOW, in the background, so the
    # next supervisor (this run or the next) starts with it already on disk
    # instead of racing it. Lazy mode leaves that to the next session's
    # invocation (supervise_failure). Repeated fires are a one-grep no-op
    # (dedupe by sid), and a background launch never holds up the pipeline.
    [[ "$SUPERVISOR_SUMMARY_EAGER" == "true" && -n "$SUP_SESSION_ID" ]] && \
        _sup_launch_summary "$SUP_SESSION_ID" "$SUP_SESSION_ITEM" "" ""
    if ! handle_item_result "$rc" "$1"; then
        [[ -n "$RESEARCH_PID" ]] && kill -TERM "$RESEARCH_PID" 2>/dev/null
        print -P "%F{blue}[GIT]%f Persisting current state before halt..."
        smart_commit
        exit 1
    fi
    return 0
}

# ONE attempt at a work item (phase/milestone/task/subtask): research if needed,
# then implement. Called in a loop by execute_item (above), which puts the
# supervisor between attempts. Extra return code 4 = the agent reported an
# issue and a supervisor is available to decide what to do about it.
# Usage: _execute_item_attempt <id> <dirname> <phase_num> <ms_num> <task_num> <subtask_num>
_execute_item_attempt() {
    local id=$1
    local dirname=$2
    local phase_num=$3
    local ms_num=$4
    local task_num=$5
    local subtask_num=$6

    # Set current processing ID for smart_commit protection
    CURRENT_PROCESSING_ID="$id"

    # Check current status from tsk
    local current_status=$(get_item_status "$id")

    # Skip only if the completion is recorded in Git. A local status alone
    # isn't authorization to commit every dirty path after an interruption.
    if [[ "$current_status" == "Completed" || "$current_status" == "Complete" ]]; then
        _item_status_in_head "$id" Complete Completed || _stop_for_uncommitted_completion "$id"
        print -P "\n%F{green}[SKIP]%f $id is already %F{green}Completed%f. Skipping..."
        return 0
    fi

    # An OPEN ESCALATION never blocks a restart: STARTING the pipeline again is
    # the maintainer's hand-back (`prd task next-failed --retry` is optional).
    # The file becomes ESCALATION.resolved.md - kept verbatim - and the dispatch
    # below sends ONE intentional retry that carries it plus HUMAN_NOTES.md
    # (_prd_retry_after_escalation_prompt), never the stale mid-flight RESUME
    # framing the agent had already stopped on. Within the run that raised it
    # the item stays Failed: no same-run re-dispatch, no duplicate escalation.
    # (It used to wait across every restart until the maintainer ran the
    # hand-back command or deleted the file by hand.)
    if _prd_escalation_open "$dirname"; then
        local _esc_summary
        _esc_summary=$(sed -n '/^## What happened$/{n;p;}' "$dirname/supervisor/ESCALATION.md" 2>/dev/null | head -1 | cut -c1-220)
        if (( ${ESCALATED_THIS_RUN[(Ie)$id]} )); then
            print -P "\n%F{yellow}[ESCALATED]%f $id was escalated earlier in this run - not dispatching it again ($dirname/supervisor/ESCALATION.md)."
            print -P "%F{yellow}[ESCALATED]%f   ${_esc_summary//%/%%}"
            print -P "%F{yellow}[ESCALATED]%f   It does not block the next run: fix the cause, optionally write $dirname/supervisor/HUMAN_NOTES.md, then just run prd again."
            return 0
        fi
        print -P "\n%F{cyan}[RETRY]%f $id: open escalation from an earlier run - this restart hands the item back ($dirname/supervisor/ESCALATION.md -> ESCALATION.resolved.md)."
        print -P "%F{cyan}[RETRY]%f   ${_esc_summary//%/%%}"
        _prd_escalation_hand_back "$dirname" && run_with_retry tsk_cmd update "$id" Planned
    fi

    # Dependency gate: never implement a consumer before its producers.
    # (See check_dependencies_satisfied for rationale.) rc 3 propagates to
    # handle_item_result, which counts it toward the halt streak.
    if ! check_dependencies_satisfied "$id"; then
        return 3
    fi

    print -P "\n%B%F{green}>>> EXECUTING $id%f%b %F{cyan}(current status: $current_status)%f%b"

    # Wait for any background research for this item to complete
    wait_for_background_research "$id"

    mkdir -p "$dirname/research"

    # If PRP already exists OR status is Implementing, skip to implementation
    if [[ -f "$dirname/PRP.md" || "$current_status" == "Implementing" ]]; then
        print -P "%F{yellow}[SKIP]%f PRP exists or status is Implementing, skipping to implementation"
        run_with_retry tsk_cmd update "$id" Implementing
    else
        run_with_retry tsk_cmd update "$id" Researching

        # Extract PRD selectors and selected content for this work item
        # Falls back to full PRD if: no selectors, mdsel unavailable, or extraction fails
        local prd_selectors=$(get_item_prd_selectors $phase_num $ms_num $task_num $subtask_num)
        local selected_prd=""
        local prd_snapshot="$SESSION_DIR/prd_snapshot.md"

        if [[ -n "$prd_selectors" && "$prd_selectors" != "[]" && -f "$prd_snapshot" ]] && mdsel_available; then
            selected_prd=$(extract_prd_sections "$prd_snapshot" "$prd_selectors")
            if [[ -n "$selected_prd" ]]; then
                print -P "%F{cyan}[PRD]%f Using selected PRD sections: $prd_selectors"
            fi
        fi

        # Fallback to full PRD if selectors missing/empty or extraction failed
        if [[ -z "$selected_prd" && -f "$prd_snapshot" ]]; then
            if [[ "$prd_selectors" == "[]" || -z "$prd_selectors" ]]; then
                print -P "%F{yellow}[PRD]%f No prd_selectors defined, using full PRD (legacy task)"
            elif ! mdsel_available; then
                print -P "%F{yellow}[PRD]%f mdsel not available, using full PRD"
            else
                print -P "%F{yellow}[PRD]%f Extraction failed for selectors: $prd_selectors, using full PRD"
            fi
            selected_prd=$(cat "$prd_snapshot")
        fi

        local prd_index_content=""
        [[ -f "$SESSION_DIR/prd_index.txt" ]] && prd_index_content=$(cat "$SESSION_DIR/prd_index.txt")

        # Check for issue feedback from previous implementation attempt
        local issue_feedback=""
        local feedback_file="$dirname/issue_feedback.md"
        if [[ -f "$feedback_file" ]]; then
            issue_feedback=$(cat "$feedback_file")
            print -P "%F{yellow}[ISSUE RETRY]%f Including feedback from previous implementation attempt"
        fi

        local _rprompt="Create a PRP for $(get_scope_name) $id of the PRD. Store it at $dirname/PRP.md.

SCOPE: Write ONLY this item's PRP ($id). You were asked for ONE PRP. Writing PRPs for other items in this session is allowed ONLY after you clear the MULTI-PRP BATCHING POLICY in the prompt (full task tree + full PRD + thorough per-item research for EVERY PRP you write). When in doubt, write one.
<item_title>$(get_item_title $phase_num $ms_num $task_num $subtask_num)</item_title>
<item_description>$(get_item_description $phase_num $ms_num $task_num $subtask_num)</item_description>
<prd_selectors>$prd_selectors</prd_selectors>
<selected_prd_content>
$selected_prd
</selected_prd_content>
<prd_index>
$prd_index_content
</prd_index>
<issue_feedback>
$issue_feedback
</issue_feedback>
<plan_status>$(tsk_cmd status)</plan_status>"
        agent_register research "$id" "$RESEARCH_AGENT" "prd-prp-$(basename "$dirname")" research "$PRP_CREATE_PROMPT" "$_rprompt"
        PRD_PANE_LABEL="research $id" PRD_PANE_SESSION="prd-prp-$(basename "$dirname")" run_with_retry_stdin "$PRP_CREATE_PROMPT $_rprompt" $RESEARCH_AGENT --session-id "prd-prp-$(basename "$dirname")" $PRP_AGENT_MCP_ARGS
        # Check for interruption before marking as failed
        if [[ "$SHUTDOWN_REQUESTED" == "true" ]]; then
            print -P "%F{yellow}[INTERRUPTED]%f PRP creation interrupted - leaving in Researching state for resume"
            return 130
        fi
        if [[ ! -f "$dirname/PRP.md" ]]; then
            print -P "%F{yellow}[RETRY]%f PRP.md not found. Retrying..."
            PRD_PANE_LABEL="research $id (retry)" PRD_PANE_SESSION="prd-prp-$(basename "$dirname")" run_with_retry $RESEARCH_AGENT --session-id "prd-prp-$(basename "$dirname")" -p "You didn't write the file. Make sure you write the file to $dirname/PRP.md" < /dev/null
        fi
        # Check again for interruption
        if [[ "$SHUTDOWN_REQUESTED" == "true" ]]; then
            print -P "%F{yellow}[INTERRUPTED]%f PRP creation interrupted - leaving in Researching state for resume"
            return 130
        fi
        if [[ ! -f "$dirname/PRP.md" ]]; then
            print -P "%F{red}[FAILED]%f PRP creation failed for $id - marking as Failed and continuing"
            _item_fail_note "$dirname" research_failed "The research agent (session prd-prp-$(basename "$dirname")) did not produce $dirname/PRP.md, even when re-prompted."
            run_with_retry tsk_cmd update "$id" Failed
            return 1
        fi
        run_with_retry tsk_cmd update "$id" Implementing
    fi

    # HARD RULE: the plan preflight runs AFTER RESEARCH, inside the background
    # research chain (run_research_supervisor), or NOT AT ALL. It is NEVER run
    # here. An item that has a PRP (or is Implementing) implements — nothing
    # stands between it and the implementing agent. Do not re-add a main-path
    # preflight.

    # Start background research for next item if parallel research is enabled
    if [[ "$PARALLEL_RESEARCH" == "true" ]]; then
        if get_next_item $phase_num $ms_num $task_num $subtask_num; then
            local next_id=$(generate_id $NEXT_PHASE $NEXT_MS $NEXT_TASK $NEXT_SUBTASK)
            local next_dirname="$SESSION_DIR/$(generate_dirname $NEXT_PHASE $NEXT_MS $NEXT_TASK $NEXT_SUBTASK)"
            # Pass current item as previous context so next item's research can reference it as a contract
            start_background_research "$next_id" "$next_dirname" $NEXT_PHASE $NEXT_MS $NEXT_TASK $NEXT_SUBTASK "$id" "$dirname"
        fi
    fi

    # Capture agent output to check for success/failure result
    # Retry on transient errors (API connection issues) but not on actual failures
    local agent_output_file=$(mktemp)
    local agent_exit_status=1
    local attempt=1
    local delay=5
    # Who implements, in which session, with what prompt. Defaults unless a
    # supervisor decision changed them for this attempt (see execute_item).
    local impl_agent="${SUP_IMPL_AGENT:-$IMPL_AGENT}"
    local impl_sid="${SUP_IMPL_SESSION:-prd-impl-$(basename "$dirname")}"
    local impl_prompt="$SUP_IMPL_PROMPT"
    # A maintainer handed this item back after an escalation: ONE intentional
    # retry that carries the escalation and their notes - never the stale
    # interruption framing below ("cut off mid-flight; all the original rules
    # still apply"), which is exactly what the agent had already stopped on.
    if [[ -z "$impl_prompt" ]] && _prd_escalation_resolved "$dirname"; then
        print -P "%F{cyan}[RETRY]%f $id: a maintainer handed this item back after an escalation - dispatching ONE intentional retry with that escalation and HUMAN_NOTES.md."
        impl_prompt="$(_prd_retry_after_escalation_prompt "$id" "$dirname")"
        # History from here on: a restart mid-retry is an ordinary interruption.
        _prd_escalation_archive "$dirname" dispatched
    # Restart resume: the item is Implementing and its prd-impl-<item> session
    # already has history (the pipeline was restarted mid-item). The session id
    # below is the same one, so the agent IS resumed - but with the
    # fresh-dispatch prompt it would start over and discard the in-progress work
    # (a session lost 55 minutes on one item that way). Send the
    # finish-the-job framing instead.
    elif [[ -z "$impl_prompt" ]] && _impl_session_has_history "$impl_sid"; then
        print -P "%F{cyan}[RESUME]%f $id: implementation session $impl_sid has prior history (restart mid-item) - resuming it with the finish-the-job framing instead of a fresh dispatch."
        impl_prompt="[PIPELINE ORCHESTRATOR - RESUME] $(_completion_framing "$id" "$dirname" "Your previous run of this item was cut off while you were mid-flight: the pipeline was restarted (or the item re-dispatched) while you were working. You are RESUMING that run in this same session, not starting over. Re-orient from the working tree (git status / git diff) and from your own earlier notes in this session; whatever gate you had reached is yours to finish.")$(_item_context_notes "$dirname")

All the original rules still apply. When the work is complete and its tests pass, end with exactly {\"result\":\"success\"}; if you are genuinely blocked, end with {\"result\":\"issue\",\"message\":\"...\"} and explain."
    fi
    [[ -z "$impl_prompt" ]] && impl_prompt="$PRP_EXECUTE_PROMPT Execute the PRP for $(get_scope_name) $id. The PRP file is located at: $dirname/PRP.md. READ IT NOW.$(_item_context_notes "$dirname")"
    local hang_restarts=0

    while true; do
        # Check for shutdown before each attempt
        if [[ "$SHUTDOWN_REQUESTED" == "true" ]]; then
            print -P "%F{yellow}[INTERRUPTED]%f Agent interrupted for $id - rolling back to Planned (PRP + tree work preserved for resume)"
            restore_tasks_json "Planned"
            rm -f "$agent_output_file"
            return 130
        fi

        # Clear output file for new attempt
        : > "$agent_output_file"

        # Implementation runs UNDER A SESSION (prd-impl-<dirname>) so a hang or
        # crash is recoverable: `pi --resume prd-impl-<dirname>` picks up exactly
        # where it stopped. Implementation is the single most important call to
        # keep a session for — it is long-running, it is the core purpose of the
        # pipeline, and it is the call most likely to spawn subprocesses (test
        # runners, headless editors) that can hang. Previously --no-session made
        # these invisible in session history and un-resumable.
        # Use pipefail to get the agent's exit status, not tee's
        prd_protect_snapshot
        local _kick=""
        [[ "$impl_prompt" == "$PRP_EXECUTE_PROMPT "* ]] && _kick="${impl_prompt#$PRP_EXECUTE_PROMPT }"
        agent_register impl "$id" "$impl_agent" "$impl_sid" impl "$PRP_EXECUTE_PROMPT" "$_kick" "${SUP_IMPL_EXTRA_ARGS[@]}"
        setopt pipefail
        prd_pane_open "impl $id" "$impl_sid" "$impl_agent"
        # Who is actually implementing: the wrapper resolved to a concrete
        # harness command (this shell), then the real argv of the live process.
        _agent_announce "impl $id" "$impl_agent" "$impl_sid" "$SESSION_DIR/agents/impl-${id//./}.json" "${SUP_IMPL_EXTRA_ARGS[@]}" -p "<prompt>"
        _agent_observe "$impl_sid" "$SESSION_DIR/agents/impl-${id//./}.json"
        # Tag the agent's process tree and watch it for hangs; the wall-clock
        # watchdog (IMPL_TIMEOUT) is only the backstop behind that.
        _agent_guard_begin "impl $id" "$impl_agent" "$impl_sid" "$agent_output_file" "$PRD_GUARD_TAG"
        PI_AGENT_TIMEOUT="${SUP_IMPL_TIMEOUT:-$IMPL_TIMEOUT}" $impl_agent --session-id "$impl_sid" "${SUP_IMPL_EXTRA_ARGS[@]}" -p "$impl_prompt" < /dev/null 2>&1 | tee "$agent_output_file"
        agent_exit_status=$?
        unsetopt pipefail
        _agent_guard_end $agent_exit_status
        prd_pane_close
        prd_protect_enforce "impl-${id//./}"

        # The hang monitor stopped the agent on the supervisor's verdict.
        if [[ "$GUARD_OUTCOME" == "restart" && "$SHUTDOWN_REQUESTED" != "true" ]] && (( hang_restarts < HANG_RESTART_MAX )); then
            (( hang_restarts++ ))
            print -P "%F{cyan}[HANG]%f Resuming $id in the same session with the supervisor's guidance (restart $hang_restarts/$HANG_RESTART_MAX)."
            impl_prompt="$(_hang_resume_note "$GUARD_NOTE")

$(_completion_framing "$id" "$dirname" "Your previous run of this item was stopped as stuck at whatever gate it had reached; the supervisor's note above says why. You are resuming this same session - that gate, and every one after it, is yours to finish.")

When the work is complete and its tests pass, end with exactly {\"result\":\"success\"}; if you are genuinely blocked, end with {\"result\":\"issue\",\"message\":\"...\"} and explain."
            continue
        fi
        if [[ -n "$GUARD_OUTCOME" && "$SHUTDOWN_REQUESTED" != "true" ]]; then
            print -P "%F{red}[HANG]%f $id: agent stopped as hung ($GUARD_OUTCOME after $hang_restarts restart(s)) - marking as Failed"
            _item_fail_note "$dirname" hang "Stopped by the hang monitor ($GUARD_OUTCOME; $hang_restarts restart(s) already tried). Supervisor's note: $GUARD_NOTE" "$agent_output_file"
            CURRENT_PROCESSING_STATUS="Failed"
            restore_tasks_json "Failed"
            rm -f "$agent_output_file"
            return 1
        fi

        # Success - break out of retry loop
        if [[ $agent_exit_status -eq 0 ]]; then
            break
        fi

        # Exit 130 = SIGINT (Ctrl+C) - don't retry, leave in Implementing state
        if [[ $agent_exit_status -eq 130 ]] || [[ "$SHUTDOWN_REQUESTED" == "true" ]]; then
            print -P "%F{yellow}[INTERRUPTED]%f Agent interrupted for $id - rolling back to Planned (PRP + tree work preserved for resume)"
            restore_tasks_json "Planned"
            rm -f "$agent_output_file"
            return 130
        fi

        # Watchdog timeout (exit 124): the agent was stuck — almost always on a
        # subprocess it spawned (a headless editor / test runner that never
        # returned). The watchdog can only signal the DIRECT agent process (see
        # _agent_watchdog in functions.zsh), so that stuck subprocess likely lives
        # on as an ORPHAN and must be killed by hand. Retrying immediately would
        # just re-hang on the same subprocess, so do NOT retry. The session is
        # resumable and partial work is in the tree; mark Failed so it isn't
        # auto-retried into the same hang, and return 1 so the streak counter can
        # halt the run if several items time out in a row.
        if [[ $agent_exit_status -eq 124 ]]; then
            print -P "%F{red}[TIMEOUT]%f Implementation agent killed by watchdog (exit 124) for $id."
            print -P "%F{red}[TIMEOUT]%f Almost always means it hung on a spawned subprocess (headless editor / test"
            print -P "%F{red}[TIMEOUT]%f runner) that never returned. The watchdog only reaps the direct agent process, so"
            print -P "%F{red}[TIMEOUT]%f that subprocess may STILL BE RUNNING AS AN ORPHAN — find & kill it (e.g. pkill -f nvim)."
            print -P "%F{cyan}[TIMEOUT]%f Resume the stuck session to inspect/recover:  pi --resume $impl_sid"
            print -P "%F{cyan}[TIMEOUT]%f Partial work is preserved in the working tree. Marking $id Failed (not auto-retried);"
            print -P "%F{cyan}[TIMEOUT]%f after fixing the root cause, retry via:  prd task next-failed --retry && prd"
            _item_fail_note "$dirname" watchdog "Killed by the wall-clock watchdog after ${SUP_IMPL_TIMEOUT:-$IMPL_TIMEOUT}s (exit 124). Session $impl_sid is resumable; partial work is in the working tree." "$agent_output_file"
            CURRENT_PROCESSING_STATUS="Failed"
            restore_tasks_json "Failed"
            rm -f "$agent_output_file"
            return 1
        fi

        # Check if this is a transient error vs actual agent failure
        # Detection methods:
        # 1. Look for error patterns in output file
        # 2. If output file is small (<500 bytes), likely transient (agent never really ran)
        # 3. If output has substantial content, agent ran - check for result JSON
        local output_size=$(wc -c < "$agent_output_file" 2>/dev/null || echo 0)
        local has_error_pattern=false
        local has_result_json=false

        grep -qE '(Connection error|Connection Error|API Error|API error|API request failed|fetch failed|Failed to fetch|network error|timeout|timed out|ETIMEDOUT|ECONNREFUSED|ECONNRESET|EAI_AGAIN|ENOTFOUND|socket hang up|stream error|overloaded|rate limit|Rate limit|429|503|502|Internal Server Error|service unavailable|aborted|disposed|Invalid API Response)' "$agent_output_file" 2>/dev/null && has_error_pattern=true
        grep -q '"result"' "$agent_output_file" 2>/dev/null && has_result_json=true

        # Retry if:
        # - Output has error patterns (connection issues)
        # - Output is very small (agent never started)
        # - No result JSON found (agent didn't complete its work)
        if [[ "$has_error_pattern" == "true" ]] || [[ "$output_size" -lt 500 ]] || [[ "$has_result_json" == "false" ]]; then
            # With a supervisor, a run of "transient" failures is itself a
            # finding (API/network down, agent crashing on start) — hand it over
            # instead of retrying forever.
            if supervisor_enabled && (( attempt >= ${TRANSIENT_RETRY_MAX:-6} )); then
                print -P "%F{red}[FAILED]%f $id: $attempt consecutive agent failures (last exit $agent_exit_status, ${output_size}b output) - handing over to the supervisor"
                _item_fail_note "$dirname" agent_unavailable "$attempt consecutive failed launches/runs (last exit $agent_exit_status, ${output_size}b of output, error pattern in output: $has_error_pattern, result JSON seen: $has_result_json). Looks like an API/network/tooling problem rather than an implementation problem." "$agent_output_file"
                CURRENT_PROCESSING_STATUS="Failed"
                restore_tasks_json "Failed"
                rm -f "$agent_output_file"
                return 1
            fi
            print -P "%F{yellow}[RETRY]%f Agent failed (exit $agent_exit_status, ${output_size}b output, attempt $attempt). Retrying in ${delay}s..."
            sleep $delay
            ((attempt++))
            continue
        fi

        # Agent ran substantially but still failed - this is a real failure
        print -P "%F{red}[FAILED]%f Agent execution failed for $id (exit $agent_exit_status, ${output_size}b output) - marking as Failed"
        _item_fail_note "$dirname" agent_error "Agent exited $agent_exit_status after substantial work (${output_size}b of output) and reported a result that was not success." "$agent_output_file"
        CURRENT_PROCESSING_STATUS="Failed"
        restore_tasks_json "Failed"
        rm -f "$agent_output_file"
        return 1
    done

    # Check agent result in JSON output
    local agent_reported_success=false
    local agent_reported_issue=false
    local issue_message=""

    # Verdict detection is tolerant and multi-source: the stdout capture first,
    # then the agent's session file (a verdict that landed there but never made
    # it to stdout - escaped JSONL, pretty-printed across lines - still counts;
    # agents have answered the check-in perfectly and been failed anyway because
    # only a strict single-line stdout grep was consulted).
    local _impl_sess="" _verdict=""
    _impl_sess=$(_sup_session_file "$impl_sid")
    _verdict=$(verify_verdict_scan "$agent_output_file" "$_impl_sess" 2>/dev/null) || _verdict=""
    if [[ "$_verdict" == "success" ]]; then
        agent_reported_success=true
    elif [[ "$_verdict" == "issue" ]]; then
        agent_reported_issue=true
        # Extract the issue message for feedback
        issue_message=$(grep -oP '"message"[[:space:]]*:[[:space:]]*"\K[^"]+' "$agent_output_file" 2>/dev/null | head -1)
        # If message is too long or has escape sequences, try to get the full JSON block
        if [[ -z "$issue_message" ]]; then
            issue_message=$(sed -n '/"result"[[:space:]]*:[[:space:]]*"issue"/,/}/p' "$agent_output_file" 2>/dev/null)
        fi
    fi

    # No changes + no success => nothing was done and there is nothing to
    # verify: no-op (Failed), before any check runs.
    local _has_changes=""
    _has_changes=$(git diff HEAD --name-only -- ':!**/tasks.json' 2>/dev/null; git ls-files --others --exclude-standard -- ':!**/tasks.json' 2>/dev/null)
    if [[ "$agent_reported_success" != "true" && -z "$_has_changes" ]]; then
        print -P "%F{red}[FAILED]%f No changes and no success signal for $id - marking as Failed and continuing"
        _item_fail_note "$dirname" no_op "The agent finished (exit 0) without changing any file and without reporting success." "$agent_output_file"
        rm -f "$agent_output_file"
        CURRENT_PROCESSING_STATUS="Failed"
        restore_tasks_json "Failed"
        return 1
    fi

    # --- Orchestrator-owned checks (PROJECT CHECKS in the manual) ------------
    # The agent process has EXITED: the project's declared checks now run with
    # the pipeline's lifetime, not the agent session's, and every one ends in a
    # recorded outcome. An ordinary failure went back to the same agent (fix
    # loop) inside prd_checks_enforce; what comes back here is: 0 passed or
    # nothing configured · 1/3 still failing (recorded Failed) · 4 needs the
    # supervisor (agent blocked, or a required check stayed unverified) ·
    # 130 shutdown. See check-gate.zsh.
    prd_checks_enforce "$id" "$dirname" "$impl_agent" "$impl_sid"
    case $? in
        0) ;;
        130) print -P "%F{yellow}[INTERRUPTED]%f Check run interrupted for $id - rolling back to Planned (PRP + tree work preserved for resume)"
             restore_tasks_json "Planned"; rm -f "$agent_output_file"; return 130 ;;
        1|3) rm -f "$agent_output_file"; return 1 ;;
        *)   rm -f "$agent_output_file"; return 4 ;;
    esac
    local check_verify_context=""

    # Handle "issue" result - retry with feedback
    if [[ "$agent_reported_issue" == "true" ]]; then
        print -P "%F{yellow}[ISSUE]%f Agent reported an issue for $id"

        # With a supervisor, IT decides what an "issue" needs (guidance and a
        # resume, a fresh agent, a re-plan, a re-breakdown, a human) instead of
        # the blanket "delete the PRP and re-research" below. PRP and status
        # are left untouched for it.
        if supervisor_enabled; then
            if [[ "$CHECK_VERIFIED" == "true" ]]; then
                # The declared checks PASS on the agent's tree. A one-shot agent
                # that launched a check with bg_run and ended its turn reports
                # "issue" while that check is still "running" (it died with
                # the session). The checks are done now and pass: ask the agent
                # to confirm (bounded check-in below) before waking a supervisor.
                print -P "%F{yellow}[ISSUE]%f The declared checks pass on the current tree — asking the agent to confirm before anything else."
                check_verify_context="You reported this issue earlier: ${issue_message:-(no message)}. The pipeline has since run the project's declared checks on your tree, after you exited, and they PASS. If the only thing you were waiting on was a background check, it is finished — do not report an issue for that. If a genuine blocker remains, say exactly which decision, credential or permission it needs."
                agent_reported_issue=false
            else
                [[ -n "$ITEM_FAIL_CHECKS" ]] || prd_checks_note "$dirname" "The agent reported an issue: ${issue_message:-(no message)}"
                _item_fail_note "$dirname" issue "The implementation agent reported: ${issue_message:-(no message; see output)}${ITEM_FAIL_CHECKS:+ Required checks: $ITEM_FAIL_CHECKS}" "$agent_output_file"
                rm -f "$agent_output_file"
                return 4
            fi
        fi
        if [[ "$agent_reported_issue" != "true" ]]; then
            :   # the passing checks made the issue moot: the check-in below asks the agent to confirm
        else

        # Track retry count
        local retry_file="$dirname/.issue_retry_count"
        local retry_count=0
        [[ -f "$retry_file" ]] && retry_count=$(cat "$retry_file")
        ((retry_count++))

        if (( retry_count > ISSUE_RETRY_MAX )); then
            print -P "%F{red}[FAILED]%f Issue retry limit ($ISSUE_RETRY_MAX) exceeded for $id - marking as Failed"
            rm -f "$retry_file" "$agent_output_file"
            CURRENT_PROCESSING_STATUS="Failed"
            restore_tasks_json "Failed"
            return 1
        fi

        print -P "%F{yellow}[ISSUE]%f Retry $retry_count/$ISSUE_RETRY_MAX - sending back to research with feedback"
        echo "$retry_count" > "$retry_file"

        # Save the issue feedback for the PRP agent
        local feedback_file="$dirname/issue_feedback.md"
        cat > "$feedback_file" <<FEEDBACK_EOF
# Implementation Issue Feedback (Attempt $retry_count/$ISSUE_RETRY_MAX)

The previous implementation attempt encountered an issue that requires re-planning.

## Issue Details

$issue_message

## Full Agent Output

$(cat "$agent_output_file")

## Instructions

Review this feedback and create a revised PRP that addresses the issue.
If the issue is fundamentally impossible to resolve, output \`"result": "fail"\` with an explanation.
FEEDBACK_EOF

        rm -f "$agent_output_file"

        # Delete the existing PRP so research runs again
        rm -f "$dirname/PRP.md"

        # Reset status to Planned so next iteration picks it up for research
        CURRENT_PROCESSING_STATUS="Planned"
        restore_tasks_json "Planned"

        print -P "%F{cyan}[ISSUE]%f Feedback saved to $feedback_file"
        print -P "%F{cyan}[ISSUE]%f PRP deleted - will re-research on next iteration"

        # Return special code to signal issue-retry (not failure, not success)
        return 2
        fi
    fi

    # Restore tasks.json from HEAD to undo any agent modifications to it
    # Agents should not modify tasks.json - only the orchestrator manages task status
    print -P "%F{cyan}[PROTECT]%f Restoring tasks.json (agents must not modify it directly)..."

    # Completion is gated on the agent's explicit self-certification:
    # {"result":"success"} == "I ran the tests, they pass, this item is done"
    # — now PLUS the project's declared checks, which the orchestrator ran
    # itself above (prd_checks_enforce): no item is Complete while a required
    # check fails or never completed. A non-empty git diff is still NOT
    # sufficient proof on its own. Files-changed is kept only as a sanity check
    # (no changes + no success => no-op => Failed, handled above).
    if [[ "$agent_reported_success" == "true" ]]; then
        print -P "%F{green}[OK]%f Agent confirmed success for $id"
        CURRENT_PROCESSING_STATUS="Complete"
        restore_tasks_json "Complete"
        rm -f "$dirname/.issue_retry_count" "$dirname/issue_feedback.md" "$dirname/supervisor/preflight-defects.md"
    else
        # No explicit success (or an "issue" the passing checks made moot: see
        # check_verify_context). CHECK IN with the agent: it may have done the
        # work without emitting the result JSON. The check-in is deliberately
        # PATIENT (VERIFY_ATTEMPTS re-prompts x VERIFY_GRACE polling, progress
        # markers the orchestrator actually reads): when the pipeline had no
        # declared checks to run, the agent runs the item's own checks here and
        # that legitimately takes 3-5 min on a fast box and 15+ on a slow one;
        # when the declared checks already ran, the agent is only asked to
        # confirm. An attempt only counts as dead after VERIFY_GRACE seconds of
        # TOTAL silence (no verdict in any record, no marker or session
        # movement), and a verdict is accepted from wherever it landed: the
        # stdout capture, the pi session file, or the marker log.
        local modified_files=$(git diff HEAD --name-only -- ':!**/tasks.json' 2>/dev/null)
        local untracked_files=$(git ls-files --others --exclude-standard -- ':!**/tasks.json' 2>/dev/null)
        if [[ -n "$modified_files" || -n "$untracked_files" ]]; then
            local verify_dir="$dirname/supervisor"
            local verify_markers="$verify_dir/verify-progress.log"
            local verify_total=$(mktemp)
            local verify_out="" verify_v="" verify_prompt="" verify_msg=""
            local verify_sess="" verify_m_last=0 verify_s_last=0 verify_m_now=0 verify_s_now=0
            local verify_waited=0 verify_cap=0
            local verify_attempt=1 verify_restarts=0
            mkdir -p "$verify_dir"
            # Fresh marker log per item check-in: a stale RESULT line from an
            # earlier run must never count as this run's verdict.
            : > "$verify_markers"
            print -P "%F{yellow}[VERIFY]%f $id changed files but emitted no success signal — checking in with the agent (up to $VERIFY_ATTEMPTS re-prompt(s), ${VERIFY_GRACE}s grace each)..."

            while (( verify_attempt <= VERIFY_ATTEMPTS )); do
                verify_out=$(mktemp)
                if [[ "$CHECK_VERIFIED" == "true" ]]; then
                    # The declared checks already ran on this tree: the agent must not
                    # burn 15 minutes re-running them — it confirms, or names the blocker.
                    verify_prompt="For $(get_scope_name) $id the pipeline ran the project's declared checks on your current tree after you exited. Result: $CHECK_SUMMARY. Do NOT re-run them and do NOT change code unless a check above demands it. $check_verify_context Confirm now that the work for this item is complete: output exactly {\"result\":\"success\"}. If something is genuinely wrong — including a decision, credential or permission you need from a human — output {\"result\":\"issue\",\"message\":\"...\"} and say exactly what is needed. Either way, also append one final line 'RESULT success' or 'RESULT issue' to $verify_markers. Shell safety: if you do run any command, never wait on a process with pgrep/pidof using a pattern that appears in your own command line, and wrap any wait in timeout 300."
                else
                    verify_prompt="For $(get_scope_name) $id you modified files but did not emit a final result. Run this item's checks now — FOR REAL (do not skip, truncate, or approximate them); taking many minutes is expected and fine. While any long check runs, keep the pipeline informed by appending one line to $verify_markers when it starts and one when it ends (e.g. echo \"\$(date -Is) running the test suite\" >> $verify_markers). NEVER launch a check with bg_run or in the background and then end your turn: a launch receipt is not a result and this session kills its background jobs when you finish — run it in the foreground with a tool timeout long enough. When the checks pass, output exactly: {\"result\":\"success\"}. If something is genuinely wrong, output: {\"result\":\"issue\",\"message\":\"...\"} and explain. Either way, also append a final line 'RESULT success' or 'RESULT issue' to $verify_markers. Shell safety: never wait on a process with pgrep/pidof using a pattern that appears in your own command line — your bash -c wrapper matches itself and the wait never exits; poll the artifact the process produces (log tail, done-flag file) instead, bracket-escape any pgrep -f pattern (e.g. pgrep -f '[v]alidate\.sh'), and wrap any poll in timeout 300 so it cannot hang the run."
                fi
                [[ -n "$verify_msg" ]] && verify_prompt="$verify_msg

$verify_prompt"

                prd_protect_snapshot
                setopt pipefail
                prd_pane_open "impl $id (verify $verify_attempt/$VERIFY_ATTEMPTS)" "$impl_sid" "$impl_agent"
                _agent_announce "impl $id verify $verify_attempt/$VERIFY_ATTEMPTS" "$impl_agent" "$impl_sid" ""
                _agent_guard_begin "impl $id (verify $verify_attempt/$VERIFY_ATTEMPTS)" "$impl_agent" "$impl_sid" "$verify_out"
                PI_AGENT_TIMEOUT="${SUP_IMPL_TIMEOUT:-$IMPL_TIMEOUT}" $impl_agent --session-id "$impl_sid" -p "$verify_prompt" < /dev/null 2>&1 | tee "$verify_out" >/dev/null
                _agent_guard_end $?
                unsetopt pipefail
                prd_pane_close
                prd_protect_enforce "verify-${id//./}"
                cat "$verify_out" >> "$verify_total" 2>/dev/null

                if [[ "$SHUTDOWN_REQUESTED" == "true" ]]; then
                    rm -f "$verify_out" "$verify_total" "$agent_output_file"
                    print -P "%F{yellow}[INTERRUPTED]%f Re-prompt interrupted for $id - rolling back to Planned"
                    restore_tasks_json "Planned"
                    return 130
                fi

                # The hang monitor stopped the re-prompt mid-check: a restart
                # verdict re-runs the check-in with the supervisor's guidance
                # (bounded, does not consume an attempt); abort (or exhausted
                # restarts) is a hang failure for the supervisor to diagnose.
                if [[ -n "$GUARD_OUTCOME" ]]; then
                    if [[ "$GUARD_OUTCOME" == "restart" ]] && (( verify_restarts < HANG_RESTART_MAX )); then
                        (( verify_restarts++ ))
                        print -P "%F{cyan}[HANG]%f Verify re-prompt for $id stopped as hung — resuming with the supervisor's guidance (restart $verify_restarts/$HANG_RESTART_MAX)."
                        verify_msg="$(_hang_resume_note "$GUARD_NOTE")"
                        rm -f "$verify_out"
                        continue
                    fi
                    print -P "%F{red}[HANG]%f Verify re-prompt for $id stopped by the hang monitor ($GUARD_OUTCOME after $verify_restarts restart(s))."
                    _item_fail_note "$dirname" hang "The check-in re-prompt was stopped by the hang monitor ($GUARD_OUTCOME; $verify_restarts restart(s) tried). Supervisor's note: $GUARD_NOTE" "$verify_total"
                    rm -f "$verify_out" "$verify_total" "$agent_output_file"
                    CURRENT_PROCESSING_STATUS="Failed"
                    restore_tasks_json "Failed"
                    return 1
                fi
                verify_msg=""

                # PATIENT VERDICT: poll for a late-arriving result instead of
                # judging the instant the process exits. Marker/session movement
                # resets the silence clock (only TOTAL silence ends the wait);
                # hard cap 5x VERIFY_GRACE so an orphaned marker-writer cannot
                # spin the wait forever.
                verify_sess=$(_sup_session_file "$impl_sid")
                verify_m_last=$(stat -c %Y "$verify_markers" 2>/dev/null || echo 0)
                verify_s_last=$(stat -c %Y "$verify_sess" 2>/dev/null || echo 0)
                verify_waited=0
                verify_cap=$(( VERIFY_GRACE * 5 ))
                while (( verify_waited < VERIFY_GRACE && verify_cap > 0 )); do
                    verify_v=$(verify_verdict_scan "$verify_out" "$verify_sess" 2>/dev/null) || verify_v=""
                    if [[ -z "$verify_v" ]] && grep -qiE '^[[:space:]]*RESULT[[:space:]]*[:=]?[[:space:]]*success' "$verify_markers" 2>/dev/null; then
                        verify_v=success
                    fi
                    if [[ -z "$verify_v" ]] && grep -qiE '^[[:space:]]*RESULT[[:space:]]*[:=]?[[:space:]]*issue' "$verify_markers" 2>/dev/null; then
                        verify_v=issue
                    fi
                    [[ -n "$verify_v" ]] && break
                    [[ "$SHUTDOWN_REQUESTED" == "true" ]] && break
                    verify_m_now=$(stat -c %Y "$verify_markers" 2>/dev/null || echo 0)
                    verify_s_now=$(stat -c %Y "$verify_sess" 2>/dev/null || echo 0)
                    if (( verify_m_now > verify_m_last || verify_s_now > verify_s_last )); then
                        verify_m_last=$verify_m_now
                        verify_s_last=$verify_s_now
                        verify_waited=0
                        print -P "%F{cyan}[VERIFY]%f $id: agent still showing life (markers/session moving) — keeping the check-in open..."
                    fi
                    sleep 10
                    verify_waited=$(( verify_waited + 10 ))
                    verify_cap=$(( verify_cap - 10 ))
                done

                [[ -n "$verify_v" ]] && break
                (( verify_attempt < VERIFY_ATTEMPTS )) && print -P "%F{yellow}[VERIFY]%f $id: no verdict after check-in $verify_attempt (total silence for ${VERIFY_GRACE}s) — re-prompting..."
                (( verify_attempt++ ))
                rm -f "$verify_out"
                verify_out=""
            done

            if [[ "$verify_v" == "success" ]]; then
                print -P "%F{green}[OK]%f Agent confirmed success for $id on re-prompt"
                rm -f "$verify_out" "$verify_total" "$verify_markers"
                # The agent was only asked to confirm, but if it touched the tree
                # anyway the checks' evidence is stale: run them again (with the
                # fix loop) before the item may be Complete.
                if [[ "$(_prd_tree_fingerprint)" != "$CHECK_TREE" ]]; then
                    print -P "%F{cyan}[CHECKS]%f $id: the tree changed during the check-in — re-running the declared checks."
                    prd_checks_enforce "$id" "$dirname" "$impl_agent" "$impl_sid"
                    case $? in
                        0) ;;
                        130) return 130 ;;
                        1|3) return 1 ;;
                        *)   return 4 ;;
                    esac
                fi
                CURRENT_PROCESSING_STATUS="Complete"
                restore_tasks_json "Complete"
                rm -f "$dirname/.issue_retry_count" "$dirname/issue_feedback.md" "$dirname/supervisor/preflight-defects.md"
            elif [[ "$verify_v" == "issue" ]]; then
                # The agent used its check-in to report a genuine blocker: same
                # routing as an "issue" from the main run - the supervisor
                # decides; without one, the item fails with a precise note.
                if supervisor_enabled; then
                    _item_fail_note "$dirname" issue "The implementation agent reported an issue when asked to confirm its work: $(grep -oiE '^[[:space:]]*RESULT[[:space:]]*[:=]?[[:space:]]*issue.*' "$verify_markers" 2>/dev/null | tail -1)" "$verify_total"
                    rm -f "$verify_out" "$verify_total" "$agent_output_file" "$verify_markers"
                    return 4
                fi
                cat "$verify_total" >> "$agent_output_file" 2>/dev/null
                _item_fail_note "$dirname" unconfirmed "The agent answered the check-in with an issue instead of success." "$agent_output_file"
                rm -f "$verify_out" "$verify_total" "$agent_output_file" "$verify_markers"
                CURRENT_PROCESSING_STATUS="Failed"
                restore_tasks_json "Failed"
                return 1
            else
                print -P "%F{red}[FAILED]%f $id: agent changed files but could not confirm success after $VERIFY_ATTEMPTS check-in(s) (${VERIFY_GRACE}s grace each) - marking Failed"
                cat "$verify_total" >> "$agent_output_file" 2>/dev/null
                _item_fail_note "$dirname" unconfirmed "The agent changed files but never reported success: $VERIFY_ATTEMPTS check-in re-prompt(s) produced no verdict in its stdout, its session file, or $verify_markers after ${VERIFY_GRACE}s of total silence." "$agent_output_file"
                rm -f "$verify_out" "$verify_total" "$agent_output_file" "$verify_markers"
                CURRENT_PROCESSING_STATUS="Failed"
                restore_tasks_json "Failed"
                return 1
            fi
        fi
    fi

    rm -f "$agent_output_file"

    # Deterministic cleanup BEFORE smart_commit: move stray docs + ensure gitignore
    # so everything lands in ONE substance commit (no second cleanup commit). Skip
    # entirely when the item produced no real changes (excluding the tasks.json
    # status flip, which is always present) — no work, no cleanup, no churn.
    local _real_changes=""
    _real_changes=$(git diff HEAD --name-only -- ':!**/tasks.json' 2>/dev/null)
    [[ -z "$_real_changes" ]] && _real_changes=$(git ls-files --others --exclude-standard -- ':!**/tasks.json' 2>/dev/null)
    [[ -n "$_real_changes" ]] && cleanup_deterministic "$id"

    # Persist substance + any cleanup doc moves + the Complete status in one commit.
    smart_commit

    # Check if graceful shutdown was requested
    check_shutdown
}

# Simple retry logic with shutdown support (infinite retries)
# tmux-pane wrapper: PRD_PANE_LABEL="..." [PRD_PANE_SESSION=<named session id>]
# before the call opens a live viewer pane for the duration of the invocation
# (all retry attempts included). See the "Tmux live agent panes" block above.
run_with_retry() {
    local _pl="$PRD_PANE_LABEL" _ps="$PRD_PANE_SESSION"
    unset PRD_PANE_LABEL PRD_PANE_SESSION 2>/dev/null
    [[ -n "$_pl" ]] && prd_pane_open "$_pl" "$_ps" "$1"
    local _log="$PRD_PANE_LOG"
    prd_protect_snapshot
    _run_with_retry_core "$@"
    local _rc=$?
    prd_protect_enforce "${1:t}"
    [[ -n "$PRD_PANE_CUR" ]] && prd_pane_close
    [[ -n "$_log" ]] && rm -f "$_log" 2>/dev/null
    return $_rc
}

_run_with_retry_core() {
    local n=1
    local delay=5
    # Hang guard (see _agent_guard_begin): tag + monitor every agent launch.
    local _gtag="$PRD_GUARD_TAG" _gsid="" _gi _grestarts=0
    PRD_GUARD_TAG=""
    for (( _gi = 1; _gi < $#; _gi++ )); do
        [[ "${@[_gi]}" == "--session-id" ]] && _gsid="${@[_gi+1]}"
    done

    while true; do
        # Check shutdown before starting new attempt
        if [[ "$SHUTDOWN_REQUESTED" == "true" ]]; then
            return 130
        fi

        _agent_guard_begin "${_gsid:-$1}" "$1" "$_gsid" "$PRD_PANE_LOG" "$_gtag"
        # The wrapper and its arguments are already argv; don't reparse them.
        if [[ -n "$PRD_PANE_LOG" ]]; then
            "$@" > "$PRD_PANE_LOG" 2>&1
            local exit_status=$?
        else
            "$@"
            local exit_status=$?
        fi
        _agent_guard_end $exit_status
        if [[ -n "$GUARD_OUTCOME" && "$SHUTDOWN_REQUESTED" != "true" ]]; then
            if [[ "$GUARD_OUTCOME" == "restart" ]] && (( _grestarts < HANG_RESTART_MAX )); then
                (( _grestarts++ ))
                print -P "%F{cyan}[HANG]%f Re-running ${_gsid:-$1} after a hang (restart $_grestarts/$HANG_RESTART_MAX)."
                continue
            fi
            print -P "%F{red}[HANG]%f ${_gsid:-$1} stopped as hung ($GUARD_OUTCOME). Not retrying."
            return 124
        fi

        # Success
        if [[ $exit_status -eq 0 ]]; then
            return 0
        fi

        # A watchdog timeout (exit 124) means the process was stuck; don't churn
        # retrying something that will just re-hang.
        if [[ $exit_status -eq 124 ]]; then
            print -P "%F{red}[TIMEOUT]%f Command killed by watchdog (exit 124). Not retrying."
            return 124
        fi

        # Retry until success or shutdown
        print -P "%F{yellow}[RETRY]%f Command failed (exit $exit_status). Attempt $n. Retrying in ${delay}s..."
        sleep $delay
        ((n++))
    done
}

# Like run_with_retry, but feeds the agent's prompt via STDIN instead of a
# `pi -p "$prompt"` argv string. This is REQUIRED for large prompts: the Linux
# kernel caps a single argv string at MAX_ARG_STRLEN = 131072 bytes (128KB),
# independent of ARG_MAX. A PRD embedded in `-p "$TASK_BREAKDOWN_PROMPT"` can
# easily exceed that (a 133KB PRD produced `argument list too long: pi` here),
# and the failure is a hard E2BIG from execve() that no amount of wrapper
# trimming fixes. The agent wrappers (piz/pizt = `pi ... -p "$@"`) enable print
# mode via -p; with no positional prompt, pi reads the prompt from stdin.
#
# The prompt is re-written to the temp file on every retry attempt. Rewriting
# each time (not once) makes retries resilient if the file vanishes mid-run -
# the agent or the system may clean /tmp, and once it's gone every later retry
# fails forever. (A pipe would also be consumed by the first attempt.)
#
# Usage: run_with_retry_stdin <prompt_text> <agent> [agent-args...]
#   (do NOT pass -p or < /dev/null; the helper handles stdin)
# tmux-pane wrapper: same contract as run_with_retry's wrapper, plus
# PRD_PANE_JSON=1 for sessionless major calls (validation/fixer): when the pane
# runs in log mode, the harness's JSON stream flags are injected so the pane
# renders the live event stream instead of a silent-until-the-end text dump.
# (When panes are off — or the caller passed a session id — argv is untouched.)
run_with_retry_stdin() {
    local _pl="$PRD_PANE_LABEL" _ps="$PRD_PANE_SESSION" _pj="$PRD_PANE_JSON"
    unset PRD_PANE_LABEL PRD_PANE_SESSION PRD_PANE_JSON 2>/dev/null
    if [[ -n "$_pl" ]]; then
        prd_pane_open "$_pl" "$_ps" "$2"
        if [[ -n "$PRD_PANE_LOG" && "$_pj" == "1" && "$#" -ge 2 ]]; then
            if _prd_agent_is_claude "$2"; then
                # Keep --output-format as one word for the Claude wrappers.
                set -- "$1" "$2" --output-format=stream-json --verbose "${@:3}"
            else
                set -- "$1" "$2" --mode json "${@:3}"
            fi
        fi
    fi
    local _log="$PRD_PANE_LOG"
    prd_protect_snapshot
    _run_with_retry_stdin_core "$@"
    local _rc=$?
    prd_protect_enforce "${2:t}"
    [[ -n "$PRD_PANE_CUR" ]] && prd_pane_close
    [[ -n "$_log" ]] && rm -f "$_log" 2>/dev/null
    return $_rc
}

_run_with_retry_stdin_core() {
    local prompt_text="$1"; shift
    local tmp
    tmp=$(mktemp -t prd-prompt.XXXXXX) || { print -P "%F{red}[ERROR]%f mktemp failed"; return 1; }
    local n=1 delay=5
    # Hang guard (see _agent_guard_begin). After a supervisor-ordered restart
    # the supervisor's explanation is put in front of the original prompt.
    local _gtag="$PRD_GUARD_TAG" _gsid="" _gi _grestarts=0 _gnote=""
    PRD_GUARD_TAG=""
    for (( _gi = 1; _gi < $#; _gi++ )); do
        [[ "${@[_gi]}" == "--session-id" ]] && _gsid="${@[_gi+1]}"
    done
    while true; do
        if [[ "$SHUTDOWN_REQUESTED" == "true" ]]; then rm -f "$tmp"; return 130; fi
        # Re-write the prompt every attempt. The temp file can vanish mid-run
        # (the agent or the system may clean /tmp), and once it's gone every
        # later retry fails forever with "no such file". Rewriting is cheap and
        # makes retries resilient regardless of why the file disappeared.
        print -r -- "${_gnote}${prompt_text}" > "$tmp"
        local exit_status
        _agent_guard_begin "${_gsid:-$1}" "$1" "$_gsid" "${CAPTURE_STDOUT:-$PRD_PANE_LOG}" "$_gtag"
        if [[ -n "$CAPTURE_STDOUT" ]]; then
            # Optional opt-in capture: tee combined stdout+stderr to a file
            # while still streaming live. Used by the bug hunt so a report
            # the agent writes only to chat (and never to BUG_RESULTS_FILE)
            # is still recoverable and detectable. pipestatus[1] = the agent
            # not tee; tee's status is intentionally ignored.
            # CAPTURE_STDOUT_APPEND=1 keeps earlier attempts / earlier calls
            # (validation keeps one log per run across retries and nudges).
            # Read pipestatus inside each branch: after `fi` it is the if's own.
            if [[ -n "$CAPTURE_STDOUT_APPEND" ]]; then
                "$@" < "$tmp" 2>&1 | tee -a "$CAPTURE_STDOUT"
                exit_status=$pipestatus[1]
            else
                "$@" < "$tmp" 2>&1 | tee "$CAPTURE_STDOUT"
                exit_status=$pipestatus[1]
            fi
        elif [[ -n "$PRD_PANE_LOG" ]]; then
            # tmux-pane log mode: the pane's viewer is the display — send the
            # combined stream to the log it follows instead of stdout.
            "$@" < "$tmp" > "$PRD_PANE_LOG" 2>&1
            exit_status=$?
        else
            "$@" < "$tmp"
            exit_status=$?
        fi
        _agent_guard_end $exit_status
        if [[ -n "$GUARD_OUTCOME" && "$SHUTDOWN_REQUESTED" != "true" ]]; then
            if [[ "$GUARD_OUTCOME" == "restart" ]] && (( _grestarts < HANG_RESTART_MAX )); then
                (( _grestarts++ ))
                _gnote="$(_hang_resume_note "$GUARD_NOTE")

Your original instructions follow.

"
                print -P "%F{cyan}[HANG]%f Re-running ${_gsid:-$1} with the supervisor's guidance (restart $_grestarts/$HANG_RESTART_MAX)."
                continue
            fi
            rm -f "$tmp"
            print -P "%F{red}[HANG]%f ${_gsid:-$1} stopped as hung ($GUARD_OUTCOME). Not retrying."
            return 124
        fi
        if [[ $exit_status -eq 0 ]]; then rm -f "$tmp"; return 0; fi
        # A watchdog timeout (exit 124) means the process was stuck; retrying
        # immediately just re-hangs it. Surface as a hard failure so the caller
        # can stop instead of churning forever.
        if [[ $exit_status -eq 124 ]]; then
            rm -f "$tmp"
            print -P "%F{red}[TIMEOUT]%f Command killed by watchdog (exit 124). Not retrying."
            return 124
        fi
        print -P "%F{yellow}[RETRY]%f Command failed (exit $exit_status). Attempt $n. Retrying in ${delay}s..."
        sleep $delay
        ((n++))
    done
}

# Single-shot version of run_with_retry_stdin (no retry loop). For call sites
# that manage their own recovery/retry logic (e.g. the background research
# supervisor). Same MAX_ARG_STRLEN rationale: feed the prompt via stdin, not argv.
# Usage: run_agent_stdin <prompt_text> <agent> [agent-args...]
# tmux-pane wrapper: same contract as the run_with_retry wrapper.
run_agent_stdin() {
    local _pl="$PRD_PANE_LABEL" _ps="$PRD_PANE_SESSION"
    unset PRD_PANE_LABEL PRD_PANE_SESSION 2>/dev/null
    [[ -n "$_pl" ]] && prd_pane_open "$_pl" "$_ps" "$2"
    local _log="$PRD_PANE_LOG"
    prd_protect_snapshot
    _run_agent_stdin_core "$@"
    local _rc=$?
    prd_protect_enforce "${2:t}"
    [[ -n "$PRD_PANE_CUR" ]] && prd_pane_close
    [[ -n "$_log" ]] && rm -f "$_log" 2>/dev/null
    return $_rc
}

_run_agent_stdin_core() {
    local prompt_text="$1"; shift
    local tmp
    tmp=$(mktemp -t prd-prompt.XXXXXX) || return 1
    print -r -- "$prompt_text" > "$tmp"
    local _gtag="$PRD_GUARD_TAG" _gsid="" _gi
    PRD_GUARD_TAG=""
    for (( _gi = 1; _gi < $#; _gi++ )); do
        [[ "${@[_gi]}" == "--session-id" ]] && _gsid="${@[_gi+1]}"
    done
    _agent_guard_begin "${_gsid:-$1}" "$1" "$_gsid" "$PRD_PANE_LOG" "$_gtag"
    if [[ -n "$PRD_PANE_LOG" ]]; then
        "$@" < "$tmp" > "$PRD_PANE_LOG" 2>&1
    else
        "$@" < "$tmp"
    fi
    local _s=$?
    _agent_guard_end $_s
    rm -f "$tmp"
    [[ -n "$GUARD_OUTCOME" && $_s -eq 0 ]] && _s=1
    return $_s
}

# --- Validation checkpoint ----------------------------------------------------
# Validation is one of the longest agent runs (40+ min is normal). Its findings
# used to live only in ./validation_report.md, from a --no-session agent whose
# pane log was deleted on exit: when the report was missing, or anything after
# it failed (a misconfigured fixer, a crash, Ctrl-C), the next run had nothing
# to reuse and paid for the whole validation again. Now:
#   * validation runs under a named session (resumable, nudgeable) and its
#     stdout is kept in <session>/validation/*.log (gitignored);
#   * the moment it finishes, its artifacts are saved to <session>/validation/
#     with checkpoint.json = {status, fingerprint};
#   * a later run whose CODE fingerprint matches reuses the checkpoint and skips
#     the final gate + validation agent: status "validated" re-runs only the
#     fixer, "clean"/"fixed" skip straight to the bug hunt. --revalidate opts out.
# The fingerprint is a git tree of the working tree (tracked + untracked, honoring
# .gitignore) with the plan dir and the validation artifacts dropped, so pipeline
# bookkeeping commits (prd_snapshot refresh, tasks.json) do not invalidate it,
# while any code edit does. Empty output (not a git repo) = never reused.
_prd_code_fingerprint() {
    git rev-parse --is-inside-work-tree &>/dev/null || return 1
    local idx real out rel top
    idx=$(mktemp -t prd-fp.XXXXXX) || return 1
    real=$(git rev-parse --git-path index 2>/dev/null)
    # Seed from the real index so unchanged files are not re-hashed (stat cache).
    if [[ -n "$real" && -s "$real" ]]; then command cp -f -- "$real" "$idx"; else command rm -f -- "$idx"; fi
    local -a drop=(validate.sh validation_report.md validation_result.json)
    for rel in "$PLAN_DIR" "$SESSION_DIR"; do
        [[ -n "$rel" ]] || continue
        rel=$(realpath -m --relative-to=. -- "$rel" 2>/dev/null) || continue
        top=${rel%%/*}
        [[ -n "$top" && "$top" != . && "$top" != .. ]] && drop+=("$top")
    done
    out=$(
        export GIT_INDEX_FILE="$idx"
        [[ -s "$idx" ]] || git read-tree HEAD &>/dev/null || git read-tree --empty &>/dev/null
        git add -A -- . &>/dev/null
        git rm -r -q --cached --ignore-unmatch -- "${(u)drop[@]}" &>/dev/null
        git write-tree 2>/dev/null
    )
    command rm -f -- "$idx" "$idx.lock"
    [[ -n "$out" ]] || return 1
    print -r -- "$out"
}

_prd_val_ckpt_dir() { print -r -- "${SESSION_DIR:-.prd}/validation" }

# _prd_val_ckpt_save <status> <fingerprint> [note]
#   status: validated (report has issues / no verdict; fixer still owed)
#           fixing    (the fixer started and has not finished: its partial
#                      edits change the code, so this status is reused
#                      WITHOUT a fingerprint match - the edits are its own)
#           clean     (explicit hasIssues=false, issueCount=0)
#           fixed     (fixer finished and the post-fix gate passed)
# The fingerprint stored for validated/fixing is the VALIDATED tree's, which
# also names the fixer session - a resumed fixer keeps its context.
# Copies whichever validation artifacts are in the cwd, then writes
# checkpoint.json atomically. Never fails the run.
_prd_val_ckpt_save() {
    local st=$1 fp=$2 note=${3:-} d f sid
    [[ -n "$SESSION_DIR" && -d "$SESSION_DIR" ]] || return 1
    d=$(_prd_val_ckpt_dir)
    mkdir -p -- "$d" 2>/dev/null || return 1
    [[ -f "$d/.gitignore" ]] || print -r -- '*.log' > "$d/.gitignore"
    for f in validate.sh validation_report.md validation_result.json; do
        [[ -f "./$f" ]] && command cp -f -- "./$f" "$d/$f"
    done
    sid=${VALIDATION_SESSION_ID:-$(jq -r '.validation_session // ""' "$d/checkpoint.json" 2>/dev/null)}
    jq -n --arg s "$st" --arg fp "$fp" --arg n "$note" --arg sid "$sid" \
        --arg t "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
        '{status:$s, fingerprint:$fp, saved_at:$t, validation_session:$sid, note:$n}' \
        > "$d/checkpoint.json.tmp" 2>/dev/null \
        && command mv -f -- "$d/checkpoint.json.tmp" "$d/checkpoint.json"
}

# _prd_val_ckpt_status <fingerprint>: print the checkpoint's status and return 0
# when it was saved for exactly this code (or is "fixing") and is usable;
# return 1 otherwise.
_prd_val_ckpt_status() {
    local fp=$1 d ck st
    [[ -n "$SESSION_DIR" ]] || return 1
    d=$(_prd_val_ckpt_dir)
    [[ -f "$d/checkpoint.json" ]] || return 1
    ck=$(jq -r '.fingerprint // ""' "$d/checkpoint.json" 2>/dev/null)
    st=$(jq -r '.status // ""' "$d/checkpoint.json" 2>/dev/null)
    if [[ "$st" != fixing ]]; then
        [[ -n "$fp" && -n "$ck" && "$ck" == "$fp" ]] || return 1
    fi
    case "$st" in
        clean|fixed) ;;
        validated|fixing) [[ -f "$d/validation_report.md" ]] || return 1 ;;
        *) return 1 ;;
    esac
    print -r -- "$st"
}

# Put the checkpoint's artifacts back in the cwd (the fixer and cleanup read them there).
_prd_val_ckpt_restore() {
    local d f
    d=$(_prd_val_ckpt_dir)
    for f in validate.sh validation_report.md validation_result.json; do
        [[ -f "$d/$f" ]] && command cp -f -- "$d/$f" "./$f"
    done
    return 0
}

# Render the bug-hunt JSON contract (bug_hunt_result.json, TestResultsSchema:
# { hasBugs, bugs:[{id,severity,title,description,reproduction,location?}],
#   summary, recommendations }) into the TEST_RESULTS.md markdown the downstream
# bug-fix breakdown consumes as a PRD (it indexes sections by h2/h3).
#
# The orchestrator — NOT the bug-finder agent — owns this file. The agent only
# writes the structured JSON; we render the markdown so the output format is
# always correct regardless of which agent/model ran the hunt. Tolerates a
# ```json fence and missing optional fields.
#
# Usage: render_bug_results_md <json_path> <out_md_path>
render_bug_results_md() {
    local json="$1" out="$2"
    python3 - "$json" "$out" <<'PYEOF'
import json, re, sys
inp, outp = sys.argv[1], sys.argv[2]
raw = open(inp, encoding="utf-8").read()
m = re.search(r"```(?:json)?\s*(\{.*\})\s*```", raw, re.S)
try:
    data = json.loads(m.group(1) if m else raw)
except Exception as e:
    sys.stderr.write("render_bug_results_md: invalid JSON: %s\n" % e)
    sys.exit(1)
bugs = data.get("bugs") or []
summary = (data.get("summary") or "Bug hunt complete.").strip()
recs = data.get("recommendations") or []
sect = {
    "critical": ("## Critical Issues (Must Fix)",
                 "Issues that prevent core functionality from working."),
    "major":    ("## Major Issues (Should Fix)",
                 "Issues that significantly impact user experience or functionality."),
    "minor":    ("## Minor Issues (Nice to Fix)",
                 "Small improvements or polish items."),
}
L = ["# Bug Fix Requirements", "", "## Overview", summary, ""]
for sev in ("critical", "major", "minor"):
    grp = [b for b in bugs if str(b.get("severity", "")).lower() == sev]
    L += ["", sect[sev][0], sect[sev][1], ""]
    if not grp:
        L += ["None.", ""]
        continue
    for i, b in enumerate(grp, 1):
        L.append("### Issue %d: %s" % (i, b.get("title") or "Untitled"))
        L.append("**Severity**: %s%s" % (sev[:1].upper(), sev[1:]))
        if b.get("id"):
            L.append("**ID**: %s" % b["id"])
        if b.get("location"):
            L.append("**Location**: %s" % b["location"])
        L += ["", "**Description**:", b.get("description") or "-", "",
              "**Steps to Reproduce**:",
              b.get("reproduction") or b.get("steps_to_reproduce") or "-", ""]
L += ["## Testing Summary",
      "- Total bugs found: %d" % len(bugs),
      "- Critical: %d" % sum(1 for b in bugs if str(b.get("severity", "")).lower() == "critical"),
      "- Major: %d"    % sum(1 for b in bugs if str(b.get("severity", "")).lower() == "major"),
      "- Minor: %d"    % sum(1 for b in bugs if str(b.get("severity", "")).lower() == "minor")]
if recs:
    L += ["", "## Recommendations"] + ["- %s" % r for r in recs]
open(outp, "w", encoding="utf-8").write("\n".join(L) + "\n")
PYEOF
}

# Resolve the bug finder's verdict DETERMINISTICALLY from its own output.
#
# WHY THIS EXISTS: pi exposes no provider-level response-schema enforcement
# (no --output-schema / response_format), so a tool-using agent CANNOT be
# decode-constrained to JSON. The old design papered over that by (a) asking
# the agent to write a JSON file and (b) backstopping a missing file with a
# prose-regex scan of the transcript. Both are "hope", not "force": the agent
# frequently wrote a freeform markdown report instead of the file, and the
# regex could not see severity markers inside markdown TABLE cells, so 3 real
# bugs were once silently shipped under a NO_ISSUES_FOUND marker.
#
# This function makes the agent's EMITTED JSON the single source of truth and
# parses it ourselves, with a strict rule:
#   * CLEAN  iff the agent EXPLICITLY declared {hasBugs:false, bugs:[]}
#   * FOUND  iff the bugs array is non-empty
#   * INVALID otherwise (missing / malformed / self-contradictory)
# A run can reach CLEAN only through an explicit false declaration — there is
# no "clean by default". The caller treats INVALID as INCONSISTENT (refuses to
# mark the run done, keeps the transcript). The prose-regex scan is gone.
#
# Source priority: (1) $json_file if it already holds a valid TestResults
# object; (2) the LAST {...} / ```json``` block in $transcript that validates
# (prefering objects that carry an explicit hasBugs key). Severities are
# canonicalized (high/p0/blocker->critical, medium/p1/major->major,
# low/p2/minor/trivial->minor) so downstream staging is uniform regardless of
# the taxonomy the agent used.
#
# Side effects: on found/clean, writes the canonicalized object to $json_file
# (durable record of the declaration). The caller renders the markdown report.
# Stdout: one JSON line
#   {"verdict":"found|clean|invalid","bug_count":N,"source":"file|transcript|none","reason":"..."}
# Usage: resolve_bug_verdict <transcript_path> <json_file_path>
resolve_bug_verdict() {
    local transcript="$1" json_file="$2"
    if [[ -z "$transcript" && -z "$json_file" ]]; then
        print '{"verdict":"invalid","bug_count":0,"source":"none","reason":"no sources given"}'
        return
    fi
    python3 - "$transcript" "$json_file" <<'PYEOF'
import json, sys
transcript, json_file = sys.argv[1], sys.argv[2]

SEV = {'critical':'critical','crit':'critical','p0':'critical','high':'critical',
       'blocker':'critical','fatal':'critical','severe':'critical','urgent':'critical',
       'major':'major','p1':'major','medium':'major','moderate':'major','normal':'major',
       'minor':'minor','p2':'minor','low':'minor','trivial':'minor','cosmetic':'minor',
       'polish':'minor','nice':'minor','nice-to-have':'minor','nice to fix':'minor',
       'info':'minor','low-med':'minor','low\u2013med':'minor','low-medium':'minor'}
def canon(s):
    if s is None:
        return None
    return SEV.get(str(s).strip().lower())

def objects_in(text):
    """Yield (start, parsed) for every brace-balanced {...} that parses to a dict.
    Prefiltered: only '{' positions whose next 400 chars mention bugs/hasBugs,
    so a prose transcript with many stray braces stays fast."""
    if not text:
        return
    for i, c in enumerate(text):
        if c != '{':
            continue
        window = text[i:i+400]
        if 'bugs' not in window and 'hasBugs' not in window and 'has_bugs' not in window:
            continue
        depth = 0
        in_str = False
        esc = False
        for j in range(i, len(text)):
            ch = text[j]
            if in_str:
                if esc:
                    esc = False
                elif ch == '\\':
                    esc = True
                elif ch == '"':
                    in_str = False
            else:
                if ch == '"':
                    in_str = True
                elif ch == '{':
                    depth += 1
                elif ch == '}':
                    depth -= 1
                    if depth == 0:
                        try:
                            obj = json.loads(text[i:j+1])
                        except Exception:
                            obj = None
                        if isinstance(obj, dict):
                            yield i, obj
                        break

def is_testresults(o):
    return isinstance(o, dict) and isinstance(o.get('bugs'), list)

def best_object(text):
    with_hb = []
    without = []
    for start, o in objects_in(text):
        if not is_testresults(o):
            continue
        if 'hasBugs' in o:
            with_hb.append((start, o))
        else:
            without.append((start, o))
    pool = with_hb or without
    if not pool:
        return None
    pool.sort(key=lambda t: t[0])   # document order
    return pool[-1][1]              # last wins: the verdict is the agent's FINAL output

data = None
source = 'none'
if json_file:
    try:
        o = best_object(open(json_file, encoding='utf-8').read())
        if o is not None:
            data, source = o, 'file'
    except Exception:
        pass
if data is None and transcript:
    try:
        o = best_object(open(transcript, encoding='utf-8').read())
        if o is not None:
            data, source = o, 'transcript'
    except Exception:
        pass

if data is None:
    print(json.dumps({"verdict": "invalid", "bug_count": 0, "source": source,
                      "reason": "no TestResults JSON object found in file or transcript"}))
    sys.exit(0)

bugs = []
for b in data.get('bugs') or []:
    if not isinstance(b, dict):
        continue
    nb = dict(b)
    nb['severity'] = canon(b.get('severity')) or 'minor'
    bugs.append(nb)
has_bugs = data.get('hasBugs', None)

# CLEAN is valid ONLY as an explicit false declaration with no bugs listed.
if bugs:
    verdict = 'found'
elif has_bugs is False:
    verdict = 'clean'
else:
    if has_bugs is True:
        reason = "hasBugs=true but the bugs list is empty \u2014 agent claims bugs but listed none"
    else:
        reason = "bugs list empty and hasBugs not explicitly false \u2014 no explicit clean declaration"
    print(json.dumps({"verdict": "invalid", "bug_count": 0, "source": source, "reason": reason}))
    sys.exit(0)

canonical = {
    "hasBugs": verdict == 'found',
    "bugs": bugs,
    "summary": data.get('summary') or ("Bugs found." if verdict == 'found' else "No issues found."),
    "recommendations": data.get('recommendations') or [],
}
if json_file:
    try:
        open(json_file, 'w', encoding='utf-8').write(json.dumps(canonical, ensure_ascii=False, indent=2) + "\n")
    except Exception as e:
        sys.stderr.write("resolve_bug_verdict: could not write %s: %s\n" % (json_file, e))
print(json.dumps({"verdict": verdict, "bug_count": len(bugs), "source": source, "reason": "ok"}))
PYEOF
}

# Protects PRD.md and **/PRP.md from AI deletion.
# The autonomous bug finder, the validation fixer, and especially the cleanup
# agent sometimes delete these critical files. Because smart_commit runs
# `git add -A`, any such deletion would otherwise be staged and committed
# permanently by `stagecoach` - silently wiping the real PRD
# and every PRP on every bug-fix run. This mirrors restore_tasks_json: it
# detects PRD.md / PRP.md staged for deletion and restores them from HEAD.
# PRD.md and all PRP.md files are owned by humans / the orchestrator and MUST
# survive every commit.
restore_critical_files() {
    # rev-parse, not `-d .git`: in a git worktree .git is a FILE, so `-d` is false
    # and this guard silently disabled PRD/PRP deletion protection in every worktree.
    git rev-parse --git-dir &>/dev/null || return 0

    # PRD.md / PRP.md / the active PRD-or-standalone-plan file currently
    # staged for deletion (git add -A already ran).
    local deleted
    deleted=$(git diff --cached --name-only --diff-filter=D 2>/dev/null \
        | grep -E '(^|/)PRD\.md$|(^|/)PRP\.md$')
    # Also protect the active PRD / standalone plan file, whatever its name
    # (fixed-string match - no regex escaping of the path needed).
    if git diff --cached --name-only --diff-filter=D 2>/dev/null | grep -qxF "$PRD_FILE"; then
        deleted="$deleted"$'\n'"$PRD_FILE"
    fi
    [[ -z "$deleted" ]] && return 0

    local f
    for f in "${(@f)deleted}"; do
        [[ -z "$f" ]] && continue
        if git cat-file -e "HEAD:$f" 2>/dev/null; then
            git checkout HEAD -- "$f" 2>/dev/null \
                && print -P "%F{red}[PROTECT]%f Restored deleted critical file from HEAD: $f"
        else
            # Not in HEAD (created and deleted within the same run). Unstage the
            # deletion so this commit does not record the removal.
            git reset -q HEAD -- "$f" 2>/dev/null
            print -P "%F{yellow}[PROTECT]%f Cannot restore (not in HEAD); unstaged deletion of: $f"
        fi
    done
}

# --- Deterministic protected-spec backstop (layer 2; see compute_prd_protection) ---
#
# prd-protect.ts redirects write/edit on protected paths to spec_proposals/ and
# reverts bash mutations per tool call, but it is a fence, not a vault
# (concurrent parallel tool calls share one snapshot). This backstop is the
# deterministic layer: snapshot the protected files BEFORE each agent
# invocation, then enforce AFTER — any file whose content changed gets its
# rejected edit STASHED (nothing is ever lost) under
#   $SESSION_DIR/spec_violations/<timestamp>_<label>/<relpath>
# and the pre-call content restored, loudly. Because the snapshot is taken
# per agent call, human edits made BEFORE a call are preserved as the
# baseline; only edits that appear DURING an agent call are violations.
PRD_PROTECT_TMP=""
prd_protect_snapshot() {
    [[ -n "$PRD_PROTECTED" ]] || return 0
    if [[ -z "$PRD_PROTECT_TMP" ]]; then
        PRD_PROTECT_TMP=$(mktemp -d /tmp/prd-protect.XXXXXX 2>/dev/null) || { PRD_PROTECT_TMP=""; return 0; }
        : > "$PRD_PROTECT_TMP/index"
    fi
    local p rel
    while IFS= read -r p; do
        [[ -z "$p" || ! -f "$p" ]] && continue
        rel="${p#$PWD/}"; [[ "$rel" == "$p" ]] && rel="$p"
        mkdir -p "$PRD_PROTECT_TMP/$(dirname "$rel")"
        cp -p -- "$p" "$PRD_PROTECT_TMP/$rel"
        grep -qxF "$rel" "$PRD_PROTECT_TMP/index" 2>/dev/null || print -r -- "$rel" >> "$PRD_PROTECT_TMP/index"
    done < <(print -r -- "$PRD_PROTECTED")
}

# Revert + stash any protected file modified since the last snapshot.
# Usage: prd_protect_enforce <label>   (label names the agent step in the stash dir)
prd_protect_enforce() {
    local label="${1:-agent}"
    label="${label//[^A-Za-z0-9._-]/_}"
    [[ -n "$PRD_PROTECTED" && -n "$PRD_PROTECT_TMP" && -f "$PRD_PROTECT_TMP/index" ]] || return 0
    local rel p violated=0 stash_base stash
    stash_base="${SESSION_DIR:-/tmp}/spec_violations"
    while IFS= read -r rel; do
        [[ -z "$rel" ]] && continue
        p="$PWD/$rel"; [[ "$rel" == /* ]] && p="$rel"
        [[ -f "$PRD_PROTECT_TMP/$rel" ]] || continue
        if ! cmp -s -- "$p" "$PRD_PROTECT_TMP/$rel"; then
            # FORMATTING IS ALWAYS OK: a formatter / quality gate / pipeline pass
            # over the spec rewrites bytes, not substance. Same substance -> keep
            # the new bytes, re-baseline, no violation, no stash.
            if [[ -f "$p" ]] && _prd_diff_is_formatting_only "$PRD_PROTECT_TMP/$rel" "$p"; then
                print -P "%F{cyan}[PRD-PROTECT]%f $rel was reformatted without changing its substance - kept (formatting by quality-gate tools is always allowed)."
                cp -p -- "$p" "$PRD_PROTECT_TMP/$rel"
                continue
            fi
            violated=$((violated+1))
            stash="$stash_base/$(date +%Y%m%d-%H%M%S)_${label}"
            mkdir -p "$stash/$(dirname "$rel")"
            cp -- "$p" "$stash/$rel"
            cp -p -- "$PRD_PROTECT_TMP/$rel" "$p"
            print -P "%F{red}%B[PRD-PROTECT]%b%f AGENT MODIFIED PROTECTED FILE: $rel"
            print -P "%F{red}[PRD-PROTECT]%f Reverted; rejected edit stashed at $stash/$rel"
        fi
    done < "$PRD_PROTECT_TMP/index"
    if (( violated > 0 )); then
        print -P "%F{red}[PRD-PROTECT]%f The SUBSTANCE of Spec/PRD files is human-owned (formatting-only changes are kept; everything else is reverted). Findings belong in ${PRD_PROTECTED_REDIRECT:-the session's architecture/ dir}."
        print -P "%F{red}[PRD-PROTECT]%f If the spec genuinely needs this change, apply the stashed edit by hand and re-run."
    fi
    return 0
}
# --- end protected-spec backstop ---

# Bounded retry for stagecoach commits. DELIBERATELY separate from run_with_retry,
# whose exit-124 special-case is correct for the IMPLEMENTATION/PRP agents (a 124
# there means a hung subprocess — headless editor / test runner — that would just
# re-hang) but WRONG for stagecoach.
#
# stagecoach's 124 is its OWN generation-timeout exit code (see its
# internal/provider/executor.go: "timeout ⇒ err IS context.DeadlineExceeded
# (orchestrator: exit 124 + rescue)", default 120s via --timeout /
# STAGECOACH_TIMEOUT / [defaults].timeout). For a one-shot commit-message call
# that is TRANSIENT LLM-API slowness, not a stuck subprocess:
#   - the index is untouched on a stagecoach timeout (it builds a recovery tree
#     object but never resets the staging area — the "git commit-tree …" hint it
#     prints runs against the still-staged files),
#   - its lock is released on the rescue exit (OnRescueExit: lock.ReleaseCurrent),
# so retrying is safe and very likely to succeed.
#
# Bounded (COMMIT_RETRY_MAX) with exponential backoff so a genuinely-down API
# can't stall the pipeline forever. On exhaustion we fall back to a plain
# `git commit` so a completed item's changes are never stranded uncommitted —
# the same orphan risk the [RECOVERY] path in execute_item guards against —
# AND wake the failure supervisor (supervise_commit_failure): the commit
# process is known error-prone, and a full run of failures is a systematic
# finding worth a diagnosis even when the fallback saved the work (otherwise
# every later commit silently degrades to "chore: fallback" messages forever).
# In the background commit subshell this runs inside the tracked COMMIT_BG_PID,
# so the next smart_commit / the EXIT trap wait the supervision out via
# await_inflight_commit — commit serialization naturally covers it.
#
# Wake the failure supervisor when the stagecoach commit retry budget
# (COMMIT_RETRY_MAX) is exhausted. Same rules as any other supervisor session:
#   * RE-USES the SAME per-item supervisor session as the current work scope
#     item's other failures (the session id is deterministic from item + run
#     tag, so implementation failures and commit failures of one item share a
#     conversation); a commit outside the execution loop (validation stage)
#     falls back to the session itself.
#   * Gets the standard diagnosis prompt + prd-sv toolbox + authority —
#     including making the commit with its own hands when the fallback could
#     not (clear a stale index.lock, repair state, plain `git commit`).
#   * Writes decision_N.json next to the item's other decisions; escalation
#     goes through the normal ESCALATION.md / Mattermost / tmux-chat path and
#     marks the item Failed (its work is not persisted — same semantics as any
#     other escalated failure).
# Decisions that make no sense for a commit failure (replan / rebreakdown —
# the work is done, only the commit failed; re-execs from this background
# subshell would be catastrophic) are honoured as "supervisor intervened";
# the caller then makes one final salvage commit attempt.
# Usage: supervise_commit_failure <stagecoach-exit> <attempts> <fallback-committed true|false>
supervise_commit_failure() {
    local sc_rc=$1 attempts=$2 fb_committed=$3
    # This subshell IS the in-flight commit ($COMMIT_BG_PID was inherited
    # pointing at ourselves): clear it so await_inflight_commit /
    # quarantine_item_work never try to wait on our own pid.
    COMMIT_BG_PID=""
    # Recursion guard: _sup_escalate's halt path calls smart_commit, whose
    # commit could exhaust its budget again and re-enter supervision while
    # the supervisor is already on it. Shell vars are inherited by nested
    # commit subshells, so this holds across the nesting; the parent's copy
    # is untouched (this is a subshell-local set), so later items supervise
    # normally.
    [[ "${_COMMIT_SUP_ACTIVE:-0}" == "1" ]] && return 0
    _COMMIT_SUP_ACTIVE=1
    [[ -n "$SESSION_DIR" ]] || return 0
    supervisor_enabled || return 0
    [[ "$SHUTDOWN_REQUESTED" == "true" ]] && return 0

    # Current work scope item: the item being executed when the commit was
    # staged (CURRENT_PROCESSING_ID, set by execute_item), falling back to
    # the session itself for commits outside the execution loop.
    local id="${CURRENT_PROCESSING_ID:-}"
    local dirname=""
    if [[ -n "$id" && -d "$SESSION_DIR/${id//./}" ]]; then
        dirname="$SESSION_DIR/${id//./}"
    else
        id="session"
        dirname="$SESSION_DIR"
    fi
    # Item coordinates (title lookup in the supervisor prompt).
    local p=1 m=1 t=1 s=1
    [[ "$id" =~ P([0-9]+) ]] && p=${match[1]}
    [[ "$id" =~ \.M([0-9]+) ]] && m=${match[1]}
    [[ "$id" =~ \.T([0-9]+) ]] && t=${match[1]}
    [[ "$id" =~ \.S([0-9]+) ]] && s=${match[1]}

    # Hook-failure context gathered by run_commit_with_retry (empty for
    # non-hook failures): when the repo's own quality gate — not stagecoach's
    # LLM — rejected the work, say so, and point the supervisor at the
    # fix-round transcripts.
    local _hook_ctx=""
    if [[ -n "${COMMIT_HOOK_FIX_STATE:-}" ]]; then
        _hook_ctx="${COMMIT_HOOK_FIX_STATE}. "
        [[ -n "${COMMIT_HOOK_FIX_SESSION:-}" ]] && _hook_ctx+="The fix rounds ran in implementation session ${COMMIT_HOOK_FIX_SESSION}; their transcripts are $dirname/supervisor/commit-fix-round*.log. "
    fi
    if [[ "$fb_committed" == "true" ]]; then
        _item_fail_note "$dirname" commit_failed "stagecoach commit generation failed $attempts time(s) (last exit $sc_rc). ${_hook_ctx}The fallback plain commit saved the staged work, but the commit process is now failing systematically: diagnose why (stagecoach config/auth/API) so later commits get real messages again." "$COMMIT_BG_LOG"
    else
        _item_fail_note "$dirname" commit_failed "stagecoach commit generation failed $attempts time(s) (last exit $sc_rc) AND the fallback plain git commit failed — the staged work for this item is at risk of being orphaned. ${_hook_ctx}Salvage it (you may commit it yourself)." "$COMMIT_BG_LOG"
    fi

    print -P "%F{magenta}[GIT]%f Commit retry budget exhausted — waking the failure supervisor ($SUPERVISOR_AGENT) for $id (same session as this item's other failures)." >&"$PRD_TTY_FD"
    local -a _prior
    _prior=("$dirname/supervisor"/decision_*.json(N))
    local _why=""
    if ! supervise_failure $(( ${#_prior} + 1 )) "$id" "$dirname" "$p" "$m" "$t" "$s"; then
        [[ "$SHUTDOWN_REQUESTED" == "true" ]] && return 0
        _why="The supervisor could not produce a decision for the commit failure (stagecoach exit $sc_rc after $attempts attempts; fallback commit: $fb_committed)."
    elif [[ "$SUP_ACTION" == "escalate" ]]; then
        _why="Commit failure escalated by the supervisor: $(jq -r '.summary // ""' "$SUP_DECISION_FILE" 2>/dev/null)"
    else
        print -P "%F{cyan}[GIT]%f Supervisor ruled '$SUP_ACTION' for the commit failure — proceeding to the salvage attempt." >&"$PRD_TTY_FD"
        return 0
    fi
    if [[ "$id" == "session" ]]; then
        # Session-level commit (no current work item): nothing to mark Failed
        # or quarantine — record the escalation and ping the human directly.
        mkdir -p "$SESSION_DIR/supervisor"
        local esc="$SESSION_DIR/supervisor/ESCALATION-commit.md"
        {
            print -r -- "# ESCALATION — commit failure (session-level)"
            print -r -- "- When: $(date '+%Y-%m-%d %H:%M:%S')"
            print -r -- "- stagecoach exit $sc_rc after $attempts attempts; fallback commit: $fb_committed"
            print -r -- ""
            print -r -- "$_why"
            print -r -- ""
            print -r -- "Commit log: ${COMMIT_BG_LOG}"
        } > "$esc"
        notify_human ":rotating_light: **prd pipeline commit failure**"$'\n'"$(_prd_notify_identity)"$'\n'"$_why"$'\n'"Details: \`${esc:A}\`" || true
        print -P "%F{red}%B[ESCALATE]%b%f Commit failure needs a human: $_why"
        print -r -- "           Details: $esc"
        return 1
    fi
    _sup_escalate "$id" "$dirname" "$_why"
    return 1
}

# Detect a hook-caused rescue in a captured stagecoach attempt: one of the
# repo's own hooks (pre-commit / prepare-commit-msg / commit-msg / post-commit)
# exited non-zero or timed out, so stagecoach aborted the commit (Rescue, exit
# 3) with the staged files safely snapshotted. The hook's lint/format/test
# output passes through verbatim on stagecoach's stdout/stderr (its hooks
# runner: "stdout/stderr pass through verbatim — a noisy hook is the user's
# hook"), but the CAUSE line that NAMES the hook is verbose-only — which is
# why run_commit_with_retry always passes --verbose.
# Usage: _commit_hook_failed <capture-log>   (returns 0 iff a hook rejected it)
_commit_hook_failed() {
    [[ -n "$1" && -f "$1" ]] || return 1
    grep -qE 'DEBUG: cause: hook [A-Za-z0-9_-]+ failed' "$1" 2>/dev/null
}

# Re-stage exactly the paths the in-flight commit already carries, from the
# (now repaired) working tree. NEVER `git add -A` from the commit subshell:
# the pipeline may already be implementing the NEXT item, and only the paths
# already staged for THIS commit belong in its snapshot — a blanket add would
# sweep the next item's in-flight work into this item's commit. New files the
# fix agent created deliberately stay unstaged: they ride the next commit.
_restage_commit_paths() {
    git diff --cached --name-only -z 2>/dev/null | xargs -0 -r -- git add -- 2>/dev/null
    return 0
}

# One hook-rejection fix round: re-invoke the implementation agent WITH THE
# HOOK'S OWN OUTPUT so it can repair the work the deterministic commit
# rejected. That commit is this pipeline's real per-item quality gate — a
# pre-commit rejection (lint, format, coverage, tests) means the item's
# "Complete" was premature, and the only correct response is to send the
# findings back to the agent that wrote the code and re-commit, exactly as a
# failed verification would. Runs inside the background-commit subshell (the
# same place supervise_commit_failure already runs agents), so commit
# serialization via await_inflight_commit covers it: the next smart_commit
# and the EXIT trap wait for the fix rounds to finish.
#
# Concurrency: the pipeline may already be researching/implementing the NEXT
# item while this runs. Safe by construction for the commit itself — the fix
# agent repairs the working tree and _restage_commit_paths re-stages ONLY the
# paths this commit already carries, so the next item's in-flight edits
# cannot be swept into this item's snapshot.
#
# Usage: commit_hook_fix_round <capture-log> <round> <max-rounds>
commit_hook_fix_round() {
    local log=$1 round=$2 max=$3
    [[ "$SHUTDOWN_REQUESTED" == "true" ]] && return 1
    [[ -n "$log" && -f "$log" ]] || return 1

    # Owning item (same resolution as supervise_commit_failure): the item
    # being executed when the commit was staged; session-level commits
    # (validation stage, end of run) fall back to the session itself.
    local id="${CURRENT_PROCESSING_ID:-}" dirname=""
    if [[ -n "$id" && -d "$SESSION_DIR/${id//./}" ]]; then
        dirname="$SESSION_DIR/${id//./}"
    else
        id="session-level commit"
        dirname="$SESSION_DIR"
    fi
    # Resume the ITEM's implementation session: the agent that wrote the
    # rejected code already holds its full context there. Session-level
    # commits get a dedicated fix session.
    local sid="prd-impl-$(basename "$dirname")"
    [[ "$id" == "session-level commit" ]] && sid="prd-commitfix-$(basename "$SESSION_DIR")"
    COMMIT_HOOK_FIX_SESSION="$sid"

    # What the hook said (bounded tail — the findings and the cause line live
    # at the end of the capture) and what is staged (the repair targets).
    local hook_out="" staged_list="" n_staged=0
    hook_out=$(tail -c 48000 "$log" 2>/dev/null)
    n_staged=$(git diff --cached --name-only 2>/dev/null | wc -l | tr -d ' ')
    [[ "$n_staged" == <-> ]] || n_staged=0
    staged_list=$(git diff --cached --name-only 2>/dev/null | sed 's/^/  - /' | head -n 60)
    (( n_staged > 60 )) && staged_list+=$'\n'"… and $(( n_staged - 60 )) more"

    local prompt="[PIPELINE ORCHESTRATOR — COMMIT QUALITY GATE REJECTED YOUR WORK]
The pipeline staged your completed work for $id and asked stagecoach to create the
deterministic quality-gate commit. The repository's git hook REJECTED it — the work is
NOT done until this commit lands. This is not a transient error: the exact same
findings will fail every retry until the code itself is fixed.

THE HOOK'S OUTPUT (verbatim, from the rejected commit attempt):
$hook_out

STAGED FILES THIS COMMIT WILL CARRY ($n_staged):
$staged_list

YOUR JOB:
1. Fix every finding the hook reported — in the working tree, in the files listed above.
2. Verify with the project's own tools: run the same linter/formatter/test commands the
   hook uses against those files until they pass with ZERO errors and ZERO warnings.
3. If a finding is a true false positive of the hook's configuration, fix the code so
   the rule is satisfied anyway when reasonably possible; only if that is genuinely
   impossible, say so in your result message.

RULES (hard):
- NEVER disable, bypass, or reconfigure the gate: no edits to .githooks/, husky /
  lint-staged config, eslint/prettier configs, no skip-hook env tricks, and no
  suppression comments whose only purpose is to silence a fixable finding.
- Do NOT run any state-changing git command (add, commit, stash, checkout, restore):
  the orchestrator re-stages and re-commits when you are done.
- Do NOT touch anything under plan/, tasks.json, PRD.md, any PRP.md, or any PRD
  companion doc — pipeline state, human-owned.
- Change ONLY what the findings require; this is a repair, not a rewrite.
- Never wait on a process with pgrep/pidof using a pattern that appears in your own
  command line — your bash -c wrapper matches itself and the wait never exits (a real
  run lost ~50 minutes to exactly this); poll the artifact the process produces (log
  tail, done-flag file), bracket-escape any pgrep -f pattern, and wrap any wait in a
  \`timeout 300\` guard so it cannot hang the run.

When every finding is fixed and verified, end with exactly {\"result\":\"success\"}.
If you are genuinely blocked, end with {\"result\":\"issue\",\"message\":\"…\"} and explain."

    print -P "%F{cyan}[GIT]%f Commit-fix round $round/$max for $id — resuming the implementation agent (session $sid) with the hook's findings."
    # Isolated protect-snapshot for this round: the main pipeline's own
    # snapshot/enforce pair may be mid-flight for ITS agent, and sharing the
    # inherited PRD_PROTECT_TMP from this subshell would let the two clobber
    # each other's baselines.
    local _keep_tmp="$PRD_PROTECT_TMP" _out="" _rc=1
    PRD_PROTECT_TMP=""
    prd_protect_snapshot
    _out=$(mktemp -t prd-commitfix.XXXXXX 2>/dev/null) || _out=""
    prd_pane_open "commit-fix $id" "$sid" "$IMPL_AGENT"
    _agent_announce "commit-fix $id" "$IMPL_AGENT" "$sid" ""
    _agent_guard_begin "commit-fix $id" "$IMPL_AGENT" "$sid" "$_out"
    if [[ -n "$_out" ]]; then
        PI_AGENT_TIMEOUT="${COMMIT_FIX_TIMEOUT:-3600}" $IMPL_AGENT --session-id "$sid" -p "$prompt" < /dev/null > "$_out" 2>&1
    else
        PI_AGENT_TIMEOUT="${COMMIT_FIX_TIMEOUT:-3600}" $IMPL_AGENT --session-id "$sid" -p "$prompt" < /dev/null
    fi
    _rc=$?
    _agent_guard_end $_rc
    [[ -n "$PRD_PANE_CUR" ]] && prd_pane_close
    prd_protect_enforce "commit-fix"
    # Keep the round's transcript beside the item's other supervisor evidence:
    # the record of what the agent was told and did (the supervisor reads it if
    # the fix budget is later exhausted).
    if [[ -n "$_out" && -s "$_out" && -n "$dirname" ]]; then
        mkdir -p "$dirname/supervisor" 2>/dev/null
        cp -f "$_out" "$dirname/supervisor/commit-fix-round$round-$(date +%Y%m%d-%H%M%S).log" 2>/dev/null
    fi
    [[ -n "$_out" ]] && rm -f "$_out"
    [[ -n "$PRD_PROTECT_TMP" ]] && rm -rf "$PRD_PROTECT_TMP"
    PRD_PROTECT_TMP="$_keep_tmp"
    if [[ $_rc -ne 0 ]]; then
        print -P "%F{yellow}[GIT]%f Commit-fix agent exited $_rc — retrying the commit anyway (the hook itself is the arbiter)."
        return 1
    fi
    print -P "%F{cyan}[GIT]%f Commit-fix agent finished — re-staging this commit's paths and retrying stagecoach."
    return 0
}

run_commit_with_retry() {
    local n=1
    local delay=$COMMIT_RETRY_DELAY
    local rc
    # Hook-rejection routing state for this commit sequence (cleared per
    # sequence: nested commit subshells inherit the enclosing values).
    COMMIT_HOOK_FIX_STATE=""
    COMMIT_HOOK_FIX_SESSION=""
    local hook_rounds=0 hook_line="" hook_exhausted=false _hfix=""
    # --verbose: the CAUSE line that names a failing repo hook is printed only
    # under -v (stagecoach appends "DEBUG: cause: hook pre-commit failed: exit
    # status 1" after the rescue block), while the hook's own output passes
    # through verbatim either way.
    local -a sc_args=("$@")
    (( ${sc_args[(Ie)--verbose]} )) || sc_args+=(--verbose)
    local alog=""
    # Fix rounds need a runnable implementation-agent wrapper.
    local hook_fixable=false
    (( $+functions[$IMPL_AGENT] || $+commands[$IMPL_AGENT] )) && hook_fixable=true
    while true; do
        [[ "$SHUTDOWN_REQUESTED" == "true" ]] && return 130
        # Capture the attempt (stdout+stderr merged) so a hook rejection can
        # be detected and its findings handed verbatim to the fix agent; the
        # capture is echoed through so COMMIT_BG_LOG keeps the full history
        # exactly as before.
        alog=$(mktemp -t prd-scattempt.XXXXXX 2>/dev/null) || alog=""
        if [[ -n "$alog" ]]; then
            stagecoach "${sc_args[@]}" >"$alog" 2>&1
            rc=$?
            cat "$alog"
        else
            stagecoach "${sc_args[@]}"
            rc=$?
        fi
        [[ $rc -eq 0 ]] && { [[ -n "$alog" ]] && rm -f "$alog"; return 0; }
        # Exit 2 = nothing to commit after stagecoach's own auto-stage (clean
        # tree): the work is already persisted — retrying is pointless.
        if [[ $rc -eq 2 ]]; then
            print -P "%F{yellow}[GIT]%f stagecoach: nothing to commit (exit 2)."
            [[ -n "$alog" ]] && rm -f "$alog"
            return 0
        fi
        if [[ "$SHUTDOWN_REQUESTED" == "true" || $rc == (129|130|137|143) ]]; then
            [[ -n "$alog" ]] && rm -f "$alog"
            return 130
        fi

        # HOOK REJECTION — deterministic, never transient. The repo's quality
        # gate refused the staged work; blind retries hit the identical
        # findings every time. Route the hook's output back to the
        # implementation agent (the deterministic commit IS this pipeline's
        # per-item validation), re-stage, and retry after each repair round.
        if [[ -n "$alog" ]] && _commit_hook_failed "$alog"; then
            hook_line=$(grep -E 'DEBUG: cause: hook' "$alog" 2>/dev/null | tail -1)
            COMMIT_HOOK_LAST="$hook_line"
            if [[ "$hook_fixable" != true ]] || (( hook_rounds >= COMMIT_HOOK_FIX_MAX )); then
                hook_exhausted=true
                if [[ "$hook_fixable" != true ]]; then
                    COMMIT_HOOK_FIX_STATE="The repo's git hook rejected the commit (${hook_line#DEBUG: cause: }) and no implementation-agent wrapper ($IMPL_AGENT) is available for a fix round"
                else
                    COMMIT_HOOK_FIX_STATE="The repo's git hook rejected the commit and $hook_rounds implementation-agent fix round(s) did not make it pass (${hook_line#DEBUG: cause: }) — the work fails its own deterministic quality gate"
                fi
                rm -f "$alog"; alog=""
            else
                (( hook_rounds++ ))
                print -P "%F{yellow}[GIT]%f ${hook_line#DEBUG: cause: }: the quality gate rejected the staged work (deterministic — a blind retry cannot fix it). Fix round $hook_rounds/$COMMIT_HOOK_FIX_MAX: re-invoking the implementation agent with the hook's output..."
                commit_hook_fix_round "$alog" "$hook_rounds" "$COMMIT_HOOK_FIX_MAX"
                rm -f "$alog"; alog=""
                _restage_commit_paths
                continue    # retry stagecoach immediately; the transient budget (n) is untouched
            fi
        fi
        [[ -n "$alog" ]] && { rm -f "$alog"; alog=""; }

        if (( n >= COMMIT_RETRY_MAX )) || [[ "$hook_exhausted" == true ]]; then
            (( hook_rounds > 0 )) && _hfix=" and $hook_rounds hook-fix round(s)"
            print -P "%F{red}[GIT]%f stagecoach failed after $n attempt(s)$_hfix (last exit $rc)."
            # Last resort: preserve the staged work with a clearly-labeled commit so
            # the pipeline never orphans a completed item. Amend/reword later.
            local fb_committed=false
            if git diff --staged --quiet 2>/dev/null; then
                print -P "%F{yellow}[GIT]%f Nothing staged after stagecoach failure; leaving index as-is."
            elif git commit -m "chore: stagecoach commit-gen failed (exit $rc); fallback commit" &>/dev/null; then
                fb_committed=true
                print -P "%F{yellow}[GIT]%f Fallback commit created (reword later). Original stagecoach exit: $rc"
            else
                print -P "%F{red}[GIT]%f Fallback commit also failed. Staged changes remain in the index."
            fi
            # Retry budget exhausted — the commit process failed enough times
            # to meet the threshold: hand it to the failure supervisor (same
            # per-item supervisor session as any other failure of the current
            # work scope item; see supervise_commit_failure above).
            supervise_commit_failure "$rc" "$n" "$fb_committed"
            # The supervisor may have removed the blocker (or committed the
            # staged work itself): one salvage attempt for whatever is still
            # staged, so completed work is never left orphaned in the index.
            if [[ "$fb_committed" != true ]] && ! git diff --staged --quiet 2>/dev/null; then
                if git commit -m "chore: commit salvaged after supervisor intervention (stagecoach exit $rc)" &>/dev/null; then
                    print -P "%F{yellow}[GIT]%f Salvage commit created after supervisor intervention."
                    return 0
                fi
                print -P "%F{red}[GIT]%f Staged changes remain uncommitted in the index."
                return $rc
            fi
            [[ "$fb_committed" == true ]] && return 0
            return $rc
        fi

        print -P "%F{yellow}[GIT]%f stagecoach failed (exit $rc, attempt $n/$COMMIT_RETRY_MAX). Retrying in ${delay}s..."
        sleep $delay
        delay=$(( delay * 2 ))
        (( delay > 120 )) && delay=120
        ((n++))
    done
}

# Block until the in-flight background commit (if any) finishes, then report its
# result. No-op when nothing is running. Called at the top of smart_commit (to
# serialize: never two stagecoaches racing on the repo — commit generation is
# seconds vs the minutes/hours of research+impl between two commits, so this
# almost never actually blocks) and from the EXIT trap (so a commit in flight
# when the script ends is never lost). Also called before the bug-hunt stage's
# direct `git commit`s and before re-exec, for the same reason.
await_inflight_commit() {
    COMMIT_BG_OUTCOME="none"
    [[ -z "$COMMIT_BG_PID" ]] && return 0
    if kill -0 "$COMMIT_BG_PID" 2>/dev/null; then
        print -P "%F{blue}[GIT]%f Waiting for in-flight background commit (PID $COMMIT_BG_PID) to finish..."
        # NEVER bare-`wait` on COMMIT_BG_PID: zsh's wait can hang forever on a
        # background pid that already exited and was reaped during a long gap
        # between launch_commit_async and this call (observed 2026-11-24:
        # orchestrator wedged in wait_woken with zero children, zsh 5.9.2;
        # the commit itself had landed). Poll pid liveness with a bounded
        # budget, then judge success by git evidence — HEAD advanced past the
        # pre-launch COMMIT_BG_BASE — not an exit code we may never collect.
        #
        # COMMIT_AWAIT_MAX budgets an ORDINARY run (message generation plus the
        # transient retries). A hook-rejection FIX ROUND is a different animal:
        # the subshell re-invokes the implementation agent, bounded by
        # COMMIT_FIX_TIMEOUT per round x COMMIT_HOOK_FIX_MAX rounds, and that
        # agent is editing the tree while it runs. Once a fix round has started
        # the budget grows to cover that whole bounded loop: the next dispatch
        # must not land on a tree a fix agent is rewriting, and the rejected
        # item must not be treated as done while its commit is still open.
        local _aw=0 _budget=${COMMIT_AWAIT_MAX:-3600} _fix_seen=0
        while kill -0 "$COMMIT_BG_PID" 2>/dev/null; do
            if (( ! _fix_seen )) && grep -q 'Fix round' "$COMMIT_BG_LOG" 2>/dev/null; then
                _fix_seen=1
                _budget=$(( _budget + COMMIT_HOOK_FIX_MAX * COMMIT_FIX_TIMEOUT ))
                print -P "%F{yellow}[GIT]%f The commit was rejected by a git hook and its fix round is running in the background (bounded: $COMMIT_HOOK_FIX_MAX round(s) x ${COMMIT_FIX_TIMEOUT}s). Holding until it lands or gives up."
            fi
            if (( ++_aw > _budget )); then
                print -P "%F{red}[GIT]%f Background commit (PID $COMMIT_BG_PID) still alive after ${_aw}s; stopping rather than racing it. Log tail:"
                [[ -f "$COMMIT_BG_LOG" ]] && tail -n 20 "$COMMIT_BG_LOG" 2>/dev/null
                FORCE_SHUTDOWN=true
                [[ "$_PRD_EXIT_WAITING" == true ]] && return 1
                exit 1
            fi
            sleep 1
        done
    fi
    # Judge by git evidence — HEAD advanced past the pre-launch COMMIT_BG_BASE —
    # whether we just waited or the subshell had already exited before this
    # call. COMMIT_BG_OUTCOME records the verdict for the commit-before-dispatch
    # guard (_item_baseline_capture): 'failed' means the previous item's work
    # is STILL STAGED and the next dispatch lands on a dirty tree.
    local _head
    _head=$(git rev-parse HEAD 2>/dev/null)
    if [[ -n "$COMMIT_BG_BASE" && "$_head" != "$COMMIT_BG_BASE" ]]; then
        COMMIT_BG_OUTCOME="landed"
        print -P "%F{green}[GIT]%f Background commit completed (PID $COMMIT_BG_PID)."
    elif git diff --staged --quiet 2>/dev/null; then
        COMMIT_BG_OUTCOME="skipped"   # nothing to commit (exit 2) or nothing was staged
        print -P "%F{yellow}[GIT]%f Background commit process ended without a new commit (PID $COMMIT_BG_PID; nothing staged)."
    else
        COMMIT_BG_OUTCOME="failed"
        print -P "%F{red}[GIT]%f Background commit process ended WITHOUT a commit and its work is STILL STAGED (PID $COMMIT_BG_PID). It rides the next smart_commit. Log tail:"
        [[ -f "$COMMIT_BG_LOG" ]] && tail -n 20 "$COMMIT_BG_LOG" 2>/dev/null
    fi
    COMMIT_BG_PID=""
    [[ -f "$COMMIT_BG_LOG" ]] && rm -f "$COMMIT_BG_LOG"
    COMMIT_BG_LOG=""
    COMMIT_BG_BASE=""
}

# Launch stagecoach (with its bounded retry loop) in the background and return
# immediately. The caller (smart_commit) has ALREADY staged everything, so
# stagecoach snapshots the index the instant it starts and we are free to proceed
# to the next operation while the commit message is generated. Retries on failure
# (and the fallback plain `git commit`) live inside the background subshell via
# run_commit_with_retry; stagecoach is so much faster than research/implementation
# there is virtually no chance of it ever committing the wrong files. See
# await_inflight_commit for serialization.
launch_commit_async() {
    await_inflight_commit   # never two stagecoaches at once
    # The supervisor may persist an escalation from inside the commit worker.
    # Do it inline so no second worker can outlive the guarded one.
    if [[ "${_COMMIT_SUP_ACTIVE:-0}" == 1 ]]; then
        run_commit_with_retry
        return $?
    fi
    COMMIT_BG_LOG=$(mktemp -t prd-commit.XXXXXX.log 2>/dev/null) || return 1
    COMMIT_BG_BASE=$(git rev-parse HEAD 2>/dev/null)   # success evidence for await_inflight_commit
    ( _run_owned_commit "$$" ) >"$COMMIT_BG_LOG" 2>&1 &
    COMMIT_BG_PID=$!
    print -P "%F{blue}[GIT]%f Commit generation launched in background (PID $COMMIT_BG_PID); proceeding without blocking."
}

_run_owned_commit() {
    trap - EXIT HUP TERM
    zmodload zsh/system || return 1
    local owner=$1 worker=$sysparams[pid] ready="$COMMIT_BG_LOG.ready" i
    "$PRD_SV" watch-commit "$owner" "$worker" "$ready" &
    local watcher=$!
    # Fail closed if the watchdog can't start. It must be watching before any
    # command is allowed to touch Git, even if the parent dies during launch.
    for i in {1..100}; do
        [[ -f "$ready" ]] && break
        kill -0 "$watcher" 2>/dev/null || break
        sleep 0.05
    done
    if [[ ! -f "$ready" ]]; then
        print -u2 -- '[GIT] Commit cancelled: ownership watchdog did not start.'
        return 1
    fi
    export PRD_COMMIT_TAG="$ready"
    # The first Ctrl+C drains finished work. Forced exits are handled by the
    # watchdog, which cancels this worker and its tagged commands.
    SHUTDOWN_REQUESTED=false
    run_commit_with_retry
}

# Normal exits drain in-flight work; forced exits leave the index/worktree for
# review. exec does not trigger EXIT, so re-execs still explicitly await first.
_exit_await_commit() {
    _PRD_EXIT_WAITING=true
    _prd_exit_cleanup
    [[ "$FORCE_SHUTDOWN" == "true" ]] && return 0
    await_inflight_commit
}
_force_signal_exit() {
    FORCE_SHUTDOWN=true
    # zsh ignores exit while already executing EXIT (e.g. closing the tmux
    # pane while waiting for stagecoach). The watchdog handles SIGKILL too.
    [[ "$_PRD_EXIT_WAITING" == true ]] && kill -9 $$
    exit "$1"
}
trap _exit_await_commit EXIT
trap '_force_signal_exit 129' HUP
trap '_force_signal_exit 143' TERM

# Protects tasks.json and the plan directory from AI "cleanup"
smart_commit() {
    # Serialize: wait for any prior background stagecoach to finish before we
    # touch the index again. Commit generation is seconds vs the minutes/hours
    # between two smart_commit calls, so this is almost always a no-op — but it
    # guarantees we never stage new work while a previous commit is still being
    # assembled (which could otherwise race on HEAD/index and lose data).
    await_inflight_commit

    print -P "%F{blue}[GIT]%f Staging changes..."
    # Last-line spec guard (layer 2): revert + stash any protected-file edit
    # that appeared since the last agent call (e.g. written by an orphaned
    # background process an agent spawned). Runs BEFORE `git add -A` so a
    # violation can never be staged, let alone committed.
    prd_protect_enforce "pre-commit"
    git add -A

    # Surface captured spec proposals: prd-protect.ts diverted agent edits of
    # protected PRD components here instead of letting them wedge the session.
    if [[ -n "${PRD_PROPOSED:-}" && -s "${PRD_PROPOSED}/manifest.jsonl" ]]; then
        print -P "%F{magenta}[PRD-PROTECT]%f ${$(wc -l < "${PRD_PROPOSED}/manifest.jsonl")// /} spec proposal(s) captured in ${PRD_PROPOSED} — review them; apply approved ones by hand, then run 'prd --accept-prd-changes'."
    fi
    restore_critical_files

    # Critical protection: If tasks.json was removed, is empty, or is invalid JSON, restore it
    local needs_restore=false
    if [[ ! -f "$TASKS_FILE" ]]; then
        print -P "%F{yellow}[WARN]%f $TASKS_FILE missing! Restoring..."
        needs_restore=true
    elif [[ ! -s "$TASKS_FILE" ]]; then
        print -P "%F{yellow}[WARN]%f $TASKS_FILE is empty! Restoring..."
        needs_restore=true
    elif ! jq empty "$TASKS_FILE" 2>/dev/null; then
        print -P "%F{yellow}[WARN]%f $TASKS_FILE is invalid JSON! Restoring..."
        needs_restore=true
    fi

    if [[ "$needs_restore" == "true" ]]; then
        restore_tasks_json
        git add "$TASKS_FILE"
    fi

    # Note: Status changes are expected and legitimate - that's how progress is tracked.
    # Protection against agent corruption is handled by restore_tasks_json after agent execution,
    # not by blocking status commits.

    # Unstage ALL active research directories (the supervisor may have several
    # items queued ahead); their research/PRP files belong to future commits.
    if [[ "$PARALLEL_RESEARCH" == "true" && ${#RESEARCH_DIRNAMES} -gt 0 ]]; then
        local _rdir
        for _rdir in "${(@v)RESEARCH_DIRNAMES}"; do
            print -P "%F{cyan}[GIT]%f Unstaging research directory: $_rdir"
            git reset HEAD -- "$_rdir" 2>/dev/null || true
        done
    fi

    # Only commit if there are staged changes
    if git diff --staged --quiet; then
        print -P "%F{yellow}[GIT]%f No staged changes to commit."
    else
        # Launch stagecoach in the background: the staged work is snapshotted
        # the instant it starts, so message generation can run while the pipeline
        # advances to the next item. Retries/fallback stay inside run_commit_with_retry.
        launch_commit_async
    fi
}

# --- 5. Main Workflow ---

# Bug Hunt Resume Mode - resume incomplete bug fix with existing tasks
# This runs BEFORE the if/elif to modify variables so main loop runs
if [[ "$ONLY_BUG_HUNT" == "true" && -n "$RESUME_BUGFIX_TASKS_FILE" ]]; then
    print -P "%F{cyan}[CONFIG]%f Running in %F{magenta}BUG FIX RESUME%f mode"

    # Set SESSION_DIR to the bugfix session so artifacts go to the right place
    if [[ -n "$RESUME_BUGFIX_SESSION" ]]; then
        SESSION_DIR="$RESUME_BUGFIX_SESSION"
        print -P "%F{cyan}[CONFIG]%f Bugfix session: %F{yellow}$(basename "$RESUME_BUGFIX_SESSION")%f"
    fi

    # Override TASKS_FILE to use the bug fix tasks
    TASKS_FILE="$RESUME_BUGFIX_TASKS_FILE"
    TASKS_CONTENT=$(cat "$TASKS_FILE")
    print -P "%F{cyan}[CONFIG]%f Tasks file: %F{yellow}$TASKS_FILE%f"

    # Clear ONLY_BUG_HUNT so main execution loop runs
    ONLY_BUG_HUNT=false
    SKIP_BUG_FINDING=true  # Don't run bug finding after - we're mid-fix
fi

# Bug Hunt Only Mode - skip to bug finding stage
if [[ "$ONLY_BUG_HUNT" == "true" ]]; then
    print -P "%F{cyan}[CONFIG]%f Running in %F{magenta}BUG HUNT ONLY%f mode"
    print -P "%F{cyan}[CONFIG]%f Bug finder agent: %F{yellow}$BUG_FINDER_AGENT%f"

    # Validate requirements
    if [[ ! -f "$PRD_FILE" ]]; then
        print -P "%F{red}[ERROR]%f $PRD_FILE not found. Need PRD to run bug discovery."
        exit 1
    fi
    if [[ ! -f "$TASKS_FILE" ]]; then
        print -P "%F{red}[ERROR]%f $TASKS_FILE not found. Need completed tasks to run bug discovery."
        exit 1
    fi
    # Skip to bug finding stage (handled at end of script)

elif [[ "$ONLY_VALIDATE" == "false" ]]; then

# Handle delta session: generate delta PRD first
if [[ "$CREATE_DELTA" == "true" && -n "$PREV_SESSION_DIR" ]]; then
    print -P "%F{magenta}[DELTA]%f Generating delta PRD from changes..."
    print -P "%F{cyan}[DELTA]%f Previous session: $(basename "$PREV_SESSION_DIR")"

    # Inject previous session context into the breakdown prompts
    DELTA_CONTEXT="
## PREVIOUS SESSION CONTEXT
Previous session directory: $PREV_SESSION_DIR
- Check $PREV_SESSION_DIR/architecture/ for existing research (PRIORITY over web searches)
- Check $PREV_SESSION_DIR/docs/ for implementation notes
- Reference completed work rather than re-researching
"

    # Run delta PRD generation
    agent_register delta "" "$BREAKDOWN_AGENT" "prd-delta-$(basename "$SESSION_DIR")" "" "" "$DELTA_PRD_GENERATION_PROMPT

$PREVIOUS_SESSION_CONTEXT_PROMPT"
    PRD_PANE_LABEL="delta prd $(basename "$SESSION_DIR")" PRD_PANE_SESSION="prd-delta-$(basename "$SESSION_DIR")" run_with_retry_stdin "$DELTA_PRD_GENERATION_PROMPT

$PREVIOUS_SESSION_CONTEXT_PROMPT" $BREAKDOWN_AGENT --session-id "prd-delta-$(basename "$SESSION_DIR")"

    # Retry if delta PRD wasn't created
    if [[ ! -f "$SESSION_DIR/delta_prd.md" ]]; then
        print -P "%F{yellow}[DELTA]%f delta_prd.md not found. Demanding agent write it..."
        PRD_PANE_LABEL="delta prd (retry)" PRD_PANE_SESSION="prd-delta-$(basename "$SESSION_DIR")" run_with_retry $BREAKDOWN_AGENT --session-id "prd-delta-$(basename "$SESSION_DIR")" -p "You did NOT write the delta PRD file. You MUST write it to $SESSION_DIR/delta_prd.md immediately. This file is REQUIRED before we can proceed." < /dev/null
    fi

    # Final validation - FAIL if delta PRD is still missing
    if [[ -f "$SESSION_DIR/delta_prd.md" ]]; then
        print -P "%F{green}[DELTA]%f Delta PRD generated: $SESSION_DIR/delta_prd.md"
        # Use delta PRD as input for task breakdown
        PRD_CONTENT=$(cat "$SESSION_DIR/delta_prd.md")
        # Rebuild the breakdown prompt so $PRD_CONTENT — now the delta PRD —
        # actually reaches the breakdown agent. Without this, the heredoc frozen
        # at definition time with the FULL PRD makes delta sessions decompose
        # the entire project instead of just the delta.
        build_task_breakdown_prompt
    else
        print -P "%F{red}[ERROR]%f Delta PRD generation FAILED. Required file missing: $SESSION_DIR/delta_prd.md"
        print -P "%F{red}[ERROR]%f Cannot proceed with delta session without delta PRD."
        exit 1
    fi
fi

# Mid-session re-breakdown: the breakdown agent re-creates the affected tasks in
# place - prompt choice 1 (PRD changed, session incomplete) or an explicit
# --rebreakdown. On success the process is replaced by a fresh run on the new
# tree (start position recomputed; snapshot refreshed only once it is
# committed). On rejection nothing is committed and the run stops.
if [[ "$INTEGRATE_CHANGES" == "true" || "$REBREAKDOWN" == "true" ]]; then
    if [[ ! -f "$TASKS_FILE" ]]; then
        print -P "%F{cyan}[REBREAKDOWN]%f no $TASKS_FILE in this session to re-break - running a normal breakdown instead."
    else
        if [[ "$REBREAKDOWN" == "true" ]]; then _rebreak_why=user; else _rebreak_why=integrate; fi
        rebreakdown_run "$_rebreak_why" || exit 1
    fi
fi

# HARD GUARD: never let an empty SESSION_DIR reach the breakdown/validation
# phases. If SESSION_DIR is empty, every "$SESSION_DIR/..." path collapses to a
# filesystem-root path ("/architecture", "/prd_snapshot.md", "/tasks.json") and
# the agent gets a --session-id built from "$(basename "")" (rejected as empty).
# This happens when PRD_FILE is missing so the session-resolution block above is
# skipped entirely. Fail loudly here instead of scribbling near the drive root.
# (Bugfix mode sets SESSION_DIR=PLAN_DIR; --bug-hunt/--validate without a session
# exit on their own PRD/tasks checks before reaching here.)
if [[ -z "$SESSION_DIR" ]]; then
    print -P "%F{red}[ERROR]%f No session directory resolved (SESSION_DIR is empty)."
    print -P "%F{cyan}[INFO]%f This usually means $PRD_FILE was not found in $(pwd)."
    print -P "%F{cyan}[INFO]%f Run from the project root containing $PRD_FILE, or set PRD_FILE."
    print -P "%F{cyan}[INFO]%f No PRD at all? If you have a standalone plan document, run with --plan <file>."
    exit 1
fi

# --- Adopt mode: seed a one-subtask baseline tasks.json and SKIP breakdown ---
# The codebase is declared already-implemented, so a real breakdown would be
# both phoney and a waste of tokens. We write a single completed subtask
# ("Adopt existing codebase") so is_session_complete is true (making this
# session the idempotent baseline future deltas diff against) and the impl loop
# is a no-op. Validation + bug hunt still run against the real codebase + PRD.
# Writing the file before the breakdown check below short-circuits it.
if [[ "$ADOPT_BASELINE" == "true" && ! -f "$TASKS_FILE" ]]; then
    print -P "%F{magenta}[ADOPT]%f Seeding baseline tasks.json (no breakdown) — codebase declared already-implemented..."
    cat > "$TASKS_FILE" <<'JSON'
{
  "backlog": [
    {
      "type": "Phase",
      "id": "P1",
      "title": "Adopted Baseline",
      "status": "Complete",
      "description": "Legacy codebase adopted as the already-implemented baseline matching the PRD. Seeded by --adopt-prd; subsequent PRD edits produce delta sessions.",
      "milestones": [
        {
          "type": "Milestone",
          "id": "P1.M1",
          "title": "Legacy Adoption",
          "status": "Complete",
          "tasks": [
            {
              "type": "Task",
              "id": "P1.M1.T1",
              "title": "Adopt existing codebase",
              "status": "Complete",
              "subtasks": [
                {
                  "type": "Subtask",
                  "id": "P1.M1.T1.S1",
                  "title": "Adopt existing codebase as implemented baseline",
                  "status": "Complete",
                  "story_points": 1,
                  "dependencies": [],
                  "context_scope": "Adopt mode: the existing implementation is declared the source of truth for the PRD. No implementation work is performed; validation and bug hunting drive from here."
                }
              ]
            }
          ]
        }
      ]
    }
  ]
}
JSON
    if ! jq empty "$TASKS_FILE" 2>/dev/null; then
        print -P "%F{red}[ERROR]%f Failed to write a valid baseline tasks.json to $TASKS_FILE."
        exit 1
    fi
    git add "$TASKS_FILE" "$SESSION_DIR" "$PRD_FILE" 2>/dev/null
    git commit -m "Adopt baseline: stub completed tasks.json (PRD already implemented)" &>/dev/null || true
    SKIP_EXECUTION_LOOP=true
    print -P "%F{green}[ADOPT]%f Baseline established. Proceeding to validation + bug hunt."
fi

# A. Task Breakdown (Only run if tasks.json is missing)
if [[ ! -f "$TASKS_FILE" ]]; then
    print -P "%F{magenta}[PHASE 0]%f Generating breakdown..."
    mkdir -p "$SESSION_DIR/architecture"
    # Default to xhigh for decomposition and research synthesis unless the
    # breakdown profile sets its own thinking level.
    agent_register breakdown "" "$BREAKDOWN_AGENT" "prd-breakdown-$(basename "$SESSION_DIR")" "" "" "$TASK_BREAKDOWN_PROMPT" --thinking "$PRD_BREAKDOWN_THINKING"
    PRD_PANE_LABEL="breakdown $(basename "$SESSION_DIR")" PRD_PANE_SESSION="prd-breakdown-$(basename "$SESSION_DIR")" run_with_retry_stdin "$TASK_BREAKDOWN_PROMPT" $BREAKDOWN_AGENT --thinking "$PRD_BREAKDOWN_THINKING" --session-id "prd-breakdown-$(basename "$SESSION_DIR")" --system-prompt "$TASK_BREAKDOWN_SYSTEM_PROMPT"

    # If file still doesn't exist, demand the agent write it
    if [[ ! -f "$TASKS_FILE" ]]; then
        print -P "%F{yellow}[PHASE 0]%f $TASKS_FILE not found. Demanding agent write it..."
        PRD_PANE_LABEL="breakdown (retry)" PRD_PANE_SESSION="prd-breakdown-$(basename "$SESSION_DIR")" run_with_retry_stdin "You did NOT write the tasks file. You MUST write the JSON breakdown to \`./$TASKS_FILE\` (CURRENT WORKING DIRECTORY) immediately. Do NOT search for tasks.json in other directories. Create a NEW file at exactly \`./$TASKS_FILE\`. Use your file writing tools NOW." $BREAKDOWN_AGENT --thinking "$PRD_BREAKDOWN_THINKING" --session-id "prd-breakdown-$(basename "$SESSION_DIR")" --system-prompt "$TASK_BREAKDOWN_SYSTEM_PROMPT"
    fi

    if [[ -f "$TASKS_FILE" ]]; then
        print -P "%F{green}[PHASE 0]%f Task breakdown complete."

        # Deterministic ID repair before anything consumes the file: models
        # sometimes number siblings as a continuation (T2's subtasks S4..S6
        # instead of S1..S3), which breaks every index-derived lookup below.
        # Renumber positionally and rewrite all references (id fields,
        # dependencies, prose) so the committed tree is canonical.
        canonicalize_task_ids "$TASKS_FILE" "$SESSION_DIR"

        # Schema gate: the file must satisfy the same rules tsk applies before
        # every item. A defect here used to surface only in the execution loop
        # as endless "Invalid task data" retries on a committed file. One
        # repair round with the validator's own words, then stop loudly.
        if ! tasks_schema_errors "$TASKS_FILE" >/dev/null; then
            rebreakdown_repair "prd-breakdown-$(basename "$SESSION_DIR")" "breakdown (repair)"
            canonicalize_task_ids "$TASKS_FILE" "$SESSION_DIR"
        fi
        if ! tasks_schema_errors "$TASKS_FILE" >/dev/null; then
            print -P "%F{red}[ERROR]%f $TASKS_FILE does not satisfy the task schema after the repair round:"
            tasks_schema_errors "$TASKS_FILE"
            print -P "%F{cyan}[INFO]%f Fix it (or delete it to break down again) and rerun."
            exit 1
        fi

        # Cleanup phase: organize .md files created during breakdown
        print -P "%F{blue}[CLEANUP]%f Organizing files after task breakdown..."
        run_with_retry $AGENT --no-session -p "$CLEANUP_PROMPT" < /dev/null || print -P "%F{yellow}[WARN]%f Cleanup failed, proceeding to commit..."

        # Commit the task breakdown
        print -P "%F{blue}[GIT]%f Committing task breakdown..."
        git add "$TASKS_FILE" "$SESSION_DIR" "$PRD_FILE" 2>/dev/null
        git commit -m "Add task breakdown and architecture research" &>/dev/null || true
    fi
fi

# Verify tasks file exists before looping
[[ ! -f "$TASKS_FILE" ]] && print -P "%F{red}[ERROR]%f $TASKS_FILE not found after breakdown. Agent failed to write file." && exit 1

# Print current scope configuration
print -P "%F{cyan}[CONFIG]%f Scope: %F{yellow}$SCOPE%f (Default: subtask)"
[[ $BREAKDOWN_AGENT != "$RESEARCH_AGENT" ]] && print -P "%F{cyan}[CONFIG]%f Breakdown agent: %F{yellow}$BREAKDOWN_AGENT%f"
[[ "$PRD_TMUX_PANES_ON" == "true" ]] && print -P "%F{cyan}[CONFIG]%f tmux agent panes: %F{yellow}on%f (window $PRD_TMUX_WIN, ${PRD_TMUX_SPLIT} split; disable with --no-tmux-panes)"
print -P "%F{cyan}[CONFIG]%f Research agent: %F{yellow}$RESEARCH_AGENT%f"
print -P "%F{cyan}[CONFIG]%f Implementation agent: %F{yellow}$IMPL_AGENT%f"
_impl_cmd=$(_agent_resolve "$IMPL_AGENT" --session-id startup -p x)
print -P "%F{cyan}[CONFIG]%f Implementation agent command: %F{yellow}${_impl_cmd//%/%%}%f"
if [[ "$PARALLEL_RESEARCH" == "true" ]]; then
    print -P "%F{cyan}[CONFIG]%f Parallel research: %F{green}enabled%f"
else
    print -P "%F{cyan}[CONFIG]%f Parallel research: %F{yellow}disabled%f"
fi
if [[ "$SUPERVISOR" == "true" ]] && ! supervisor_enabled; then
    print -P "%F{yellow}[WARN]%f SUPERVISOR_AGENT '$SUPERVISOR_AGENT' is not a known agent wrapper — failure supervisor disabled for this run."
fi
if supervisor_enabled; then
    print -P "%F{cyan}[CONFIG]%f Failure supervisor: %F{yellow}$SUPERVISOR_AGENT%f (woken on failure; up to $SUPERVISOR_MAX_ROUNDS interventions per item; disable: --no-supervisor)"
else
    print -P "%F{cyan}[CONFIG]%f Failure supervisor: %F{yellow}off%f"
fi
if [[ "$HANG_MONITOR" == "true" ]]; then
    print -P "%F{cyan}[CONFIG]%f Hang monitor: %F{green}on%f (check every ${HANG_CHECK_INTERVAL}s; implementation hard limit ${IMPL_TIMEOUT}s; disable: --no-hang-monitor)"
else
    print -P "%F{cyan}[CONFIG]%f Hang monitor: %F{yellow}off%f (implementation watchdog ${IMPL_TIMEOUT}s)"
fi
if [[ "$MATTERMOST_WEBHOOK_URL" =~ '^https?://' ]]; then
    print -P "%F{cyan}[CONFIG]%f Escalations: %F{green}Mattermost ping%f + ESCALATION.md in the item's dir"
else
    print -P "%F{cyan}[CONFIG]%f Escalations: ESCALATION.md only (MATTERMOST_WEBHOOK_URL not set)"
fi
if [[ "$SUPERVISOR_ESCALATE_CHAT" == "true" ]]; then
    print -P "%F{cyan}[CONFIG]%f Escalation chat: %F{green}on%f (interactive pi on the supervisor's own session, one tmux window per escalation; disable: --no-escalate-chat)"
    if [[ -n "$SUPERVISOR_ESCALATE_ENV_FILE" ]]; then
        print -P "%F{cyan}[CONFIG]%f Escalation chat env prep: %F{yellow}$SUPERVISOR_ESCALATE_ENV_FILE%f (sourced only when the window's inherited env lacks an MCP \${VAR})"
    else
        print -P "%F{cyan}[CONFIG]%f Escalation chat env prep: %F{yellow}off%f (SUPERVISOR_ESCALATE_ENV_FILE disabled — env assumed prepped)"
    fi
fi
[[ "$SKIP_BUG_FINDING" == "true" ]] && print -P "%F{cyan}[CONFIG]%f Bug finding: %F{yellow}skipped%f" || print -P "%F{cyan}[CONFIG]%f Bug finder agent: %F{yellow}$BUG_FINDER_AGENT%f"
if [[ "$FOCUS_ONLY" == "true" ]]; then
    print -P "%F{cyan}[CONFIG]%f Prefix closure: %F{yellow}SKIPPED (--focus-only)%f — jumping to start, prior non-terminal items left as-is"
    print -P "%F{cyan}[CONFIG]%f Starting positions: Phase=$START_PHASE"
    [[ $SCOPE != "phase" ]] && print -P "%F{cyan}[CONFIG]%f Starting positions: Milestone=$START_MS"
    [[ $SCOPE == "task" || $SCOPE == "subtask" ]] && print -P "%F{cyan}[CONFIG]%f Starting positions: Task=$START_TASK"
    [[ $SCOPE == "subtask" ]] && print -P "%F{cyan}[CONFIG]%f Starting positions: Subtask=$START_SUBTASK"
else
    print -P "%F{cyan}[CONFIG]%f Prefix closure: %F{green}enabled%f (no-gaps invariant) — walking from P1 to close any non-terminal items before advancing"
fi

# Validate tasks file before proceeding
if [[ ! -f "$TASKS_FILE" ]]; then
    print -P "%F{red}[ERROR]%f Tasks file not found: $TASKS_FILE"
    exit 1
fi

# Validate SESSION_DIR is set to prevent root directory writes
if [[ -z "$SESSION_DIR" ]]; then
    print -P "%F{red}[ERROR]%f SESSION_DIR is not set. PRD file or Session directory missing?"
    exit 1
fi

# Validate tasks.json - attempt recovery if corrupted
if [[ ! -f "$TASKS_FILE" ]] || [[ ! -s "$TASKS_FILE" ]] || ! jq empty "$TASKS_FILE" 2>/dev/null; then
    print -P "%F{yellow}[WARN]%f Tasks file missing, empty, or corrupted. Attempting recovery..."
    print -P "%F{yellow}[DEBUG]%f Current state: $(head -c 100 "$TASKS_FILE" 2>/dev/null || echo 'FILE MISSING')"
    restore_tasks_json
    # Verify recovery worked
    if ! jq empty "$TASKS_FILE" 2>/dev/null; then
        print -P "%F{red}[ERROR]%f Tasks file recovery failed: $TASKS_FILE"
        print -P "%F{yellow}[DEBUG]%f After recovery: $(head -c 100 "$TASKS_FILE" 2>/dev/null || echo 'STILL MISSING')"
        exit 1
    fi
    print -P "%F{green}[OK]%f Tasks file recovered successfully"
fi

# Deterministic ID canonicalization on EVERY load of the task tree (see
# canonicalize_task_ids): positional numbering + reference rewrites, so a
# mid-flight file with drifted numbering can never reach the index-derived
# lookups in the execution loops. No-op (and no write) when already canonical.
canonicalize_task_ids "$TASKS_FILE" "$SESSION_DIR"

total_phases=$(jq '.backlog | length // 0' "$TASKS_FILE" 2>/dev/null)
if [[ -z "$total_phases" || "$total_phases" == "null" ]]; then
    total_phases=0
fi

if [[ "$total_phases" -eq 0 ]]; then
    print -P "%F{yellow}[WARN]%f No phases found in tasks file. Nothing to execute."
    print -P "%F{cyan}[DEBUG]%f TASKS_FILE=$TASKS_FILE"
    print -P "%F{cyan}[DEBUG]%f Content: $(cat "$TASKS_FILE" 2>/dev/null | head -c 200)"
    exit 0
fi

# --- Dry Reconcile: list non-terminal items a run would close, then exit ---
# Honors the no-gaps invariant: every item below is something a normal run
# (which now walks from the start, closing the prefix first) would drive to
# Complete/Failed. Use this to audit a half-finished tree before committing a
# run to backfilling it. Document order == closure order.
if [[ "$DRY_RECONCILE" == "true" ]]; then
    print -P "%B%F{cyan}[RECONCILE]%f%b Non-terminal items (document order = closure order):"
    print -P ""
    jq -r '
      def walk:
        (.status // empty) as $st |
        (select($st == "Planned" or $st == "Researching" or $st == "Ready" or $st == "Implementing")
         | "\($st)\t\(.id // "")\t\(.title // "")"),
        ((.milestones // [])[] | walk),
        ((.tasks // [])[] | walk),
        ((.subtasks // [])[] | walk);
      (.backlog // [])[] | walk
    ' "$TASKS_FILE" 2>/dev/null | awk -F'\t' 'NF>=2 { printf "  %-13s %-20s %s\n", $1, $2, $3 }'
    print -P ""
    print -P "%F{cyan}[RECONCILE]%f (Implementing/Ready/Researching behind the cursor are the gaps; Planned is normal not-yet-started work.)"
    exit 0
fi

# Before any item dispatch can persist status or stage unrelated local changes,
# require the operator to review work left behind by an interrupted commit.
_check_uncommitted_completions || exit 1

# Outer loop: Always iterate through phases
if [[ "$SKIP_EXECUTION_LOOP" == "true" ]]; then
    print -P "%F{cyan}[SESSION]%f Skipping implementation loop (baseline/validation path)."
else
for (( phase_idx=0; phase_idx<$total_phases; phase_idx++ )); do
    # Get actual phase ID from JSON (e.g., "P5" -> 5), not array index
    PHASE_ID=$(jq -r ".backlog[$phase_idx].id // empty" "$TASKS_FILE")
    if [[ $PHASE_ID =~ P([0-9]+) ]]; then
        PHASE_NUM=${match[1]}
    else
        PHASE_NUM=$((phase_idx+1))  # Fallback to index-based
    fi

    # --focus-only: skip phases before the start point (legacy jump-ahead). By
    # default the no-gaps invariant walks from the start so the prefix is closed.
    [[ "$FOCUS_ONLY" == "true" && $PHASE_NUM -lt $START_PHASE ]] && continue

    # For phase scope, process and continue
    if [[ $SCOPE == "phase" ]]; then
        ID=$(generate_id $PHASE_NUM 1 1 1)
        DIRNAME="$SESSION_DIR/$(generate_dirname $PHASE_NUM 1 1 1)"
        run_item_and_check "$ID" "$DIRNAME" $PHASE_NUM 1 1 1
        continue
    fi

    # Second loop: Milestones (for milestone, task, subtask scope)
    total_ms=$(jq ".backlog[$phase_idx].milestones | length" "$TASKS_FILE")

    for (( ms_idx=0; ms_idx<$total_ms; ms_idx++ )); do
        # Get actual milestone ID from JSON (e.g., "P5.M1" -> 1)
        MS_ID=$(jq -r ".backlog[$phase_idx].milestones[$ms_idx].id // empty" "$TASKS_FILE")
        if [[ $MS_ID =~ M([0-9]+) ]]; then
            MS_NUM=${match[1]}
        else
            MS_NUM=$((ms_idx+1))  # Fallback to index-based
        fi

        # --focus-only: skip milestones before the start point. Default: walk all.
        if [[ "$FOCUS_ONLY" == "true" && $PHASE_NUM -eq $START_PHASE && $MS_NUM -lt $START_MS ]]; then
            continue
        fi

        # For milestone scope, process and continue
        if [[ $SCOPE == "milestone" ]]; then
            ID=$(generate_id $PHASE_NUM $MS_NUM 1 1)
            DIRNAME="$SESSION_DIR/$(generate_dirname $PHASE_NUM $MS_NUM 1 1)"
            run_item_and_check "$ID" "$DIRNAME" $PHASE_NUM $MS_NUM 1 1
            continue
        fi

        # Third loop: Tasks (for task, subtask scope)
        total_tasks=$(jq ".backlog[$phase_idx].milestones[$ms_idx].tasks | length" "$TASKS_FILE")
        [[ $total_tasks == "null" || $total_tasks == "0" ]] && continue

        for (( task_idx=0; task_idx<$total_tasks; task_idx++ )); do
            # Get actual task ID from JSON (e.g., "P5.M1.T1" -> 1)
            TASK_ID=$(jq -r ".backlog[$phase_idx].milestones[$ms_idx].tasks[$task_idx].id // empty" "$TASKS_FILE")
            if [[ $TASK_ID =~ T([0-9]+) ]]; then
                TASK_NUM=${match[1]}
            else
                TASK_NUM=$((task_idx+1))  # Fallback to index-based
            fi

            # --focus-only: skip tasks before the start point. Default: walk all.
            if [[ "$FOCUS_ONLY" == "true" && $PHASE_NUM -eq $START_PHASE && $MS_NUM -eq $START_MS && $TASK_NUM -lt $START_TASK ]]; then
                continue
            fi

            # For task scope, process and continue
            if [[ $SCOPE == "task" ]]; then
                ID=$(generate_id $PHASE_NUM $MS_NUM $TASK_NUM 1)
                DIRNAME="$SESSION_DIR/$(generate_dirname $PHASE_NUM $MS_NUM $TASK_NUM 1)"
                run_item_and_check "$ID" "$DIRNAME" $PHASE_NUM $MS_NUM $TASK_NUM 1
                continue
            fi

            # Fourth loop: Subtasks (for subtask scope only)
            total_subtasks=$(jq ".backlog[$phase_idx].milestones[$ms_idx].tasks[$task_idx].subtasks | length" "$TASKS_FILE")
            [[ $total_subtasks == "null" || $total_subtasks == "0" ]] && continue

            for (( subtask_idx=0; subtask_idx<$total_subtasks; subtask_idx++ )); do
                # Get actual subtask ID from JSON (e.g., "P5.M1.T1.S1" -> 1)
                SUBTASK_ID=$(jq -r ".backlog[$phase_idx].milestones[$ms_idx].tasks[$task_idx].subtasks[$subtask_idx].id // empty" "$TASKS_FILE")
                if [[ $SUBTASK_ID =~ S([0-9]+) ]]; then
                    SUBTASK_NUM=${match[1]}
                else
                    SUBTASK_NUM=$((subtask_idx+1))  # Fallback to index-based
                fi

                # --focus-only: skip subtasks before the start point. Default: walk all.
                if [[ "$FOCUS_ONLY" == "true" && $PHASE_NUM -eq $START_PHASE && $MS_NUM -eq $START_MS && $TASK_NUM -eq $START_TASK && $SUBTASK_NUM -lt $START_SUBTASK ]]; then
                    continue
                fi

ID=$(generate_id $PHASE_NUM $MS_NUM $TASK_NUM $SUBTASK_NUM)
                DIRNAME="$SESSION_DIR/$(generate_dirname $PHASE_NUM $MS_NUM $TASK_NUM $SUBTASK_NUM)"
                run_item_and_check "$ID" "$DIRNAME" $PHASE_NUM $MS_NUM $TASK_NUM $SUBTASK_NUM
            done
        done
    done
done
fi  # end SKIP_EXECUTION_LOOP guard

# HALT gate: if any item ended in Failed, implementation is incomplete and
# validation must NOT run on top of known failures (it would only re-report
# them, then the old cleanup/commit path marched on as if nothing was wrong).
# Per-task retry is the TS rewrite's job; the shell pipeline's contract is to
# STOP the whole run here so the failure can be diagnosed and the item re-run.
# This closes the gap the ISSUE_STREAK mid-loop halt can't: a single Failed task
# whose downstream dependents merely defer/block (streak stays under MAX) used
# to fall through to validation. Only applies when we actually ran the loop.
if [[ "$SKIP_EXECUTION_LOOP" != "true" ]]; then
    _failed_count=$(jq '[.. | objects | select(.status? == "Failed")] | length' "$TASKS_FILE" 2>/dev/null)
    if [[ "${_failed_count:-0}" -gt 0 ]]; then
        print -P ""
        print -P "%F{red}%B[HALT]%b%f %BImplementation incomplete: $_failed_count item(s) in Failed status.%b"
        print -P "%F{red}[HALT]%f Validation will not run on top of known failures."
        print -P "%F{red}[HALT]%f Failed items:"
        jq -r '[.. | objects | select(.status? == "Failed")] | .[] | "  - \(.id // "?")  \(.title // "")"' "$TASKS_FILE" 2>/dev/null | head -20
        # Items with an OPEN escalation were escalated by THIS run. They do not
        # block the next one: starting the pipeline again hands each of them back.
        _halt_held=()
        for _halt_id in $(jq -r '[.. | objects | select(.status? == "Failed")] | .[] | .id // empty' "$TASKS_FILE" 2>/dev/null); do
            _prd_escalation_open "$SESSION_DIR/${_halt_id//./}" && _halt_held+=("$_halt_id")
        done
        if (( ${#_halt_held} )); then
            print -P "%F{red}[HALT]%f Escalated in this run (not re-run within it): ${(j:, :)_halt_held}."
            print -P "%F{red}[HALT]%f   Fix the cause, write <item>/supervisor/HUMAN_NOTES.md if the retry needs guidance, then just run prd again:"
            print -P "%F{red}[HALT]%f   prd   (the restart hands each one back: one intentional retry with the escalation and your notes attached)"
        fi
        print -P "%F{cyan}[HALT]%f Fix the root cause, then retry a failed item with:  prd task next-failed --retry && prd"
        [[ -n "$RESEARCH_PID" ]] && kill -TERM "$RESEARCH_PID" 2>/dev/null
        print -P "%F{blue}[GIT]%f Persisting current state before halt..."
        smart_commit
        exit 1
    fi
fi

# GAP gate: a FULL walk that still leaves work items non-terminal means they
# were deferred (rc=3 — a producer was not Complete when the cursor passed) and
# the single document-order pass never came back for them. Nothing is Failed,
# so the gate above stays quiet, and the run used to roll into validation and
# bug-hunt on top of a mostly unimplemented tree. Halt and name what is stuck;
# a re-run picks the items up now that their producers have landed.
if [[ "$SKIP_EXECUTION_LOOP" != "true" && "$FOCUS_ONLY" != "true" ]]; then
    _gap_list=$(jq -r '
      def leaf: ((.subtasks? // []) | length) == 0 and ((.tasks? // []) | length) == 0 and ((.milestones? // []) | length) == 0;
      .. | objects | select(.id? and leaf)
      | select(.status? == "Planned" or .status? == "Researching" or .status? == "Ready" or .status? == "Implementing")
      | "  - \(.id)  \(.status)  \(.title // "")"' "$TASKS_FILE" 2>/dev/null | head -30)
    if [[ -n "$_gap_list" ]]; then
        print -P ""
        print -P "%F{red}%B[HALT]%b%f %BImplementation incomplete: work items remain unimplemented after the full walk.%b"
        print -P "%F{red}[HALT]%f They were deferred because a dependency was not Complete when the cursor passed them,"
        print -P "%F{red}[HALT]%f and the single document-order pass never returned. Validation will not run on top of the gap."
        print -P "%F{red}[HALT]%f Stuck items (first 30):"
        print -r -- "$_gap_list"
        print -P "%F{cyan}[HALT]%f Re-run to implement them now that their producers have landed, or fix the dependency order in: $TASKS_FILE"
        [[ -n "$RESEARCH_PID" ]] && kill -TERM "$RESEARCH_PID" 2>/dev/null
        print -P "%F{blue}[GIT]%f Persisting current state before halt..."
        smart_commit
        exit 1
    fi
fi

else
    # Validation Only Mode
    print -P "%F{cyan}[CONFIG]%f Running in %F{magenta}VALIDATION ONLY%f mode"
    if [[ ! -f "$TASKS_FILE" ]]; then
        print -P "%F{red}[ERROR]%f $TASKS_FILE not found. Cannot validate without tasks."
        exit 1
    fi
fi

# Final Validation Step (skip if bug-hunt only mode)
if [[ "$ONLY_BUG_HUNT" != "true" ]]; then
# Final check gate BEFORE the expensive validation: every check deferred from
# the per-item gate (stage "final", or CHECK_DEFER) runs now against the
# integrated revision. A required check that fails or never ran blocks the
# release (exit 1) — validation must not run on top of a known-broken tree.
# Checkpoint first (see _prd_val_ckpt_save): unchanged code since a saved
# validation means the gate passed and the agent already reported on exactly
# this tree - reuse it instead of paying for both again.
VAL_CKPT_STATUS=""
VAL_FP=$(_prd_code_fingerprint 2>/dev/null)
if [[ "$REVALIDATE" != "true" ]] && VAL_CKPT_STATUS=$(_prd_val_ckpt_status "$VAL_FP"); then
    print -P "\n%F{magenta}[VALIDATION]%f %F{green}Reusing the validation checkpoint%f (status: $VAL_CKPT_STATUS, saved $(jq -r '.saved_at // "?"' "$(_prd_val_ckpt_dir)/checkpoint.json" 2>/dev/null); code unchanged since)"
    print -P "%F{magenta}[VALIDATION]%f   $(_prd_val_ckpt_dir)"
    print -P "%F{magenta}[VALIDATION]%f Final gate and validation agent skipped. Force a fresh validation with --revalidate."
    _val_ck_fp=$(jq -r '.fingerprint // ""' "$(_prd_val_ckpt_dir)/checkpoint.json" 2>/dev/null)
    if [[ "$VAL_CKPT_STATUS" == fixing && "$_val_ck_fp" != "$VAL_FP" ]]; then
        print -P "%F{yellow}[VALIDATION]%f The code changed since validation - the interrupted fixer's partial work. The fixer resumes on top of it."
    fi
    # validated/fixing: the fixer is still owed and resumes its own session,
    # named after the VALIDATED tree.
    if [[ "$VAL_CKPT_STATUS" == (validated|fixing) ]]; then
        [[ -n "$_val_ck_fp" ]] && VAL_FP=$_val_ck_fp
        _prd_val_ckpt_restore
    fi
else
    VAL_CKPT_STATUS=""
    prd_checks_final_gate_or_halt pre-validation commit
    # The gate may format/commit: fingerprint the tree validation actually sees.
    VAL_FP=$(_prd_code_fingerprint 2>/dev/null)
    VALIDATION_SESSION_ID="prd-validate-${SESSION_DIR:t}-${${VAL_FP:-nofp}[1,12]}"
    mkdir -p -- "$(_prd_val_ckpt_dir)" 2>/dev/null
    [[ -f "$(_prd_val_ckpt_dir)/.gitignore" ]] || print -r -- '*.log' > "$(_prd_val_ckpt_dir)/.gitignore"
    VAL_AGENT_LOG="$(_prd_val_ckpt_dir)/validation-agent-$(date +%Y%m%d-%H%M%S).log"
    print -P "\n%F{magenta}[VALIDATION]%f Starting final validation (session %F{yellow}$VALIDATION_SESSION_ID%f, log $VAL_AGENT_LOG)..."
    # Named session + kept stdout: the agent's work survives whatever happens
    # next, and a missing report can be asked for from the SAME session below.
    validation_rc=0
    CAPTURE_STDOUT_APPEND=1 CAPTURE_STDOUT="$VAL_AGENT_LOG" PRD_PANE_LABEL="validation" PRD_PANE_SESSION="$VALIDATION_SESSION_ID" PI_AGENT_TIMEOUT=$VALIDATION_TIMEOUT run_with_retry_stdin "$VALIDATION_PROMPT" $VALIDATION_AGENT --session-id "$VALIDATION_SESSION_ID" || validation_rc=$?
    # No report = the findings exist only in the agent's context. Ask that same
    # session to write them (bounded; same lesson as the bug-hunt nudge loop).
    val_nudge=0
    while [[ ! -f "validation_report.md" && $validation_rc -ne 130 && "$SHUTDOWN_REQUESTED" != "true" && $val_nudge -lt ${VALIDATION_NUDGE_MAX:-3} ]]; do
        (( val_nudge++ ))
        print -P "%F{yellow}[VALIDATION]%f No ./validation_report.md was written. Asking the same session to write it (attempt $val_nudge/${VALIDATION_NUDGE_MAX:-3})..."
        VAL_NUDGE_PROMPT="You finished validating but did NOT write ./validation_report.md (and ./validation_result.json), so the pipeline cannot read your findings. Do NOT re-run the validation. From what you already found in this session, write NOW, in the current directory:
1. ./validation_report.md - every issue you found (or an explicit statement that there are none), with evidence.
2. ./validation_result.json - {\"hasIssues\": <true|false>, \"issueCount\": <exact number of issues in the report>}.
Write both files, then stop."
        CAPTURE_STDOUT_APPEND=1 CAPTURE_STDOUT="$VAL_AGENT_LOG" PRD_PANE_LABEL="validation (nudge $val_nudge)" PRD_PANE_SESSION="$VALIDATION_SESSION_ID" PI_AGENT_TIMEOUT=${VALIDATION_NUDGE_TIMEOUT:-1800} run_with_retry_stdin "$VAL_NUDGE_PROMPT" $VALIDATION_AGENT --session-id "$VALIDATION_SESSION_ID" || true
    done
    if [[ -f "validation_report.md" ]]; then
        # Checkpoint IMMEDIATELY - before the fixer, cleanup or bug hunt can fail.
        VAL_CKPT_STATUS=validated
        if [[ "$(jq -r '.hasIssues | if . == null then "missing" else tostring end' validation_result.json 2>/dev/null)" == "false" \
              && "$(jq -r '.issueCount // -1' validation_result.json 2>/dev/null)" == "0" ]]; then
            VAL_CKPT_STATUS=clean
        fi
        _prd_val_ckpt_save "$VAL_CKPT_STATUS" "$VAL_FP" "validation exit $validation_rc" \
            && print -P "%F{cyan}[VALIDATION]%f Checkpoint saved ($VAL_CKPT_STATUS): $(_prd_val_ckpt_dir) - a re-run on this code will not validate again."
    fi
    if [[ $validation_rc -ne 0 ]]; then
        print -P "%F{red}[ERROR]%f Validation did not finish (exit $validation_rc). Aborting before cleanup/commit/bug-hunt."
        [[ -f "validation_report.md" ]] && print -P "%F{cyan}[VALIDATION]%f Its report is checkpointed; the next run reuses it."
        print -P "%F{cyan}[VALIDATION]%f Re-running resumes session $VALIDATION_SESSION_ID while the code is unchanged. Output: $VAL_AGENT_LOG"
        exit $validation_rc
    fi
    if [[ ! -f "validation_report.md" ]]; then
        print -P "%F{red}[ERROR]%f Validation finished but wrote no ./validation_report.md, even after ${VALIDATION_NUDGE_MAX:-3} request(s). Not continuing as if it were clean."
        print -P "%F{cyan}[VALIDATION]%f Its output is kept: $VAL_AGENT_LOG"
        print -P "%F{cyan}[VALIDATION]%f Re-running resumes session $VALIDATION_SESSION_ID while the code is unchanged."
        exit 1
    fi
fi
print -P "\n%F{magenta}[VALIDATION]%f Validation complete. Check validation_report.md."

if [[ -f "validation_report.md" && "$VAL_CKPT_STATUS" != "fixed" ]]; then
    print -P "\n%F{magenta}[ANALYSIS]%f Analyzing validation report..."

    REPORT_CONTENT=$(cat validation_report.md)

    # Decide whether the fixer runs DETERMINISTICALLY, from the structured
    # verdict the validation agent wrote to validation_result.json.
    #
    # Design intent: validation issues are ALWAYS fixed inline, right here, by
    # the fixer agent -- that is the entire reason the fixer exists. It is never
    # silently skipped when issues exist.
    #
    # This replaces an earlier CLEAN/DIRTY LLM-classifier gate that proved
    # lossy: a cheap no-tools model keyed off "passing status" in a report that
    # actually listed minor issues and returned CLEAN, so the fixer never ran
    # and the findings evaporated. Same lesson the bug-hunt stage already
    # learned (see resolve_bug_verdict): the agent's own structured verdict is
    # the contract, and a missing/malformed verdict is NEVER treated as "clean"
    # -- it defaults to "run the fixer". Absence of a clean signal can never
    # suppress a fix.
    #
    # Safe default: if validation_result.json is absent or unparseable, RUN the
    # fixer. The ONLY path that skips the fixer is an explicit, well-formed
    # verdict declaring no issues (hasIssues==false AND issueCount==0).
    RUN_FIXER="true"
    VAL_HAS_ISSUES="missing"
    VAL_ISSUE_COUNT="-1"
    if [[ -f "validation_result.json" ]]; then
        # `false // "missing"` would yield "missing" (jq's // treats false as empty):
        # the clean verdict must survive as the string "false".
        VAL_HAS_ISSUES=$(jq -r '.hasIssues | if . == null then "missing" else tostring end' "validation_result.json" 2>/dev/null)
        VAL_ISSUE_COUNT=$(jq -r '.issueCount // -1' "validation_result.json" 2>/dev/null)
        if [[ "$VAL_HAS_ISSUES" == "false" && "$VAL_ISSUE_COUNT" == "0" ]]; then
            # Explicit, self-consistent clean verdict: nothing to fix.
            RUN_FIXER="false"
            print -P "%F{cyan}[STATUS]%f Validation verdict: CLEAN (hasIssues=false, issueCount=0). No fixer needed."
        else
            print -P "%F{cyan}[STATUS]%f Validation verdict: ISSUES (hasIssues=$VAL_HAS_ISSUES, issueCount=$VAL_ISSUE_COUNT). Fixer will run."
        fi
    else
        print -P "%F{yellow}[STATUS]%f No validation_result.json verdict found. Defaulting to RUN fixer (never silently skip)."
    fi

    if [[ "$RUN_FIXER" == "true" ]]; then
        print -P "\n%F{red}[FIX]%f Issues found. Starting Fixer Agent..."
        FIX_PROMPT="The validation report found issues. Please fix them.

        VALIDATION REPORT:
        $REPORT_CONTENT

        INSTRUCTIONS:
        1. Analyze the issues listed in the report.
        2. Fix the code to resolve these issues.
        3. Verify your fixes.

        FORBIDDEN: Only edit source files to fix the reported issues. NEVER delete or move PRD.md, any PRP.md, anything under plan/, tasks.json, prd_snapshot.md, or TEST_RESULTS.md - these are pipeline state owned by humans / the orchestrator. The same rule covers every PRD companion doc (SUBSTANCE read-only, human-owned, hashed by the pipeline). EXCEPTION, and it is ENCOURAGED: a formatting-only pass of the project's formatters / quality-gate tools (prettier, markdownlint --fix, editorconfig, the pre-commit hook) over the PRD docs changes no substance and is always OK - run it when a check asks; never fight or route around a format:
$PRD_PROTECTED_PROMPT_TXT

        SHELL SAFETY (hard rule): never wait on a process with pgrep/pidof using a pattern that appears in your own command line - your bash -c wrapper matches itself and the wait never exits (a real run lost ~50 minutes to exactly this). To poll for a process, use the bracket trick (pgrep -f '[v]alidate\.sh') or poll the artifact it produces (log tail, done-flag file), and wrap the poll in \`timeout 300 <cmd>\` so it cannot hang the run."

        # Give the fixer its own generous watchdog budget (FIX_TIMEOUT, default
        # 4h) — same override pattern validation uses. The default PI_AGENT_TIMEOUT
        # (1h) is far too short for a phase that re-runs full test suites.
        # Named session (one per validated tree) + kept log: a fixer that dies
        # mid-way is resumed with its context by the next run, which reuses the
        # validation checkpoint instead of validating again.
        FIX_SESSION_ID="prd-fix-${SESSION_DIR:t}-${${VAL_FP:-nofp}[1,12]}"
        FIX_AGENT_LOG="$(_prd_val_ckpt_dir)/fixer-agent-$(date +%Y%m%d-%H%M%S).log"
        mkdir -p -- "$(_prd_val_ckpt_dir)" 2>/dev/null
        print -P "%F{red}[FIX]%f Fixer session %F{yellow}$FIX_SESSION_ID%f, log $FIX_AGENT_LOG"
        _prd_val_ckpt_save fixing "$VAL_FP" "fixer session $FIX_SESSION_ID started"
        fix_rc=0
        CAPTURE_STDOUT_APPEND=1 CAPTURE_STDOUT="$FIX_AGENT_LOG" PRD_PANE_LABEL="fixer" PRD_PANE_SESSION="$FIX_SESSION_ID" PI_AGENT_TIMEOUT=$FIX_TIMEOUT run_with_retry_stdin "$FIX_PROMPT" $IMPL_AGENT --session-id "$FIX_SESSION_ID" || fix_rc=$?
        if (( fix_rc == 0 )); then
            print -P "%F{green}[FIX]%f Fixes applied."
            # The fixer changed code after the gate ran: the deferred checks must
            # see the REAL final revision. A blocked gate keeps the validation
            # artifacts in the working tree, commits nothing and stops the run.
            prd_checks_final_gate post-fix; _pf_rc=$?
            if (( _pf_rc != 0 )); then
                [[ -n "$SESSION_DIR" && -d "$SESSION_DIR" ]] && cp -f ./validation_report.md ./validation_result.json ./validate.sh "$SESSION_DIR/" 2>/dev/null
                print -P "%F{red}[HALT]%f Final check gate blocked the release after the fixer (see above). Validation artifacts are KEPT in the working tree; nothing was committed."
                (( _pf_rc == 130 )) && exit 130
                exit 1
            fi
            # Fixed and gated: a re-run on this tree skips validation AND fixer.
            _prd_val_ckpt_save fixed "$(_prd_code_fingerprint 2>/dev/null)" "fixer session $FIX_SESSION_ID" \
                && print -P "%F{cyan}[FIX]%f Checkpoint updated (fixed): a re-run on this code goes straight to the bug hunt."
        elif (( fix_rc == 124 )); then
            print -P "%F{red}[FIX]%f Fixer agent exceeded the watchdog budget (exit 124). Fixes are INCOMPLETE — the validation report is preserved (see [CLEANUP]); re-run or finish the fixes manually."
            FIX_INCOMPLETE=1
        else
            print -P "%F{red}[FIX]%f Fixer agent failed (exit $fix_rc). Fixes are INCOMPLETE — the validation report is preserved (see [CLEANUP]); finish the fixes manually."
            FIX_INCOMPLETE=1
        fi
        if [[ "${FIX_INCOMPLETE:-0}" == "1" && -f "$(_prd_val_ckpt_dir)/checkpoint.json" ]]; then
            print -P "%F{cyan}[FIX]%f The validation checkpoint is kept: fix the agent config and re-run - only the fixer runs again (session $FIX_SESSION_ID), not validation."
        fi
    fi
fi

# Cleanup: move validation artifacts out of the working tree WITHOUT destroying
# them. The validation report is the only record of what was wrong and what the
# fixer was asked to repair. A past bug watchdog-killed the fixer mid-fix, then
# this step `rm`'d the only copy — the critical findings were gone for good.
# Always preserve both files into the session directory first; only then remove
# them from the cwd, and only when the fix actually completed.
PRESERVED_REPORT=""
if [[ -n "$SESSION_DIR" ]] && [[ -d "$SESSION_DIR" ]]; then
    [[ -f "./validation_report.md" ]] && cp -f "./validation_report.md" "$SESSION_DIR/validation_report.md" && PRESERVED_REPORT="$SESSION_DIR/validation_report.md"
    [[ -f "./validation_result.json" ]] && cp -f "./validation_result.json" "$SESSION_DIR/validation_result.json"
    [[ -f "./validate.sh" ]] && cp -f "./validate.sh" "$SESSION_DIR/validate.sh"
fi

if [[ "${FIX_INCOMPLETE:-0}" == "1" ]]; then
    # Fixer didn't finish: keep the artifacts in the cwd too (immediately
    # visible) and skip the auto-commit so incomplete work isn't stamped as done.
    if [[ -n "$PRESERVED_REPORT" ]]; then
        print -P "%F{yellow}[CLEANUP]%f Fix incomplete — validation_report.md KEPT in cwd and also preserved at: $PRESERVED_REPORT"
    else
        print -P "%F{yellow}[CLEANUP]%f Fix incomplete — validation_report.md left in cwd (no session dir to preserve into)."
    fi
else
    print -P "%F{blue}[CLEANUP]%f Removing validation artifacts from working tree (preserved in session dir)..."
    # Ask agent to delete the files (in case they were created elsewhere).
    # Nothing in the cwd (a reused clean/fixed checkpoint) = nothing to ask.
    [[ -f ./validate.sh || -f ./validation_report.md || -f ./validation_result.json ]] && \
    run_with_retry $AGENT --no-session -p "Delete the validation artifacts: remove ./validate.sh, ./validation_report.md, and ./validation_result.json from the current directory. These are temporary files that should not be committed." < /dev/null
    # Manual deletion as backup (in case agent didn't delete them)
    rm -f "./validate.sh" "./validation_report.md" "./validation_result.json" 2>/dev/null
    [[ -n "$PRESERVED_REPORT" ]] && print -P "%F{cyan}[CLEANUP]%f Validation report preserved at: $PRESERVED_REPORT"
fi

# NOTE: We deliberately do NOT auto-mark any task Complete here.
# Previously this block ran `tsk next` (which returns the FIRST actionable
# item, not the last) and blindly marked it Complete — without verifying it was
# implemented. When the execution loop was interrupted, incomplete, or had
# skipped items (e.g. a broken-build blocker made items report "issue"), this
# marked unimplemented work as done and PERMANENTLY orphaned it: future runs
# skip "Complete" items, so the implementation was never recovered. Completion
# is the SOLE responsibility of execute_item, which only marks Complete after
# verifying real source/PRP changes. Do not re-add blind completion here.

# Final smart commit after validation — but only if the fixer completed. On an
# incomplete/failed fix we leave partial changes uncommitted in the working tree
# for manual review instead of stamping them with a clean "fixed" commit.
if [[ "${FIX_INCOMPLETE:-0}" == "1" ]]; then
    print -P "%F{yellow}[GIT]%f Skipping auto-commit (fixer did not complete). Partial changes remain in the working tree — review and commit manually."
else
    print -P "%F{blue}[GIT]%f Committing final changes with smart commit..."
    smart_commit
fi

fi  # End of validation block (skip if bug-hunt only mode)

# --- Creative Bug Finding Stage ---
# Each bug hunt iteration creates its own session in bugfix/
if [[ "$SKIP_BUG_FINDING" == "false" ]]; then
    BUGFIX_DIR="${SESSION_DIR}/bugfix"
    mkdir -p "$BUGFIX_DIR"

    # Ensure any background commit from the validation stage has landed before we
    # run git operations here (stagecoach generation may still be in flight).
    await_inflight_commit

    # Find or create bug hunt session
    # Check for actionable bug hunt session (has tasks in Planned/Researching/Ready/Implementing)
    get_latest_bugfix_session() {
        find "$BUGFIX_DIR" -maxdepth 1 -type d -name '[0-9]*_*' 2>/dev/null | sort -n | tail -1
    }

    # Returns true (0) if session has no actionable items (all Complete or Failed)
    is_bugfix_session_complete() {
        local bugfix_dir=$1
        local tasks_file="$bugfix_dir/tasks.json"
        [[ ! -f "$tasks_file" ]] && return 1
        local actionable=$(jq '[.. | objects | select(.status? and (.status == "Planned" or .status == "Researching" or .status == "Ready" or .status == "Implementing"))] | length' "$tasks_file" 2>/dev/null)
        [[ "$actionable" != "0" ]] && return 1
        return 0
    }

    # True (0) when a "complete" session still owes fixes: it HAS a bug report
    # and at least one item Failed. Such a session used to be treated as done,
    # so the next run started a NEW bug hunt - paying for the whole (long)
    # discovery again just because the bug-fix sub-run failed (e.g. a
    # misconfigured IMPL_AGENT). Its report is still valid: resume it instead.
    bugfix_session_owes_fixes() {
        local sdir=$1 n
        [[ -f "$sdir/$BUG_RESULTS_FILE" || -f "$sdir/TEST_RESULTS.md" || -f "$sdir/bug_hunt_result.json" ]] || return 1
        n=$(jq '[.. | objects | select(.status? == "Failed")] | length' "$sdir/tasks.json" 2>/dev/null)
        [[ "${n:-0}" -gt 0 ]]
    }

    # Reset every Failed item of a bugfix session to Planned (one retry each),
    # via the same handler as `prd task next-failed --retry`, so an open
    # escalation is handed back too. Prints how many were reset.
    bugfix_session_retry_failed() {
        local sdir=$1 i=0 out
        while (( i < 500 )); do
            out=$(TASKS_FILE="$sdir/tasks.json" _prd_task_next_failed next-failed --retry 2>&1)
            [[ "$out" == *"Reset "*" from Failed to Planned"* ]] || break
            (( i++ ))
        done
        print -r -- $i
    }

    CURRENT_BUGFIX_SESSION=$(get_latest_bugfix_session)

    # Determine if we need a new session or should resume existing
    if [[ -n "$CURRENT_BUGFIX_SESSION" ]]; then
        if is_bugfix_session_complete "$CURRENT_BUGFIX_SESSION" \
           && [[ "$REHUNT" != "true" ]] && bugfix_session_owes_fixes "$CURRENT_BUGFIX_SESSION"; then
            # Bug report exists, fixes Failed: reuse the report, retry the fixes.
            _bf_reset=$(bugfix_session_retry_failed "$CURRENT_BUGFIX_SESSION")
            print -P "%F{yellow}[BUG HUNT]%f Resuming bug hunt session $(basename "$CURRENT_BUGFIX_SESSION"): its bug report is kept and its ${_bf_reset} Failed fix item(s) were reset for one retry - no new bug hunt."
            print -P "%F{yellow}[BUG HUNT]%f Start a fresh hunt instead with --rehunt."
        elif is_bugfix_session_complete "$CURRENT_BUGFIX_SESSION"; then
            # Previous session complete (or failed without a report, or --rehunt) - start fresh
            BUGFIX_NUM=$(( $(basename "$CURRENT_BUGFIX_SESSION" | cut -d_ -f1 | sed 's/^0*//') + 1 ))
            CURRENT_BUGFIX_SESSION=""
        else
            print -P "%F{yellow}[BUG HUNT]%f Resuming actionable bug hunt session: $(basename "$CURRENT_BUGFIX_SESSION")"
        fi
    fi

    # Create new session if needed
    if [[ -z "$CURRENT_BUGFIX_SESSION" ]]; then
        BUGFIX_NUM=${BUGFIX_NUM:-1}
        BUGFIX_HASH=$(date +%s | sha256sum | cut -c1-12)
        CURRENT_BUGFIX_SESSION="$BUGFIX_DIR/$(printf "%03d" $BUGFIX_NUM)_${BUGFIX_HASH}"
        mkdir -p "$CURRENT_BUGFIX_SESSION"
        print -P "%F{cyan}[BUG HUNT]%f Created bug hunt session: $(basename "$CURRENT_BUGFIX_SESSION")"
    fi

    BUG_RESULTS_FILE="$CURRENT_BUGFIX_SESSION/TEST_RESULTS.md"
    # Structured contract the bug finder writes (TestResults JSON). This is the
    # agent's ONLY output. The orchestrator renders TEST_RESULTS.md from it when
    # bugs were found, or records a clean result when not — the agent never
    # writes (or fails to write) the disposition files itself.
    BUG_RESULTS_JSON="$CURRENT_BUGFIX_SESSION/bug_hunt_result.json"
    BUG_HUNT_TRANSCRIPT="$CURRENT_BUGFIX_SESSION/bug-hunt-transcript.log"
    # Session id for the bug finder so its session is RESUMABLE. The bug finder
    # reliably hunts bugs but unreliably emits its JSON verdict; when that
    # happens we nudge THIS SAME session to re-emit the verdict (see the nudge
    # loop below) instead of handing off to a fresh agent. A persistent session
    # means the agent still holds its own findings in context, so the nudge
    # converts its OWN report losslessly. Matches the prd-prp-/prd-impl- pattern.
    BUG_HUNT_SESSION_ID="prd-bughunt-$(basename "$CURRENT_BUGFIX_SESSION")"

    # --- Check for failed tasks from previous session ---
    # Priority: previous bugfix session > main session
    FAILED_TASKS_INFO=""
    PREVIOUS_SESSION_FOR_FAILURES=""

    # Find previous bugfix session (the most recent one that isn't the current session)
    # zsh arrays are 1-indexed
    ALL_BUGFIX_SESSIONS=("${(@f)$(find "$BUGFIX_DIR" -maxdepth 1 -type d -name '[0-9]*_*' 2>/dev/null | sort -n)}")
    for session in "${(Oa)ALL_BUGFIX_SESSIONS[@]}"; do
        [[ -z "$session" ]] && continue
        if [[ "$session" != "$CURRENT_BUGFIX_SESSION" && -f "$session/tasks.json" ]]; then
            PREVIOUS_SESSION_FOR_FAILURES="$session"
            break
        fi
    done

    # If no previous bugfix session, check main session
    if [[ -z "$PREVIOUS_SESSION_FOR_FAILURES" ]]; then
        PREVIOUS_SESSION_FOR_FAILURES="$SESSION_DIR"
    fi

    # Check for failed tasks in the previous session
    if [[ -n "$PREVIOUS_SESSION_FOR_FAILURES" && -f "$PREVIOUS_SESSION_FOR_FAILURES/tasks.json" ]]; then
        FAILED_TASK_OUTPUT=$(tsk -f "$PREVIOUS_SESSION_FOR_FAILURES/tasks.json" next-failed 2>/dev/null || true)
        if [[ -n "$FAILED_TASK_OUTPUT" && "$FAILED_TASK_OUTPUT" != *"No failed tasks"* ]]; then
            # Count failed tasks
            FAILED_COUNT=$(jq '[.. | objects | select(.status? == "Failed")] | length' "$PREVIOUS_SESSION_FOR_FAILURES/tasks.json" 2>/dev/null || echo "0")
            if [[ "$FAILED_COUNT" -gt 0 ]]; then
                print -P "%F{yellow}[BUG HUNT]%f Found $FAILED_COUNT failed task(s) in previous session: $(basename "$PREVIOUS_SESSION_FOR_FAILURES")"
                FAILED_TASKS_INFO="
## Previously Failed Tasks - PRIORITY

The following tasks FAILED in the previous session and should be investigated as part of bug hunting:

**Source**: \`$(basename "$PREVIOUS_SESSION_FOR_FAILURES")/tasks.json\`
**Failed Count**: $FAILED_COUNT

\`\`\`json
$(jq '[.. | objects | select(.status? == "Failed")]' "$PREVIOUS_SESSION_FOR_FAILURES/tasks.json" 2>/dev/null)
\`\`\`

These failures may indicate:
1. Implementation bugs that need fixing
2. Test issues that need investigation
3. Edge cases that weren't handled

Please include these in your bug report if they represent real issues.
"
            fi
        fi
    fi

    print -P "\n%F{magenta}[BUG HUNT]%f Starting creative bug finding with $BUG_FINDER_AGENT..."

    # Check if a result already exists (resuming interrupted session).
    # Either a rendered TEST_RESULTS.md (bugs) or the raw JSON contract counts.
    if [[ -f "$BUG_RESULTS_FILE" || -f "$BUG_RESULTS_JSON" ]]; then
        [[ -f "$BUG_RESULTS_FILE" ]] && print -P "%F{yellow}[BUG HUNT]%f Existing bug report found: $BUG_RESULTS_FILE"
        [[ -f "$BUG_RESULTS_JSON" ]] && print -P "%F{yellow}[BUG HUNT]%f Existing bug-hunt contract found: $BUG_RESULTS_JSON"
        print -P "%F{cyan}[BUG HUNT]%f Skipping discovery, proceeding to bug fix pipeline..."
    else
        # Run bug finding. The agent writes ONE file: the JSON contract. Expand
        # both $BUG_RESULTS_FILE (referenced in FORBIDDEN rules) and
        # $BUG_RESULTS_JSON (the path it must write) in the prompt template.
        EXPANDED_BUG_PROMPT=$(echo "$BUG_FINDING_PROMPT" | BUG_RESULTS_FILE="$BUG_RESULTS_FILE" BUG_RESULTS_JSON="$BUG_RESULTS_JSON" envsubst '$BUG_RESULTS_FILE:$BUG_RESULTS_JSON')

        # Prepend failed tasks info if we have any
        if [[ -n "$FAILED_TASKS_INFO" ]]; then
            EXPANDED_BUG_PROMPT="${FAILED_TASKS_INFO}

${EXPANDED_BUG_PROMPT}"
        fi

        # Capture the agent's combined output as an audit trail + safety net: if
        # the agent describes bugs in chat but never writes a valid JSON contract
        # (a real past failure — a report written only to chat, or to a
        # differently-named file), the transcript lets us detect and recover it
        # below instead of marking the run clean and losing real bugs.
        # Run UNDER A SESSION (prd-bughunt-<session>) so a missing JSON verdict
        # can be recovered by re-prompting THIS session (nudge loop below) rather
        # than failing the run. The agent holds its findings in context, making
        # the nudge a lossless self-conversion. stdin prompt + --session-id is the
        # same pattern PRP creation uses.
        CAPTURE_STDOUT="$BUG_HUNT_TRANSCRIPT" PRD_PANE_LABEL="bug hunt" PRD_PANE_SESSION="$BUG_HUNT_SESSION_ID" run_with_retry_stdin "$EXPANDED_BUG_PROMPT" $BUG_FINDER_AGENT --session-id "$BUG_HUNT_SESSION_ID"
    fi
    # --- Resolve the verdict DETERMINISTICALLY from the agent's own output ---
    #
    # The bug finder is a tool-using reasoning agent. pi exposes NO provider-
    # level response-schema enforcement (no --output-schema / response_format),
    # so we cannot decode-constrain its answer to JSON. Instead we make the
    # agent's EMITTED JSON the single source of truth and parse it ourselves,
    # then enforce a strict rule the old design lacked:
    #
    #   A run can be marked CLEAN only if the agent EXPLICITLY declared
    #   {hasBugs:false, bugs:[]}. A missing, malformed, or self-contradictory
    #   verdict is NEVER clean -- it is INCONSISTENT, the transcript is kept,
    #   and the run refuses to mark itself done.
    #
    # This kills the failure mode that just lost 3 real bugs: the agent wrote a
    # freeform markdown-TABLE report (not the JSON file), and the old transcript
    # regex could not see severity markers inside table cells, so it scored 1
    # signal < threshold 2 and declared "quality looks good". There is no more
    # prose regex -- the model's own structured verdict is the contract, and if
    # it will not emit one we NUUDGE its own session for one (below) before ever
    # considering "clean".
    VERDICT_LINE=$(resolve_bug_verdict "$BUG_HUNT_TRANSCRIPT" "$BUG_RESULTS_JSON" 2>/dev/null)
    BUG_VERDICT=$(echo "$VERDICT_LINE" | jq -r '.verdict // "invalid"' 2>/dev/null)
    BUG_VERDICT_COUNT=$(echo "$VERDICT_LINE" | jq -r '.bug_count // 0' 2>/dev/null)
    BUG_VERDICT_SOURCE=$(echo "$VERDICT_LINE" | jq -r '.source // "none"' 2>/dev/null)
    # Coerce: anything that is not an EXPLICIT found/clean is "invalid" so the
    # nudge loop engages. This is what the "nudge indefinitely until parseable"
    # contract demands. It specifically covers resolve_bug_verdict itself
    # failing: when it crashes (e.g. the python3->"uv run" alias blew up on a
    # uv-cache permission error), VERDICT_LINE is EMPTY, jq on empty input
    # returns empty -- NOT the // "invalid" default -- so BUG_VERDICT became "",
    # the `== "invalid"` nudge gate was false, and the run died INCONSISTENT
    # with a parseable file on disk. An empty/unparseable verdict == "not yet
    # parseable" -> nudge.
    if [[ "$BUG_VERDICT" != "found" && "$BUG_VERDICT" != "clean" ]]; then
        BUG_VERDICT=invalid
        [[ -z "$VERDICT_LINE" ]] && print -P "%F{red}[BUG HUNT]%f resolve_bug_verdict emitted nothing (python3 unavailable/crashed). Verdict forced to 'invalid'; will nudge."
    fi

    # NUDGE LOOP -- recover a missing JSON verdict by re-prompting the SAME
    # bug-finder session (mandatory). The bug finder does the hunting well but
    # often forgets to emit its TestResults JSON verdict -- it writes a prose /
    # table / emoji-severity report instead (the exact failure that once
    # stranded 3 real bugs and shipped them). The agent already did the analysis
    # and holds every finding in its session context, so the highest-fidelity
    # recovery is to NUDGE IT AGAIN -- not to hand the transcript to a different
    # agent (the old FORCE step) and not to fail the run. We nudge INDEFINITELY
    # -- the ONLY exit condition is a valid verdict; we never give up, because
    # giving up is exactly how real bugs get stranded and shipped. Two earlier
    # gates here both violated that contract and have been removed:
    #   * -s "$BUG_HUNT_TRANSCRIPT": required the transcript to exist. But the
    #     transcript is just a local stdout capture -- the findings live in the
    #     pi session (looked up by id). On a resume (bug hunt skipped because
    #     bug_hunt_result.json already exists) or when CAPTURE_STDOUT produced
    #     no output, the transcript was absent and the nudge never started, so a
    #     recoverable invalid verdict became a permanent INCONSISTENT failure.
    #   * break on nudge_rc != 0: the agent frequently exits non-zero AFTER it
    #     has already written a valid JSON file (transient provider teardown,
    #     pipefail catching tee/stderr). The old code broke BEFORE re-resolving,
    #     so a successful nudge that fixed the file was thrown away and the run
    #     died INCONSISTENT with a perfectly parseable bug_hunt_result.json on
    #     disk. (Confirmed in session 009: valid JSON written, run still failed.)
    # The loop below re-resolves on EVERY iteration regardless of exit code and
    # only ever leaves holding a valid verdict.
    if [[ "$BUG_VERDICT" == "invalid" && -n "$BUG_HUNT_SESSION_ID" ]]; then
        BUG_VERDICT_REASON=$(echo "$VERDICT_LINE" | jq -r '.reason // "?"' 2>/dev/null)
        print -P "%F{yellow}[BUG HUNT]%f No parseable JSON verdict ($BUG_VERDICT_REASON). Nudging the bug finder to re-emit its verdict as JSON..."
        nudge_attempt=0
        # Identical instruction every iteration -- the agent just needs to do
        # what it already knows how to. Short (well under MAX_ARG_STRLEN), so -p
        # is safe and no stdin temp file is needed.
        NUDGE_PROMPT='Your previous response did NOT contain a parseable TestResults JSON verdict, so I could not read your findings. You MUST output your verdict as JSON NOW.

Do BOTH of these:
1. Write the JSON object to this exact file path: '"$BUG_RESULTS_JSON"'
2. Emit the SAME JSON as a fenced ```json block as the LAST thing in your reply.

Schema (every field is required):
```json
{
  "hasBugs": true,
  "bugs": [
    {"id": "BUG-001", "severity": "critical", "title": "...", "description": "...", "reproduction": "...", "location": "file:line"}
  ],
  "summary": "...",
  "recommendations": []
}
```

Rules:
- severity MUST be one of: "critical", "major", "minor" (lowercase, exactly those words).
- hasBugs MUST be true if you list ANY bugs; it MUST be false only when the bugs array is empty.
- List EVERY issue you found during the hunt. Do not omit any. If you genuinely found none, emit {"hasBugs": false, "bugs": [], "summary": "...", "recommendations": []}.
- Output ONLY valid JSON in the file (no surrounding prose), and emit that same JSON as the final fenced block in your reply.

Output your JSON verdict now.'
        # Nudge INDEFINITELY: the ONLY way out is a valid verdict (or a
        # user-requested shutdown). A non-zero agent exit does NOT stop us --
        # the agent often exits non-zero AFTER successfully writing the JSON
        # file, so we MUST re-resolve every iteration regardless of exit code
        # (this is the bug that stranded a confirmed critical finding in session
        # 009: the nudge wrote a valid bug_hunt_result.json, but a
        # break-on-non-zero skipped the re-resolve and the run died INCONSISTENT
        # with a parseable file on disk). A capped backoff on errors keeps a
        # hard-down provider from tight-spinning, but we never give up -- losing
        # real bugs is worse than retrying.
        nudge_backoff=5
        while [[ "$BUG_VERDICT" == "invalid" ]]; do
            # Honor a graceful-shutdown request so the user is never trapped in
            # the indefinite loop. Falling through lands in the INCONSISTENT
            # branch, which preserves the transcript for resume.
            [[ "$SHUTDOWN_REQUESTED" == "true" ]] && { print -P "%F{yellow}[BUG HUNT]%f Shutdown requested -- leaving nudge loop (verdict still invalid)."; break; }
            ((nudge_attempt++))
            print -P "%F{cyan}[BUG HUNT]%f Nudge attempt $nudge_attempt -- asking $BUG_FINDER_AGENT (same session $BUG_HUNT_SESSION_ID) to emit JSON..."
            # Re-prompt the SAME session so the agent converts its own report
            # losslessly. tee -a PRESERVES the original prose transcript (the bug
            # descriptions) and CREATES the file if absent (append mode) -- so
            # nudging works even when no transcript was captured up front.
            # resolve_bug_verdict still sees it and picks the LAST valid object.
            # pipefail gives us the agent exit status, not tee.
            prd_protect_snapshot
            setopt pipefail
            prd_pane_open "bug hunt (nudge $nudge_attempt)" "$BUG_HUNT_SESSION_ID" "$BUG_FINDER_AGENT"
            $BUG_FINDER_AGENT --session-id "$BUG_HUNT_SESSION_ID" -p "$NUDGE_PROMPT" < /dev/null 2>&1 | tee -a "$BUG_HUNT_TRANSCRIPT" >/dev/null
            nudge_rc=$?
            unsetopt pipefail
            prd_pane_close
            prd_protect_enforce "bughunt-nudge"
            # ALWAYS re-resolve -- never break on a non-zero exit (see above).
            VERDICT_LINE=$(resolve_bug_verdict "$BUG_HUNT_TRANSCRIPT" "$BUG_RESULTS_JSON" 2>/dev/null)
            BUG_VERDICT=$(echo "$VERDICT_LINE" | jq -r '.verdict // "invalid"' 2>/dev/null)
            BUG_VERDICT_COUNT=$(echo "$VERDICT_LINE" | jq -r '.bug_count // 0' 2>/dev/null)
            BUG_VERDICT_SOURCE=$(echo "$VERDICT_LINE" | jq -r '.source // "none"' 2>/dev/null)
            # Same coercion as the initial resolve: empty/error -> invalid, so a
            # transient resolve failure keeps nudging instead of looping forever
            # on an empty verdict.
            [[ "$BUG_VERDICT" != "found" && "$BUG_VERDICT" != "clean" ]] && BUG_VERDICT=invalid
            if [[ "$BUG_VERDICT" != "invalid" ]]; then
                print -P "%F{green}[BUG HUNT]%f Nudge succeeded on attempt $nudge_attempt: verdict=$BUG_VERDICT ($BUG_VERDICT_COUNT bug(s), source: $BUG_VERDICT_SOURCE)"
                break
            fi
            # Still invalid. If the request itself errored (non-zero exit), back
            # off (capped) so a down provider isn't hammered; if it just emitted
            # non-JSON, re-nudge promptly. Either way: nudge again, never stop.
            if [[ $nudge_rc -ne 0 ]]; then
                print -P "%F{yellow}[BUG HUNT]%f Nudge exited non-zero ($nudge_rc), still no valid JSON after attempt $nudge_attempt. Backing off ${nudge_backoff}s, then nudging again (never gives up)."
                sleep $nudge_backoff
                nudge_backoff=$(( nudge_backoff * 2 ))
                (( nudge_backoff > 60 )) && nudge_backoff=60
            else
                print -P "%F{yellow}[BUG HUNT]%f Still no valid JSON after nudge attempt $nudge_attempt. Nudging again."
            fi
        done
    fi

    case "$BUG_VERDICT" in
        found)
            # Bugs confirmed by an explicit structured verdict. Clear any stale
            # clean/inconsistent markers and run the fix pipeline.
            rm -f "$BUGFIX_DIR/NO_ISSUES_FOUND.md" "$BUGFIX_DIR/INCONSISTENT_BUG_HUNT.md"
            render_bug_results_md "$BUG_RESULTS_JSON" "$BUG_RESULTS_FILE"
            print -P "%F{cyan}[BUG HUNT]%f Bug report generated from verdict ($BUG_VERDICT_COUNT bug(s), source: $BUG_VERDICT_SOURCE): $BUG_RESULTS_FILE"
            print -P "\n%F{yellow}[BUG FIX]%f Bugs found! Starting bug fix pipeline..."
            print -P "%F{yellow}[BUG FIX]%f PRD: $BUG_RESULTS_FILE"
            print -P "%F{yellow}[BUG FIX]%f Session: $(basename "$CURRENT_BUGFIX_SESSION")"
            print -P "%F{yellow}[BUG FIX]%f Scope: $BUGFIX_SCOPE"

            # Commit the bug report + its JSON contract before starting the fix cycle
            git add "$BUG_RESULTS_FILE" "$BUG_RESULTS_JSON" 2>/dev/null
            git commit -m "Add bug report: $(basename "$CURRENT_BUGFIX_SESSION")" &>/dev/null || true

            # Re-run the pipeline with bug fixes - session dir IS the bugfix session
            # Forward parallel-research settings: PARALLEL_RESEARCH and RESEARCH_DEPTH
            # are plain shell vars (NOT exported), so without this the child process
            # would default PARALLEL_RESEARCH to "false" and silently disable all
            # background prefetch for the bugfix run. -r must survive the recursion.
            (
                _prd_restore_agent_specs
                SKIP_BUG_FINDING=true \
                PRD_FILE="$BUG_RESULTS_FILE" \
                SCOPE="$BUGFIX_SCOPE" \
                AGENT="$AGENT" \
                RESEARCH_AGENT="$RESEARCH_AGENT" \
                PLAN_DIR="$CURRENT_BUGFIX_SESSION" \
                PARALLEL_RESEARCH="$PARALLEL_RESEARCH" \
                RESEARCH_DEPTH="$RESEARCH_DEPTH" \
                SUPERVISOR_SUMMARY_EAGER="$SUPERVISOR_SUMMARY_EAGER" \
                SUPERVISOR_SUMMARY_AGENT="$SUPERVISOR_SUMMARY_AGENT" \
                SUPERVISOR_SUMMARY_TIMEOUT="$SUPERVISOR_SUMMARY_TIMEOUT" \
                "$0"
            )

            # Check if bugfix pipeline succeeded
            if [[ $? -ne 0 ]]; then
                print -P "%F{red}[ERROR]%f Bug fix pipeline failed. Session preserved for review: $(basename "$CURRENT_BUGFIX_SESSION")"
            else
                print -P "%F{green}[BUG HUNT]%f Bug fix session complete: $(basename "$CURRENT_BUGFIX_SESSION")"
                print -P "%F{cyan}[INFO]%f Run again to check for more bugs"
            fi
            ;;
        clean)
            # EXPLICIT clean verdict: the agent declared {hasBugs:false, bugs:[]}.
            # This is the ONLY path to "no issues" -- absence of a verdict cannot
            # reach here (a missing/invalid verdict goes to the INCONSISTENT branch).
            print -P "%F{green}[BUG HUNT]%f Explicit clean verdict (hasBugs=false, 0 bugs). Quality looks good!"

            # Leave an indicator so the user knows bugfix already ran clean on
            # this task set and need not be re-run. Records the tasks hash so a
            # stale marker is easy to spot once the task set changes.
            NI_TS=$(date -u +%Y-%m-%dT%H:%M:%SZ)
            NI_SESSION=$(basename "$SESSION_DIR")
            NI_HASH="none"
            [[ -f "$SESSION_DIR/tasks.json" ]] && NI_HASH=$(hash_prd_content "$SESSION_DIR/tasks.json")
            {
                print -r "No Issues Found"
                print -r ""
                print -r "Bug hunt ran on $NI_TS and the agent EXPLICITLY declared no bugs"
                print -r "(hasBugs=false, bugs=[]). This is the only condition that produces this"
                print -r "marker -- a missing/invalid verdict is treated as INCONSISTENT, never clean."
                print -r ""
                print -r "  Session tested:    $NI_SESSION"
                print -r "  Tasks hash:        $NI_HASH  (tasks.json, sha256 first 12)"
                print -r "  Bug finder agent:  $BUG_FINDER_AGENT"
                print -r ""
                print -r "Delete this file to force a re-run of bug hunting."
            } > "$BUGFIX_DIR/NO_ISSUES_FOUND.md"
            print -P "%F{cyan}[BUG HUNT]%f No-issues marker: $BUGFIX_DIR/NO_ISSUES_FOUND.md"

            # Commit the no-issues marker + the clean verdict contract.
            git add "$BUGFIX_DIR/NO_ISSUES_FOUND.md" "$BUG_RESULTS_JSON" 2>/dev/null
            git commit -m "No issues found (explicit clean verdict): $(basename "$CURRENT_BUGFIX_SESSION")" &>/dev/null || true

            # Clean up: drop the transcript and remove the now-empty session dir.
            rm -f "$BUG_HUNT_TRANSCRIPT" 2>/dev/null
            rmdir "$CURRENT_BUGFIX_SESSION" 2>/dev/null
            ;;
        *)
            # INVALID: no parseable, self-consistent TestResults verdict could be
            # obtained from the agent's output OR from the forced-conversion step.
            # This is NEVER clean. Keep the transcript as evidence and refuse to
            # mark the run done. (This is the branch session 005 SHOULD have hit.)
            BUG_VERDICT_REASON=$(echo "$VERDICT_LINE" | jq -r '.reason // "unknown"' 2>/dev/null)
            print -P "%F{red}[BUG HUNT]%f + NO VALID VERDICT: the bug finder did not emit a parseable TestResults JSON ($BUG_VERDICT_REASON)."
            print -P "%F{red}[BUG HUNT]%f Refusing to mark this run clean. There is no 'clean by default' -- a missing"
            print -P "%F{red}[BUG HUNT]%f verdict is treated as a FAILURE, not as 'no bugs'. The run is NOT lost; recover it from:"
            print -P "%F{red}[BUG HUNT]%f   $BUG_HUNT_TRANSCRIPT"
            print -P "%F{red}[BUG HUNT]%f Hand-write a TestResults JSON to $BUG_RESULTS_JSON (or re-run) to resolve."
            NI_TS=$(date -u +%Y-%m-%dT%H:%M:%SZ)
            {
                print -r "No Valid Bug-Hunt Verdict"
                print -r ""
                print -r "The bug finder ran on $NI_TS but produced no parseable, self-consistent"
                print -r "TestResults JSON verdict -- neither in its file nor in its chat output,"
                print -r "and the forced-conversion step could not produce one either."
                print -r "Reason: $BUG_VERDICT_REASON"
                print -r ""
                print -r "This is NOT 'clean'. The orchestrator treats a missing verdict as a FAILURE"
                print -r "and refuses to mark the run done. Recover the findings from the transcript"
                print -r "and persist a TestResults JSON, then re-run:"
                print -r "  transcript: $BUG_HUNT_TRANSCRIPT"
                print -r "  expected:   $BUG_RESULTS_JSON"
                print -r ""
                print -r "Delete this file AND the transcript only after you confirm the run was clean."
            } > "$BUGFIX_DIR/INCONSISTENT_BUG_HUNT.md"
            git add "$BUGFIX_DIR/INCONSISTENT_BUG_HUNT.md" "$BUG_HUNT_TRANSCRIPT" 2>/dev/null
            git commit -m "No valid bug-hunt verdict (missing/invalid JSON): $(basename "$CURRENT_BUGFIX_SESSION")" &>/dev/null || true
            # Keep the session dir + transcript: they are the evidence. Do NOT mark clean.
            ;;
    esac
else
    print -P "%F{cyan}[CONFIG]%f Bug finding skipped (SKIP_BUG_FINDING=true)"
fi

# --- Session Flow Logic ---
# Check if we should continue to next session or process queued delta

if [[ "$SINGLE_SESSION" == "false" && -n "$SESSION_DIR" ]]; then
    # Check for queued delta from earlier in this run
    if [[ -f "$SESSION_DIR/.pending_delta_hash" ]]; then
        PENDING_HASH=$(cat "$SESSION_DIR/.pending_delta_hash")
        CURRENT_HASH=$(hash_prd_content "$PRD_FILE")

        if [[ "$PENDING_HASH" == "$CURRENT_HASH" ]]; then
            rm "$SESSION_DIR/.pending_delta_hash"

            # Create new session: diff-based delta normally, or a direct plan
            # session in standalone-plan mode (no delta generation).
            PREV_SESSION_DIR="$SESSION_DIR"
            NEW_SESSION_NUM=$((CURRENT_SESSION_NUM + 1))
            NEW_SESSION_DIR=$(create_session $NEW_SESSION_NUM "$CURRENT_HASH")
            write_resolved_prd "$NEW_SESSION_DIR/prd_snapshot.md"

            if [[ "$STANDALONE_PLAN" == "true" ]]; then
                print -r -- "$PRD_FILE" > "$NEW_SESSION_DIR/.standalone_plan"
                print -P "%F{cyan}[SESSION]%f Processing queued plan session..."
                print -P "%F{green}[SESSION]%f Created plan session: $(basename "$NEW_SESSION_DIR")"
                print -P "%F{cyan}[SESSION]%f Re-running pipeline for plan session..."
            else
                echo "$CURRENT_SESSION_NUM" > "$NEW_SESSION_DIR/delta_from.txt"
                print -P "%F{cyan}[SESSION]%f Processing queued delta session..."
                print -P "%F{green}[SESSION]%f Created delta session: $(basename "$NEW_SESSION_DIR")"
                print -P "%F{cyan}[SESSION]%f Re-running pipeline for delta session..."
            fi

            # Ensure the in-flight background commit has landed before replacing
            # this process — exec does NOT fire the EXIT trap, so without this
            # the commit could be orphaned/SIGHUP'd and the staged work lost.
            await_inflight_commit
            prd_pane_cleanup_all

            # Re-exec to process the new session. Drop our own nesting marker
            # first: it is exported, exec keeps the environment, and the guard
            # at the top would otherwise reject the re-exec'd run as "nested".
            [[ "$PRP_PIPELINE_RUNNING" == "$$" ]] && unset PRP_PIPELINE_RUNNING
            exec "$0" "$@"
        fi
    fi

    # Check if PRD changed during execution
    FINAL_HASH=$(hash_prd_content "$PRD_FILE")
    SESSION_HASH=$(get_session_hash "$SESSION_DIR")

    if [[ "$FINAL_HASH" != "$SESSION_HASH" ]]; then
        print -P "%F{yellow}[SESSION]%f PRD changed during execution."
        print -P "%F{cyan}[SESSION]%f Run again to process changes as a new delta session."
    fi
fi

print -P "%F{green}[SUCCESS]%f Workflow completed for session: $(basename "$SESSION_DIR")"



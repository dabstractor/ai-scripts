# Project checks for run-prd.sh: the orchestrator-owned subtask gate, its fix
# loop, the final gate, and the plan preflight. Sourced by the script; every
# function reads its configuration from the globals set there (PRD_CHECKS,
# CHECKS_FILE, CHECK_TIMEOUT, CHECK_RETRY_MAX, CHECK_KILL_AFTER, CHECK_FIX_MAX,
# CHECK_DEFER, CHECK_SHELL, PREFLIGHT, PREFLIGHT_FIX_MAX, PREFLIGHT_TIMEOUT,
# SESSION_DIR, IMPL_AGENT, SUP_IMPL_TIMEOUT). Tests: tests/check-gate.zsh.
#
# WHY THIS EXISTS. The pipeline used to leave the project's checks to the
# implementing agent and trust its {"result":"success"}. In a one-shot Pi
# session that is unreliable by construction: an agent that launched a check
# with bg_run and ended its turn got its check killed with the session, then
# reported "issue" while the check was still "running" — and the failure
# supervisor was woken for something that was never a code problem. Required
# checks therefore run HERE, after the agent process has exited: their
# lifetime is the pipeline's, every one ends in a recorded outcome (passed,
# failed, timeout, cancelled, not_run), an interruption is retried within a
# bounded budget and is never recorded as a failure, and an ordinary failure
# goes back to the SAME agent (fix loop) instead of the supervisor.

# ---- subtask gate ----------------------------------------------------------

# Pipeline bookkeeping under the plan root (tasks.json, PRPs, check records,
# marker logs) is never "the changed contract": exclude it from both views.
_prd_plan_excludes() {   # stdout: pathspec arguments (one per line)
    local plan_root="${PLAN_DIR%%/*}"
    [[ -z "$PLAN_DIR" ]] && { print -r -- "."; return 0; }
    [[ "$PLAN_DIR" == /* || -z "$plan_root" ]] && plan_root="$PLAN_DIR"
    print -r -- "."
    print -r -- ":(exclude)$plan_root"
}

_prd_changed_files() {   # stdout: paths changed by the current item (vs HEAD + untracked)
    { git diff HEAD --name-only -- $(_prd_plan_excludes) 2>/dev/null
      git ls-files --others --exclude-standard -- $(_prd_plan_excludes) 2>/dev/null; } | sort -u
}

_prd_tree_fingerprint() {   # stdout: changes whenever tracked or untracked content changes
    { git diff HEAD -- $(_prd_plan_excludes) 2>/dev/null
      git ls-files --others --exclude-standard -z -- $(_prd_plan_excludes) 2>/dev/null | xargs -0 -r sha256sum 2>/dev/null
    } | sha256sum | cut -c1-12
}

# Run the project's declared subtask checks for an item AFTER its agent exited.
# Sets CHECK_RC (0 passed or nothing to run · 1 a required check failed · 2 a
# required check never completed after the bounded retries · 130 cancelled ·
# 3 configuration error), CHECK_RESULT (result JSON) and the CHECK_* reads.
# Usage: prd_checks_run_subtask <id> <dirname>
prd_checks_run_subtask() {
    local id=$1 dirname=$2 dir="$SESSION_DIR/checks" ts changed="" err
    local -a opts
    mkdir -p "$dir/logs" "$dirname/checks"
    ts=$(date +%Y%m%d-%H%M%S.%N)      # a fix round re-runs within the same second: never collide
    CHECK_RESULT="$dirname/checks/subtask-${ts%.*}-${ts#*.}.json"
    err=$(mktemp -t prd-checks-err.XXXXXX)
    if git rev-parse --git-dir &>/dev/null; then
        changed=$(mktemp -t prd-changed.XXXXXX)
        _prd_changed_files > "$changed"
        opts=(--changed "$changed")
    fi
    [[ -n "$CHECK_DEFER" ]] && opts+=(--defer "$CHECK_DEFER")
    [[ -n "$CHECK_SHELL" ]] && opts+=(--shell "$CHECK_SHELL")
    CHECK_TREE=$(_prd_tree_fingerprint)
    print -P "%F{cyan}[CHECKS]%f $id: running the project's declared checks (owned by the pipeline, not by the agent session)..."
    "$PRD_CHECKS" run --config "$CHECKS_FILE" --stage subtask --item "$id" --ledger "$dir/ledger.jsonl" \
        --result "$CHECK_RESULT" --logs "$dir/logs" --timeout "$CHECK_TIMEOUT" --retry-max "$CHECK_RETRY_MAX" \
        --kill-after "$CHECK_KILL_AFTER" --quiet "${opts[@]}" 2>"$err"
    CHECK_RC=$?
    [[ -n "$changed" ]] && rm -f "$changed"
    case $CHECK_RC in
        0|1|2|130) prd_checks_read; prd_checks_report_line "$id" ;;
        *)  print -P "%F{red}[CHECKS]%f $id: the check runner itself failed (exit $CHECK_RC) — a configuration problem, not a code failure:"
            sed 's/^/    /' "$err"
            CHECK_RC=3 ;;
    esac
    rm -f "$err"
    return $CHECK_RC
}

prd_checks_read() {
    CHECK_OUTCOME=$(jq -r '.outcome // "error"' "$CHECK_RESULT" 2>/dev/null)
    CHECK_SUMMARY=$(jq -r '.summary // ""' "$CHECK_RESULT" 2>/dev/null)
    CHECK_FAILED=$(jq -r '(.failed // []) | join(" ")' "$CHECK_RESULT" 2>/dev/null)
    CHECK_INTERRUPTED=$(jq -r '(.interrupted // []) | join(" ")' "$CHECK_RESULT" 2>/dev/null)
    CHECK_DEFERRED=$(jq -r '(.deferred // []) | join(" ")' "$CHECK_RESULT" 2>/dev/null)
    CHECK_OPTIONAL_FAILED=$(jq -r '(.optional_failed // []) | join(" ")' "$CHECK_RESULT" 2>/dev/null)
    CHECK_UNVERIFIED=$(jq -r '(.unverified // []) | join(" ")' "$CHECK_RESULT" 2>/dev/null)
    CHECK_VERIFIED=$(jq -r '.verified // false' "$CHECK_RESULT" 2>/dev/null)
    CHECK_RELEASE=$(jq -r '.release // ""' "$CHECK_RESULT" 2>/dev/null)
}

# One console line that never mistakes "nothing configured" for a pass.
prd_checks_report_line() {   # <label>
    local color=green suffix="" label=${1//\%/%%}
    case $CHECK_OUTCOME in
        passed) ;;
        not_run)  if [[ -z "$CHECK_DEFERRED" ]]; then
                      print -P "%F{yellow}[CHECKS]%f $label: no checks are configured ($CHECKS_FILE) — nothing was verified by the pipeline; the agent's own verdict is the only evidence."
                      return 0
                  fi
                  color=yellow ;;
        failed)   color=red ;;
        *)        color=yellow ;;
    esac
    [[ -n "$CHECK_DEFERRED" ]] && suffix+="; deferred to the final gate: $CHECK_DEFERRED"
    [[ -n "$CHECK_OPTIONAL_FAILED" ]] && suffix+="; optional failed: $CHECK_OPTIONAL_FAILED"
    print -P "%F{$color}[CHECKS]%f $label: ${CHECK_SUMMARY//\%/%%}$suffix"
}

# The exact command and terminal result of every required check that did not
# pass — for the fix prompt, the supervisor and any escalation.
prd_checks_blockers_text() {   # stdout
    [[ -n "$CHECK_RESULT" && -f "$CHECK_RESULT" ]] || return 0
    jq -r '.blockers[]? | "### \(.check) — \(.outcome)\(if .reason != "" then " (\(.reason))" else "" end)\n"
           + "    command: \(.command)\n    exit code: \(.exit_code)   attempts: \(.attempts)   log: \(.log)\n\n"
           + ((.tail // "") | if length > 4000 then "… (earlier output cut)\n" + .[-4000:] else . end) + "\n"' \
        "$CHECK_RESULT" 2>/dev/null
}

# Evidence file for the supervisor / ESCALATION.md: what ran, the exact
# command, the terminal result and the remaining blocker.
# Usage: prd_checks_note <dirname> <remaining blocker>
prd_checks_note() {
    local dirname=$1 blocker=$2 sdir="$dirname/supervisor" f
    ITEM_FAIL_CHECKS=""
    [[ -n "$CHECK_RESULT" && -f "$CHECK_RESULT" ]] || return 0
    mkdir -p "$sdir"
    f="$sdir/checks-$(date +%Y%m%d-%H%M%S).md"
    {
        print -r -- "# Required check results (run by the pipeline after the agent exited)"
        print -r -- ""
        print -r -- "- Overall: ${CHECK_OUTCOME:-?} — ${CHECK_SUMMARY:-}"
        print -r -- "- Remaining blocker: ${blocker:-n/a}"
        print -r -- "- Result record: $CHECK_RESULT"
        print -r -- ""
        prd_checks_blockers_text
    } > "$f"
    ITEM_FAIL_CHECKS="$f"
}

# One fix round: the SAME implementation agent, in its own session, gets the
# exact command and output of the failed check. Sets CHECK_FIX_AGENT
# (success | issue | ""), CHECK_FIX_MSG, CHECK_FIX_OUT. Returns 130 when the
# pipeline is shutting down, 5 when the hang monitor stopped the round.
# Usage: prd_checks_fix_round <id> <dirname> <round> <max> <impl_agent> <impl_sid> [resume note]
prd_checks_fix_round() {
    local id=$1 dirname=$2 round=$3 max=$4 impl_agent=$5 impl_sid=$6 note=${7:-} out rc v
    out=$(mktemp -t prd-checkfix.XXXXXX)
    CHECK_FIX_OUT="$out"
    CHECK_FIX_AGENT=""
    CHECK_FIX_MSG=""
    local prompt="[PIPELINE ORCHESTRATOR — REQUIRED CHECK FAILED]
The pipeline ran the project's declared checks AFTER your session for $id ended (they are owned by the pipeline, never by an agent session) and a REQUIRED check failed. This is an ordinary build/test failure: fix it. Fix round $round of $max.

$(prd_checks_blockers_text)
$note

YOUR JOB:
1. Fix every failure above at its root cause, in the working tree. Change only what the failures require.
2. Verify by running the SAME commands yourself — in the FOREGROUND, with a tool timeout long enough (several minutes is normal). NEVER launch a check with bg_run or in the background and then end your turn: a launch receipt is not a result — this session kills its background jobs the moment you finish, and the pipeline re-runs every check after you exit anyway.

RULES (hard):
- NEVER disable, bypass or weaken a check: no config edits to make it pass, no skip env tricks, no .only/skip/focus, no deleting or weakening failing tests, no suppression whose only purpose is to silence a fixable finding.
- Do NOT run any state-changing git command (add, commit, stash, checkout, restore).
- Do NOT touch anything under plan/, tasks.json, PRD.md, any PRP.md, or any PRD companion doc — pipeline state, human-owned. The one exception, and it is ENCOURAGED: a formatting-only pass of the project's formatters / quality-gate tools (prettier, markdownlint --fix, editorconfig, the pre-commit hook) over the PRD docs changes no substance and is always OK - run it when a check asks, never fight or route around a format.
- If fixing needs a human decision, a credential or a permission you do not have, do NOT guess or work around it: end with {\"result\":\"issue\",\"message\":\"…\"} and say exactly what is needed.
- Shell safety: never wait on a process with pgrep/pidof using a pattern that appears in your own command line (your wrapper matches itself and the wait never exits); poll the artifact the process produces instead, and wrap any wait in \`timeout 300\`.

When the checks pass on your side, end with exactly {\"result\":\"success\"}."
    prd_protect_snapshot
    setopt pipefail
    prd_pane_open "check-fix $id ($round/$max)" "$impl_sid"
    _agent_announce "check-fix $id ($round/$max)" "$impl_agent" "$impl_sid" ""
    _agent_guard_begin "check-fix $id ($round/$max)" "$impl_agent" "$impl_sid" "$out"
    PI_AGENT_TIMEOUT="${SUP_IMPL_TIMEOUT:-$IMPL_TIMEOUT}" $impl_agent --session-id "$impl_sid" -p "$prompt" < /dev/null 2>&1 | tee "$out" >/dev/null
    rc=$pipestatus[1]
    _agent_guard_end $rc
    unsetopt pipefail
    prd_pane_close
    prd_protect_enforce "check-fix-${id//./}"
    [[ "$SHUTDOWN_REQUESTED" == "true" ]] && return 130
    [[ -n "$GUARD_OUTCOME" ]] && return 5
    v=$(verify_verdict_scan "$out" 2>/dev/null) || v=""
    case $v in
        success) CHECK_FIX_AGENT=success ;;
        issue)   CHECK_FIX_AGENT=issue
                 CHECK_FIX_MSG=$(grep -oP '"message"[[:space:]]*:[[:space:]]*"\K[^"]+' "$out" 2>/dev/null | head -1) ;;
    esac
    return 0
}

# The gate an item must pass before it can be marked Complete (and before any
# dependent work starts): run the declared subtask checks; a FAILED check goes
# back to the same agent for up to CHECK_FIX_MAX fix rounds; an INTERRUPTED
# check (timeout/cancelled after the bounded retries) is not a code failure.
# Returns 0 (passed / nothing configured) · 1 (still failing after the fix
# budget, or no supervisor for an unverified item: item recorded Failed) ·
# 4 (needs the supervisor: the agent is blocked, or a required check stayed
# unverified) · 130 (pipeline shutdown) · 3 (configuration error, item Failed).
# Usage: prd_checks_enforce <id> <dirname> <impl_agent> <impl_sid>
prd_checks_enforce() {
    local id=$1 dirname=$2 impl_agent=$3 impl_sid=$4 round=0 note="" rc restarts=0
    prd_checks_run_subtask "$id" "$dirname"
    rc=$CHECK_RC
    while (( rc == 1 )); do
        if (( round >= CHECK_FIX_MAX )); then
            print -P "%F{red}[CHECKS]%f $id: required check(s) still failing after $CHECK_FIX_MAX fix round(s): $CHECK_FAILED — handing over to the supervisor with the exact commands and output."
            prd_checks_note "$dirname" "Required check(s) $CHECK_FAILED still fail after $CHECK_FIX_MAX fix round(s) by the implementation agent."
            _item_fail_note "$dirname" check_failed "Required check(s) $CHECK_FAILED still fail after $CHECK_FIX_MAX fix round(s) by the implementation agent. Exact commands, exit codes and output tail: ${ITEM_FAIL_CHECKS:-n/a}" "$CHECK_RESULT"
            CURRENT_PROCESSING_STATUS="Failed"
            restore_tasks_json "Failed"
            return 1
        fi
        (( round++ ))
        print -P "%F{yellow}[CHECKS]%f $id: required check(s) failed: $CHECK_FAILED — fix round $round/$CHECK_FIX_MAX (the agent gets the exact command and output)."
        while true; do
            prd_checks_fix_round "$id" "$dirname" "$round" "$CHECK_FIX_MAX" "$impl_agent" "$impl_sid" "$note"
            rc=$?
            case $rc in
                130) return 130 ;;
                5)  if [[ "$GUARD_OUTCOME" == "restart" ]] && (( restarts < ${HANG_RESTART_MAX:-2} )); then
                        # The hang monitor stopped the fix agent and wants it resumed with guidance: same round.
                        (( restarts++ ))
                        print -P "%F{cyan}[HANG]%f $id: the check-fix round was stopped as hung — resuming it with the supervisor's guidance (restart $restarts/${HANG_RESTART_MAX:-2})."
                        note="$(_hang_resume_note "$GUARD_NOTE")"
                        continue
                    fi
                    print -P "%F{red}[HANG]%f $id: the check-fix round was stopped by the hang monitor ($GUARD_OUTCOME after $restarts restart(s))."
                    prd_checks_note "$dirname" "The check-fix round was stopped by the hang monitor: $GUARD_NOTE"
                    _item_fail_note "$dirname" hang "The check-fix round was stopped by the hang monitor ($GUARD_OUTCOME). Supervisor's note: $GUARD_NOTE" "$CHECK_FIX_OUT"
                    CURRENT_PROCESSING_STATUS="Failed"
                    restore_tasks_json "Failed"
                    return 1 ;;
            esac
            break
        done
        note=""
        if [[ "$CHECK_FIX_AGENT" == "issue" ]]; then
            # Progress needs a decision, a credential or a permission: no more fix rounds.
            print -P "%F{magenta}[CHECKS]%f $id: the agent reports it is blocked after a failed required check: ${CHECK_FIX_MSG//\%/%%} — needs a decision, not another fix round."
            prd_checks_note "$dirname" "The implementation agent reports it is blocked: ${CHECK_FIX_MSG:-(no message)}"
            _item_fail_note "$dirname" check_blocked "Required check(s) $CHECK_FAILED failed and the implementation agent reports it cannot proceed: ${CHECK_FIX_MSG:-(no message)}" "$CHECK_FIX_OUT"
            return 4
        fi
        note=""
        prd_checks_run_subtask "$id" "$dirname"
        rc=$CHECK_RC
    done
    case $rc in
        2)  print -P "%F{yellow}[CHECKS]%f $id: required check(s) did not complete: $CHECK_INTERRUPTED (timeout/cancelled, $CHECK_RETRY_MAX retr(y/ies) spent) — NOT a code failure; the work stays in the tree, unverified."
            prd_checks_note "$dirname" "Required check(s) $CHECK_INTERRUPTED never completed (interrupted after the bounded retries): unverified, not failed."
            _item_fail_note "$dirname" check_interrupted "Required check(s) $CHECK_INTERRUPTED did not complete (timeout/cancelled) within the retry budget ($CHECK_RETRY_MAX); the work is preserved and unverified, not a code failure.${ITEM_FAIL_CHECKS:+ Evidence: $ITEM_FAIL_CHECKS}"
            if supervisor_enabled; then
                return 4
            fi
            CURRENT_PROCESSING_STATUS="Failed"
            restore_tasks_json "Failed"
            return 1 ;;
        3)  _item_fail_note "$dirname" check_config "The check runner rejected the project's check configuration (see $CHECK_RESULT / the run log)."
            CURRENT_PROCESSING_STATUS="Failed"
            restore_tasks_json "Failed"
            return 1 ;;
    esac
    return $rc
}

# ---- final gate ------------------------------------------------------------

# Deferred and final-stage checks against the integrated revision. Returns
# the runner's code: 0 · 1 a required check failed · 2 a required check never
# ran/completed · 130 cancelled · 3 configuration error.
prd_checks_final_gate() {   # <label>
    local label=$1 dir="$SESSION_DIR/checks" ts err never
    local -a opts
    [[ -n "$CHECK_SHELL" ]] && opts=(--shell "$CHECK_SHELL")
    mkdir -p "$dir/logs"
    ts=$(date +%Y%m%d-%H%M%S)
    CHECK_RESULT="$dir/final-gate-$label-$ts.json"
    err=$(mktemp -t prd-checks-err.XXXXXX)
    print -P "\n%F{magenta}[CHECKS]%f Final gate ($label): deferred and final-stage checks against the integrated revision..."
    "$PRD_CHECKS" gate --config "$CHECKS_FILE" --ledger "$dir/ledger.jsonl" --result "$CHECK_RESULT" \
        --logs "$dir/logs" --summary-md "$dir/final-gate-$label.md" --timeout "$CHECK_TIMEOUT" \
        --retry-max "$CHECK_RETRY_MAX" --kill-after "$CHECK_KILL_AFTER" --quiet "${opts[@]}" 2>"$err"
    CHECK_RC=$?
    if (( CHECK_RC == 3 )); then
        print -P "%F{red}[CHECKS]%f check configuration error:"
        sed 's/^/    /' "$err"
    else
        prd_checks_read
    fi
    rm -f "$err"
    (( CHECK_RC == 130 )) && { print -P "%F{yellow}[CHECKS]%f Final gate cancelled."; return 130 }
    (( CHECK_RC == 3 )) && return 3
    prd_checks_report_line "final gate ($label)"
    [[ -n "$CHECK_UNVERIFIED" ]] && print -P "%F{red}[CHECKS]%f UNVERIFIED required check(s) — never completed in this session: $CHECK_UNVERIFIED"
    never=$(jq -r '(.never_run // []) | join(" ")' "$CHECK_RESULT" 2>/dev/null)
    [[ -n "$never" ]] && print -P "%F{cyan}[CHECKS]%f never run in this session: $never"
    if (( CHECK_RC != 0 )); then
        print -P "%F{red}%B[CHECKS]%b%f Release BLOCKED — a required check failed or never ran. Summary: $dir/final-gate-$label.md"
        prd_checks_blockers_text | sed 's/^/    /'
    fi
    return $CHECK_RC
}

# Release gate for the pipeline: a blocked gate stops the run before
# validation / commit / bug hunt. <persist> = commit (persist state first) | keep.
prd_checks_final_gate_or_halt() {   # <label> <persist>
    prd_checks_final_gate "$1"
    local rc=$?
    case $rc in
        0)  return 0 ;;
        130) exit 130 ;;
    esac
    print -P ""
    print -P "%F{red}%B[HALT]%b%f The final check gate blocked the release (exit $rc): a required check failed or never ran."
    print -P "%F{cyan}[HALT]%f Fix the failing check(s), then re-run \`prd\` — the gate runs again on the integrated revision."
    [[ -n "$RESEARCH_PID" ]] && kill -TERM "$RESEARCH_PID" 2>/dev/null
    if [[ "$2" == commit ]]; then
        print -P "%F{blue}[GIT]%f Persisting current state before halt..."
        smart_commit
    fi
    exit 1
}

# One line per declared check (for prompts).
prd_checks_plan_text() {   # stdout
    [[ -f "$CHECKS_FILE" ]] || { print -r -- "none configured (no $CHECKS_FILE): the agent's own validation loop is the only gate."; return 0 }
    jq -r '.checks[]? | "\(.name) (\(.stage // "subtask")\(if .required == false then ", optional" else "" end)): \(.command)"' "$CHECKS_FILE" 2>/dev/null || print -r -- "declared in $CHECKS_FILE"
}

# ---- plan preflight --------------------------------------------------------

# Paths the PRP cites as EXISTING (file: references, MODIFY/EDIT tasks, FOLLOW
# pattern targets) that do not exist. Placeholders, globs and URLs are skipped;
# paths the plan creates are not required to exist. Stdout: one per line.
_prd_preflight_missing_paths() {   # <PRP file>
    python3 - "$1" <<'PYEOF'
import os, re, sys
try:
    text = open(sys.argv[1], encoding="utf-8", errors="replace").read()
except OSError:
    sys.exit(0)
cited = set()
for m in re.finditer(r"^\s*-\s*file:\s*`?([^\s`#]+)", text, re.M):
    cited.add(m.group(1))
for m in re.finditer(r"FOLLOW pattern:\s*`?([^\s`]+)", text):
    cited.add(m.group(1))
for m in re.finditer(r"^\s*Task\b[^\n]*?:\s*(?:MODIFY|EDIT|UPDATE|EXTEND|REFACTOR|PATCH)\s+(\S+)", text, re.M | re.I):
    cited.add(m.group(1))
created = {m.group(1) for m in re.finditer(
    r"^\s*Task\b[^\n]*?:\s*(?:CREATE|ADD|NEW|GENERATE)\s+(\S+)", text, re.M | re.I)}
def plausible(p):
    return (p and not re.search(r"[\[\]{}<>*$|\\]", p) and "://" not in p and not p.startswith("/")
            and not p.startswith("~"))
for p in sorted(cited):
    p = p.rstrip(",;:.)")
    if p in created or not plausible(p):
        continue
    if not os.path.exists(p):
        print(p)
PYEOF
}

_prd_preflight_prompt() {   # <id> <dirname> <title> <description> <missing> <verdict_file>
    local id=$1 dirname=$2 title=$3 desc=$4 missing=$5 vf=$6
    print -r -- "You are the PLAN PREFLIGHT of an implementation pipeline. A research agent wrote the implementation plan (PRP) below. Before an implementing agent spends hours on it, check that the plan can actually work. Be quick and concrete: a few file lookups at most, no implementation, no re-planning.

ITEM: $id — $title
ITEM DESCRIPTION:
$desc

THE PRP: read $dirname/PRP.md

CHECKS THE PIPELINE ITSELF RUNS after the implementing agent exits (for your information; do not restate them): $(prd_checks_plan_text)

CHECK, in this order:
1. Named files and helpers exist. These paths are cited by the PRP as existing but do not exist in the repository:
${missing:-(none detected by the automatic scan — spot-check the two or three most important file references yourself with ls/grep)}
   Template placeholders left in the PRP (e.g. \`[exact/path/to/pattern/file.py]\`, \`src/models/existing_model.py\`, \`[Library name]\`) are defects: they read as real references to the implementer.
2. The proposed approach can satisfy the stated requirements: every requirement in the item description is covered by an implementation task, or explicitly marked out of scope with a reason.
3. Acceptance checks can FAIL when the behavior is wrong: each success criterion has a check with an observable pass/fail signal — an assertion-bearing test, a command's exit code, or a manual check with concrete expected-vs-actual steps. A check that cannot fail (\"the code looks right\", \`echo done\`, a test with no assertions) is a defect. Do NOT demand a formal PRP format or automated tests the project does not have: a concrete manual check is acceptable, and an honest \"unverified: X\" is acceptable — claiming verification that cannot fail is not.

Report only defects that would mislead the implementer; style nits are not defects.
Write your verdict as JSON to exactly this file: $vf
either {\"result\":\"ok\"}
or {\"result\":\"defects\",\"defects\":[{\"kind\":\"missing_file|template_placeholder|requirement_unaddressed|check_cannot_fail|other\",\"detail\":\"what is wrong, with the PRP line or section\",\"fix\":\"the concrete correction\"}]}
Then reply with a one-paragraph summary."
}

# First 16 hex chars of the PRP's content hash; empty when there is no PRP.
prd_prp_sha() {   # <dirname>
    sha256sum "$1/PRP.md" 2>/dev/null | cut -c1-16
}

# Background cache check ONLY. A missing or stale stamp never means not ready.
prd_preflight_settled() {   # <dirname>
    local d=$1
    [[ "$PREFLIGHT" == "true" && -f "$d/PRP.md" ]] || return 0
    local cur; cur=$(prd_prp_sha "$d")
    [[ -n "$cur" && "$(cat "$d/.preflight.sha" 2>/dev/null)" == "$cur" ]]
}

# Fork BEFORE any preflight work (including hashing and prompt construction).
# Never join this job. Corrections must target a private copy: the implementer
# may take the live PRP at any point, including in the middle of a fix round.
prd_start_preflight() {   # <id> <dirname> <research-session> <phase> <ms> <task> <subtask>
    [[ -n "$PRD_PREFLIGHT_DIR" ]] || return 0
    local id=$1 live=$2 sid=$3 work="$PRD_PREFLIGHT_DIR/$1"
    shift 3
    (
        trap - EXIT TERM
        local PRD_PROTECT_TMP="" preflight_claim="$work.taken"
        # One worker per item per run, even if the research chain is rebuilt.
        mkdir "$work" 2>/dev/null || exit 0
        [[ ! -e "$preflight_claim" ]] && ! prd_preflight_settled "$live" || exit 0
        cp "$live/PRP.md" "$work/original" && cp "$work/original" "$work/PRP.md" || exit 0
        prd_plan_preflight "$id" "$work" "$(get_item_title "$@")" "$(get_item_description "$@")" "$sid"
        local rc=$?
        [[ -n "$PRD_PROTECT_TMP" ]] && rm -rf "$PRD_PROTECT_TMP"
        # Publish only a complete result. No writes to the live item here.
        if (( rc == 0 )) && [[ -s "$work/PRP.md" && -f "$work/.preflight.sha" && ! -e "$preflight_claim" ]]; then
            : > "$work/done"
        fi
    ) < /dev/null &
}

# One non-waiting handoff. If the worker missed its deadline, ignore it,
# including on later attempts. A changed live plan also invalidates the result.
prd_take_preflight_result() {   # <id> <dirname>
    [[ -n "$PRD_PREFLIGHT_DIR" ]] || return 0
    local work="$PRD_PREFLIGHT_DIR/$1" live=$2 f tmp
    [[ ! -e "$work.taken" ]] || return 0
    : > "$work.taken" || return 0
    [[ -f "$work/done" && -f "$live/PRP.md" ]] || return 0
    cmp -s "$work/original" "$live/PRP.md" || return 0
    if ! cmp -s "$work/original" "$work/PRP.md"; then
        # Scratch and the project can be on different filesystems.
        tmp=$(mktemp "$live/.PRP.XXXXXX") || return 0
        cp -p "$work/PRP.md" "$tmp" && mv -f "$tmp" "$live/PRP.md" || { rm -f "$tmp"; return 0; }
    fi
    mkdir -p "$live/supervisor" || return 0
    rm -f "$live/supervisor/preflight-defects.md"
    for f in "$work"/supervisor/preflight-*(N.); do
        mv -f "$f" "$live/supervisor/"
    done
    mv -f "$work/.preflight.sha" "$live/" || return 0
}

# Lightweight preflight of an implementation plan, run right after research:
# deterministic file-existence scan + one bounded agent pass over the PRP.
# Defects go back to the research session for correction, up to
# PREFLIGHT_FIX_MAX rounds; what cannot be corrected is recorded in
# <item>/supervisor/preflight-defects.md and handed to the implementer as
# context. Never blocks for a missing formal format or missing tests, and an
# unavailable preflight agent is a warning, not a failure.
# Runs ONLY in a separate worker after background research, never inline in
# the research chain or on the main path. Only timely results are used.
# Returns 0 or 130 (pipeline shutdown).
# Usage: prd_plan_preflight <id> <dirname> <title> <description> [<research-session>]
# <research-session> is the session that wrote the PRP and receives the
# correction rounds. It defaults to the serial research session name
# (prd-prp-<item>); the chain passes its own (prd-research-<item>) so the
# corrections resume the agent that actually wrote the plan.
prd_plan_preflight() {
    local id=$1 dirname=$2 title=$3 desc=$4
    [[ "$PREFLIGHT" == "true" && -f "$dirname/PRP.md" ]] || return 0
    local stamp="$dirname/.preflight.sha" cur sdir="$dirname/supervisor" vf
    cur=$(prd_prp_sha "$dirname")
    [[ -n "$cur" && "$(cat "$stamp" 2>/dev/null)" == "$cur" ]] && return 0
    mkdir -p "$sdir"
    rm -f "$sdir/preflight-defects.md"
    vf="$sdir/preflight-verdict.json"
    local missing round=0 out v defects fix_prompt rc sid="${5:-prd-prp-$(basename "$dirname")}"
    missing=$(_prd_preflight_missing_paths "$dirname/PRP.md")
    print -P "%F{cyan}[PREFLIGHT]%f $id: checking the plan after research (correction rounds available: $PREFLIGHT_FIX_MAX)..."
    while (( round <= PREFLIGHT_FIX_MAX )); do
        [[ -n "$preflight_claim" && ( -e "$preflight_claim" || ! -d "$dirname" ) ]] && return 0
        rm -f "$vf"
        out=$(mktemp -t prd-preflight.XXXXXX)
        PRD_PANE_LABEL="preflight $id" PRD_PANE_JSON=1 PI_AGENT_TIMEOUT="$PREFLIGHT_TIMEOUT" \
            run_with_retry_stdin "$(_prd_preflight_prompt "$id" "$dirname" "$title" "$desc" "$missing" "$vf")" \
            ${PREFLIGHT_AGENT:-$AGENT} --no-session > "$out" 2>&1
        if [[ "$SHUTDOWN_REQUESTED" == "true" ]]; then
            rm -f "$out" "$vf"
            return 130
        fi
        if [[ -n "$preflight_claim" && ( -e "$preflight_claim" || ! -d "$dirname" ) ]]; then
            rm -f "$out" "$vf"
            return 0
        fi
        v=$(jq -r '.result // ""' "$vf" 2>/dev/null)
        if [[ -z "$v" ]]; then
            # No (valid) file: tolerate the verdict in the reply itself.
            if grep -qiE '[\\"]*result[\\"]*[[:space:]]*:[[:space:]]*[\\"]*defects' "$out" 2>/dev/null; then
                v=defects
            elif grep -qiE '[\\"]*result[\\"]*[[:space:]]*:[[:space:]]*[\\"]*(ok|success)' "$out" 2>/dev/null; then
                v=ok
            else
                v=$(verify_verdict_scan "$out" 2>/dev/null) || v=""
                [[ "$v" == success ]] && v=ok
                [[ "$v" == issue ]] && v=defects
            fi
        fi
        case $v in
            ok|success)
                print -P "%F{green}[PREFLIGHT]%f $id: the plan looks implementable."
                print -r -- "$cur" > "$stamp"
                rm -f "$out" "$vf"
                return 0 ;;
            defects)
                defects=$(jq -r '.defects[]? | "- [\(.kind // "defect")] \(.detail // .)\(if .fix then " — fix: \(.fix)" else "" end)"' "$vf" 2>/dev/null)
                [[ -z "$defects" ]] && defects=$(sed -n '/"defects"/,$p' "$out" 2>/dev/null | head -40)
                if (( round >= PREFLIGHT_FIX_MAX )); then
                    print -P "%F{yellow}[PREFLIGHT]%f $id: plan defects remain after $PREFLIGHT_FIX_MAX correction round(s) — implementation proceeds with them recorded as context for the implementer:"
                    print -r -- "$defects" | sed 's/^/    /'
                    { print -r -- "# Plan defects the preflight could not get corrected (verify before relying on the PRP)"; print -r -- ""; print -r -- "$defects"; } > "$sdir/preflight-defects.md"
                    break
                fi
                (( round++ ))
                print -P "%F{yellow}[PREFLIGHT]%f $id: plan defects — sending the PRP back to research for correction (round $round/$PREFLIGHT_FIX_MAX):"
                print -r -- "$defects" | sed 's/^/    /'
                fix_prompt="The pipeline's plan preflight found defects in your PRP for $id — $title. Work ONLY on this private review copy: $dirname/PRP.md. Never edit the original plan in the project, even if earlier instructions named it.

$defects

Amend the review copy in place so every defect is resolved: fix paths, add the missing task or an explicit scope note, make each acceptance check able to fail, remove template placeholders. Keep everything else as it is. Do not touch any other file; never modify tasks.json, the PRD, or anything else under plan/ other than this PRP. When the PRP is corrected, reply with {\"result\":\"success\"}."
                # Not muted: the correction round is logged so the operator can
                # see that research was resumed and what it did.
                PRD_PANE_LABEL="preflight fix $id" PRD_PANE_SESSION="$sid" run_with_retry $AGENT --session-id "$sid" -p "$fix_prompt" < /dev/null > "$sdir/preflight-fix-round$round.log" 2>&1
                rc=$?
                if [[ "$SHUTDOWN_REQUESTED" == "true" ]]; then
                    rm -f "$out" "$vf"
                    return 130
                fi
                print -P "%F{cyan}[PREFLIGHT]%f $id: research session $sid handled round $round (exit $rc) — log: $sdir/preflight-fix-round$round.log"
                cur=$(prd_prp_sha "$dirname")   # the PRP changed: re-check
                missing=$(_prd_preflight_missing_paths "$dirname/PRP.md") ;;
            *)
                print -P "%F{yellow}[PREFLIGHT]%f $id: the preflight produced no verdict (agent error or timeout) — implementation proceeds; nothing was verified about the plan."
                print -r -- "$cur" > "$stamp"
                rm -f "$out" "$vf"
                return 0 ;;
        esac
        rm -f "$out" "$vf"
    done
    print -r -- "$cur" > "$stamp"
    return 0
}

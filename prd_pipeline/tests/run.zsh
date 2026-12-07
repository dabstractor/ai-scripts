#!/usr/bin/env zsh
# Run every test suite of the pipeline (no agents, no network):
#   1. prd-checks runner tests        (python unittest)
#   2. check-gate.zsh orchestration   (stubbed agents, real runner, temp git repo)
#   3. end-to-end smoke               (the REAL run-prd.sh with stub agents; skipped
#                                      when tsk/mdsel are not installed)
#   4. re-breakdown + schema gate     (extracted functions, then the REAL script)
# Usage: zsh -f tests/run.zsh
setopt pipefail
cd "${0:A:h:h}"
rc=0
print -r -- "== runner tests (tests/test_prd_checks.py) =="
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest tests.test_prd_checks 2>&1 | tail -3 || rc=1
print -r -- "== PRD substance (tests/test_prd_substance.py: formatting is always OK, substance is not) =="
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest tests.test_prd_substance 2>&1 | tail -3 || rc=1
print -r -- "== supervisor toolbox (tests/test_prd_sv.py) =="
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest tests.test_prd_sv 2>&1 | tail -3 || rc=1
print -r -- "== harness pane routing (tests/test_prd_pane.py) =="
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest tests.test_prd_pane || rc=1
print -r -- "== agent specs, incl. child runs (tests/agent-config.zsh) =="
zsh -f tests/agent-config.zsh 2>&1 | tail -1 | grep -q 'all tests passed' && print -r -- "agent-config: all tests passed" || { print -r -- "FAIL: agent-config"; rc=1; }
print -r -- "== orchestration tests (tests/check-gate.zsh) =="
zsh -f tests/check-gate.zsh 2>&1 | grep -E '^(FAIL|check-gate)' || rc=1
print -r -- "== restore_tasks_json clobber regression (tests/restore-clobber.zsh) =="
zsh -f tests/restore-clobber.zsh 2>&1 | grep -E '^(ok|FAIL|restore-clobber)' || rc=1
print -r -- "== escalation across restarts (tests/escalation-resume.zsh) =="
zsh -f tests/escalation-resume.zsh 2>&1 | grep -E '^(ok|FAIL|escalation-resume)' || rc=1
print -r -- "== forced exit regression (tests/forced-exit.zsh) =="
zsh -f tests/forced-exit.zsh 2>&1 | grep -E '^(ok|FAIL|forced-exit)' || rc=1
print -r -- "== mid-session re-breakdown + schema gate (tests/rebreakdown.zsh) =="
zsh -f tests/rebreakdown.zsh 2>&1 | grep -E '^(ok|FAIL|rebreakdown)' || rc=1
print -r -- "== checkpoints: no long agent stage paid for twice (tests/checkpoint-resume.zsh) =="
zsh -f tests/checkpoint-resume.zsh 2>&1 | grep -E '^(ok|FAIL|checkpoint-resume)' || rc=1
print -r -- "== end-to-end smoke (tests/smoke-e2e.zsh) =="
zsh -f tests/smoke-e2e.zsh 2>&1 | grep -E '^(ok|FAIL|smoke)' || rc=1
print -r -- ""
(( rc == 0 )) && print -r -- "all test suites passed" || print -r -- "TEST SUITES FAILED"
exit $rc

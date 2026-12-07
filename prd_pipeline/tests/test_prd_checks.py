"""Runner tests for prd-checks (standard library only; no agents, no network).

Run:  PYTHONDONTWRITEBYTECODE=1 python3 -m unittest tests.test_prd_checks -v   (or tests/run.zsh)
"""
import json
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest
import uuid

HERE = os.path.dirname(os.path.abspath(__file__))
RUNNER = os.path.join(os.path.dirname(HERE), "prd-checks")


def write_config(root, checks, policy=None):
    config = {"version": 1, "checks": checks}
    if policy:
        config["policy"] = policy
    path = os.path.join(root, "checks.json")
    with open(path, "w") as fh:
        json.dump(config, fh)
    return path


class RunnerCase(unittest.TestCase):
    def setUp(self):
        self.root = tempfile.mkdtemp(prefix="prd-checks-test-")
        self.ledger = os.path.join(self.root, "ledger.jsonl")
        self.logs = os.path.join(self.root, "logs")
        self.tag = "t" + uuid.uuid4().hex[:10]

    def tearDown(self):
        # A runner that was SIGKILLed cannot reap its own child: clean up here.
        subprocess.run(["pkill", "-f", self.tag], capture_output=True)
        shutil.rmtree(self.root, ignore_errors=True)

    def sleeper(self, seconds=30, retry_max=None, timeout=None):
        """A check command that just sleeps; unique per test (pgrep-able via self.tag)."""
        check = {"name": "sleepy", "command": 'exec -a "sleepy-%s" sleep %d' % (self.tag, seconds)}
        if retry_max is not None:
            check["retry_max"] = retry_max
        if timeout is not None:
            check["timeout"] = timeout
        return write_config(self.root, [check])

    def pids(self):
        out = subprocess.run(["pgrep", "-f", self.tag], capture_output=True, text=True)
        return [int(p) for p in out.stdout.split()]

    def spawn(self, config, result_path, *extra, item="P1", stage="subtask"):
        return subprocess.Popen(
            [sys.executable, RUNNER, "run", "--config", config, "--stage", stage, "--item", item,
             "--ledger", self.ledger, "--result", result_path, "--logs", self.logs, "--quiet", *extra],
            cwd=self.root, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def run_cmd(self, *args, timeout=60):
        return subprocess.run([sys.executable, RUNNER, *args], capture_output=True, text=True,
                              timeout=timeout, cwd=self.root)

    def result(self, name="result.json"):
        with open(os.path.join(self.root, name)) as fh:
            return json.load(fh)

    def records(self):
        if not os.path.exists(self.ledger):
            return []
        with open(self.ledger) as fh:
            return [json.loads(line) for line in fh if line.strip()]

    def run_checks(self, config, stage="subtask", item="P1.M1.T1.S1", extra=(), name="result.json"):
        rc = self.run_cmd("run", "--config", config, "--stage", stage, "--item", item,
                          "--ledger", self.ledger, "--result", os.path.join(self.root, name),
                          "--logs", self.logs, "--quiet", "--timeout", "2", "--kill-after", "1",
                          "--retry-max", "1", *extra)
        return rc, self.result(name) if rc.returncode != 3 else None


class Lifecycle(RunnerCase):
    def test_check_survives_agent_exit(self):
        """A one-shot launcher (the agent) exits while its check is still
        running: the check still completes and is recorded with a real exit."""
        config = write_config(self.root, [{"name": "slow", "command": "sleep 1; echo done > out.txt"}])
        result_path = os.path.join(self.root, "r.json")
        # The "agent" starts the runner detached (new session), then exits at once.
        agent = subprocess.Popen(
            [sys.executable, RUNNER, "run", "--config", config, "--stage", "subtask",
             "--item", "P1", "--ledger", self.ledger, "--result", result_path,
             "--logs", self.logs, "--quiet"], cwd=self.root, start_new_session=True,
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        agent.wait(timeout=10)
        self.assertEqual(agent.returncode, 0, "launcher must be able to exit before the check ends")
        deadline = time.time() + 30
        while time.time() < deadline and not os.path.exists(result_path + ".tmp") and not (
                os.path.exists(result_path) and self.result("r.json")["outcome"] != "running"):
            time.sleep(0.1)
        while time.time() < deadline and self.result("r.json")["outcome"] == "running":
            time.sleep(0.1)
        result = self.result("r.json")
        self.assertEqual(result["outcome"], "passed")
        self.assertEqual(result["checks"][0]["exit_code"], 0)
        self.assertTrue(os.path.exists(os.path.join(self.root, "out.txt")))
        self.assertEqual(self.records()[0]["outcome"], "passed")

    def test_launch_receipt_is_not_evidence(self):
        """A runner killed while a check runs leaves outcome=running, never passed,
        and the ledger has nothing for the check (so the gate sees it unverified)."""
        config = self.sleeper()
        result_path = os.path.join(self.root, "r.json")
        proc = self.spawn(config, result_path)
        deadline = time.time() + 20
        while time.time() < deadline and not self.pids():
            time.sleep(0.05)
        proc.kill()
        proc.wait(timeout=10)
        self.assertEqual(self.result("r.json")["outcome"], "running")
        self.assertEqual(self.records(), [])
        # The orphaned check dies with its runner (parent-death signal on Linux).
        deadline = time.time() + 5
        while time.time() < deadline and self.pids():
            time.sleep(0.1)
        self.assertEqual(self.pids(), [])

    def test_failure_then_successful_retry(self):
        """An ordinary failure is NOT retried by the runner (it is a code
        failure for the fix loop); after a fix the same check passes and the
        ledger keeps both records."""
        flag = os.path.join(self.root, "fixed")
        config = write_config(self.root, [
            {"name": "unit", "command": "test -f %s" % flag},
            {"name": "lint", "command": "true"}])
        rc, result = self.run_checks(config)
        self.assertEqual(rc.returncode, 1)
        self.assertEqual(result["outcome"], "failed")
        self.assertEqual(result["checks"][0]["attempts"], 1, "a failure must not be retried")
        self.assertEqual(result["failed"], ["unit"])
        self.assertEqual(result["blockers"][0]["command"], "test -f %s" % flag)
        open(flag, "w").close()
        rc, result = self.run_checks(config, name="r2.json")
        self.assertEqual(rc.returncode, 0)
        self.assertEqual(result["outcome"], "passed")
        self.assertTrue(result["verified"])
        self.assertEqual([r["outcome"] for r in self.records() if r["check"] == "unit"],
                         ["failed", "passed"])

    def test_timeout_is_retried_within_budget_then_unverified(self):
        config = self.sleeper(timeout=1, retry_max=1)
        started = time.time()
        rc, result = self.run_checks(config)
        self.assertEqual(rc.returncode, 2)
        self.assertEqual(result["outcome"], "interrupted")
        self.assertEqual(result["checks"][0]["outcome"], "timeout")
        self.assertEqual(result["checks"][0]["attempts"], 2)
        self.assertEqual(result["interrupted"], ["sleepy"])
        self.assertLess(time.time() - started, 20)
        # The whole process group is gone: no orphaned sleep.
        self.assertEqual(self.pids(), [])

    def test_timeout_once_then_passes(self):
        """A transient interruption is recoverable: the retry passes."""
        marker = os.path.join(self.root, "attempt")
        config = write_config(self.root, [
            {"name": "flaky", "timeout": 1, "retry_max": 1, "command":
             "if [ ! -f %s ]; then touch %s; sleep 30; fi; echo ok" % (marker, marker)}])
        rc, result = self.run_checks(config)
        self.assertEqual(rc.returncode, 0)
        self.assertEqual(result["checks"][0]["outcome"], "passed")
        self.assertEqual(result["checks"][0]["attempts"], 2)
        self.assertEqual([a["outcome"] for a in result["checks"][0]["attempts_detail"]],
                         ["timeout", "passed"])

    def test_cancellation_is_not_a_code_failure(self):
        """SIGTERM to the runner (pipeline shutdown) cancels the running check,
        kills it, records `cancelled` and exits 130 - never `failed`."""
        config = self.sleeper()
        result_path = os.path.join(self.root, "r.json")
        proc = self.spawn(config, result_path, "--timeout", "0")
        deadline = time.time() + 20
        while time.time() < deadline and not self.pids():
            time.sleep(0.05)
        proc.send_signal(signal.SIGTERM)
        proc.wait(timeout=10)
        self.assertEqual(proc.returncode, 130)
        result = self.result("r.json")
        self.assertEqual(result["outcome"], "cancelled")
        self.assertEqual(result["checks"][0]["outcome"], "cancelled")
        self.assertEqual(result["failed"], [])
        self.assertEqual(self.pids(), [], "the cancelled check must be killed")

    def test_external_kill_is_an_interruption_not_a_code_failure(self):
        """A check killed by something other than the runner's own shutdown is an
        interruption (outcome `timeout`, retried within budget), never `failed`."""
        config = self.sleeper(retry_max=0)
        result_path = os.path.join(self.root, "r.json")
        proc = self.spawn(config, result_path)
        deadline = time.time() + 20
        while time.time() < deadline and not self.pids():
            time.sleep(0.05)
        os.kill(self.pids()[0], signal.SIGKILL)
        proc.wait(timeout=10)
        self.assertEqual(proc.returncode, 2)
        result = self.result("r.json")
        self.assertEqual(result["outcome"], "interrupted")
        self.assertEqual(result["checks"][0]["outcome"], "timeout")
        self.assertEqual(result["checks"][0]["exit_code"], -9)
        self.assertEqual(result["failed"], [])

    def test_make_wrapped_signal_is_an_interruption_not_a_code_failure(self):
        """`make check` whose recipe is SIGTERM'd exits 2 with \"Error 143\" in
        its log: an interruption (retried), never `failed`. Regression: this
        was recorded `failed` and sent the item to the fix loop."""
        marker = os.path.join(self.root, "attempt")
        config = write_config(self.root, [
            {"name": "gate", "retry_max": 1, "command":
             "if [ ! -f %s ]; then touch %s; echo 'Checking... (output pending)'; "
             "echo 'make: *** [Makefile:297: check] Error 143'; exit 2; fi" % (marker, marker)}])
        rc, result = self.run_checks(config)
        self.assertEqual(rc.returncode, 0)
        self.assertEqual(result["checks"][0]["outcome"], "passed")
        self.assertEqual(result["checks"][0]["attempts"], 2)
        self.assertEqual([a["outcome"] for a in result["checks"][0]["attempts_detail"]],
                         ["timeout", "passed"])
        self.assertIn("killed by signal 15", result["checks"][0]["attempts_detail"][0]["reason"])

    def test_shell_reexited_signal_is_an_interruption(self):
        """bash re-exits a SIGTERM'd foreground child as 143: same treatment."""
        marker = os.path.join(self.root, "attempt")
        config = write_config(self.root, [
            {"name": "gate", "retry_max": 1, "command":
             "if [ ! -f %s ]; then touch %s; exit 143; fi" % (marker, marker)}])
        rc, result = self.run_checks(config)
        self.assertEqual(rc.returncode, 0)
        self.assertEqual(result["checks"][0]["outcome"], "passed")
        self.assertEqual(result["checks"][0]["attempts"], 2)

    def test_plain_make_exit_2_stays_a_code_failure(self):
        """make's exit 2 for an ordinary recipe failure is not mistaken for a kill."""
        config = write_config(self.root, [
            {"name": "gate", "command": "echo 'make: *** [Makefile:1: x] Error 1'; exit 2"}])
        rc, result = self.run_checks(config)
        self.assertEqual(rc.returncode, 1)
        self.assertEqual(result["outcome"], "failed")
        self.assertEqual(result["checks"][0]["outcome"], "failed")
        self.assertEqual(result["checks"][0]["attempts"], 1)


class NoChecks(RunnerCase):
    def test_no_configured_checks_is_not_run_and_not_a_pass(self):
        rc, result = self.run_checks(os.path.join(self.root, "missing.json"))
        self.assertEqual(rc.returncode, 0, "no checks must not escalate by itself")
        self.assertEqual(result["outcome"], "not_run")
        self.assertFalse(result["verified"])
        self.assertIn("nothing was verified", result["note"])
        self.assertEqual(result["checks"], [])
        gate = self.run_cmd("gate", "--config", os.path.join(self.root, "missing.json"),
                            "--ledger", self.ledger, "--result", os.path.join(self.root, "g.json"),
                            "--logs", self.logs, "--quiet")
        self.assertEqual(gate.returncode, 0)
        self.assertEqual(self.result("g.json")["release"], "ok")
        self.assertEqual(self.result("g.json")["outcome"], "not_run")
        report = self.run_cmd("report", "--ledger", self.ledger, "--json")
        self.assertEqual(json.loads(report.stdout)["ran"], [])


class Deferral(RunnerCase):
    def config(self, e2e_command):
        return write_config(self.root, [
            {"name": "typecheck", "command": "true"},
            {"name": "e2e", "command": e2e_command, "stage": "final"}])

    def test_deferred_required_check_fails_at_final_gate(self):
        config = self.config("echo 'e2e: 2 scenarios failed' >&2; exit 1")
        rc, result = self.run_checks(config)
        self.assertEqual(rc.returncode, 0)
        self.assertEqual(result["deferred"], ["e2e"], "a final-stage check is deferred, not skipped silently")
        self.assertEqual(result["checks"][1]["reason"], "stage_final")
        gate = self.run_cmd("gate", "--config", config, "--ledger", self.ledger,
                            "--result", os.path.join(self.root, "g.json"), "--logs", self.logs,
                            "--summary-md", os.path.join(self.root, "g.md"), "--quiet")
        self.assertEqual(gate.returncode, 1, "a failed required final check blocks the release")
        final = self.result("g.json")
        self.assertEqual(final["release"], "blocked")
        self.assertEqual(final["failed"], ["e2e"])
        self.assertEqual(final["deferred_from_ledger"], ["e2e"])
        self.assertEqual(final["blockers"][0]["command"], "echo 'e2e: 2 scenarios failed' >&2; exit 1")
        self.assertIn("e2e: 2 scenarios failed", final["blockers"][0]["tail"])
        with open(os.path.join(self.root, "g.md")) as fh:
            self.assertIn("Release:** blocked", fh.read())
        report = json.loads(self.run_cmd("report", "--ledger", self.ledger, "--json").stdout)
        self.assertEqual(report["latest"]["e2e"], "failed")

    def test_deferred_check_passing_at_gate_releases(self):
        config = self.config("true")
        self.run_checks(config)
        gate = self.run_cmd("gate", "--config", config, "--ledger", self.ledger,
                            "--result", os.path.join(self.root, "g.json"), "--logs", self.logs, "--quiet")
        self.assertEqual(gate.returncode, 0)
        self.assertEqual(self.result("g.json")["release"], "ok")
        self.assertEqual(self.result("g.json")["unverified"], [])

    def test_unverified_required_check_blocks_the_gate(self):
        """A required check that timed out at an item and never completed
        afterwards stays unverified and blocks the release."""
        config = self.sleeper(timeout=1, retry_max=0)
        rc, _ = self.run_checks(config)
        self.assertEqual(rc.returncode, 2)
        gate = self.run_cmd("gate", "--config", config, "--ledger", self.ledger,
                            "--result", os.path.join(self.root, "g.json"), "--logs", self.logs, "--quiet")
        self.assertEqual(gate.returncode, 2)
        final = self.result("g.json")
        self.assertEqual(final["release"], "blocked")
        self.assertEqual(final["unverified"], ["sleepy"])

    def test_opt_in_deferral_by_name_without_changing_default_policy(self):
        config = write_config(self.root, [{"name": "heavy", "command": "true"}])
        rc, result = self.run_checks(config, extra=["--defer", "heavy"])
        self.assertEqual(rc.returncode, 0)
        self.assertEqual(result["deferred"], ["heavy"])
        self.assertEqual(result["checks"][0]["reason"], "policy")
        gate = self.run_cmd("gate", "--config", config, "--ledger", self.ledger,
                            "--result", os.path.join(self.root, "g.json"), "--logs", self.logs, "--quiet")
        self.assertEqual(gate.returncode, 0)
        self.assertEqual(self.result("g.json")["checks"][0]["name"], "heavy")

    def test_optional_failure_never_blocks(self):
        config = write_config(self.root, [{"name": "lint", "command": "exit 3", "required": False},
                                           {"name": "unit", "command": "true"}])
        rc, result = self.run_checks(config)
        self.assertEqual(rc.returncode, 0)
        self.assertEqual(result["outcome"], "passed")
        self.assertEqual(result["optional_failed"], ["lint"])


class Selection(RunnerCase):
    def config(self, e2e_command):
        return write_config(self.root, [
            {"name": "typecheck", "command": "true"},
            {"name": "e2e", "command": e2e_command, "stage": "final"}])

    def test_paths_scope_the_check_to_the_changed_contract(self):
        config = write_config(self.root, [
            {"name": "api", "command": "true", "paths": ["api/**"]},
            {"name": "web", "command": "true", "paths": ["*.ts"]},
            {"name": "all", "command": "true"}])
        changed = os.path.join(self.root, "changed.txt")
        with open(changed, "w") as fh:
            fh.write("api/src/x.py\nsrc/deep/a.ts\n")
        rc, result = self.run_checks(config, extra=["--changed", changed])
        self.assertEqual(rc.returncode, 0)
        outcomes = {c["name"]: c["outcome"] for c in result["checks"]}
        self.assertEqual(outcomes, {"api": "passed", "web": "passed", "all": "passed"})
        with open(changed, "w") as fh:
            fh.write("docs/README.md\n")
        rc, result = self.run_checks(config, extra=["--changed", changed], name="r2.json")
        outcomes = {c["name"]: (c["outcome"], c["reason"]) for c in result["checks"]}
        self.assertEqual(outcomes["api"], ("not_run", "no_matching_changes"))
        self.assertEqual(outcomes["web"], ("not_run", "no_matching_changes"))
        self.assertEqual(outcomes["all"][0], "passed")
        gate = self.run_cmd("gate", "--config", config, "--ledger", self.ledger,
                            "--result", os.path.join(self.root, "g.json"), "--logs", self.logs, "--quiet")
        self.assertEqual(gate.returncode, 0, "a path-scoped check that had nothing to check is not unverified")

    def test_plan_lists_the_resolved_policy(self):
        config = self.config("true")
        out = self.run_cmd("plan", "--config", config, "--json")
        plan = json.loads(out.stdout)
        self.assertEqual([c["disposition"] for c in plan["checks"]], ["run", "deferred"])

    def test_invalid_config_is_a_configuration_error(self):
        for bad in ({"checks": {"name": "x"}}, {"checks": [{"name": "x"}]},
                    {"checks": [{"name": "x", "command": "true"}, {"name": "x", "command": "true"}]},
                    {"checks": [{"name": "bad name", "command": "true"}]},
                    {"checks": [{"name": "x", "command": "true", "stage": "later"}]},
                    {"version": 2}):
            path = os.path.join(self.root, "bad.json")
            with open(path, "w") as fh:
                json.dump(bad, fh)
            rc, result = self.run_checks(path, name="bad-result.json")
            self.assertEqual(rc.returncode, 3, bad)
            self.assertIn("prd-checks:", rc.stderr)
            self.assertNotEqual(os.path.exists(os.path.join(self.root, "bad-result.json")), True)


if __name__ == "__main__":
    unittest.main()

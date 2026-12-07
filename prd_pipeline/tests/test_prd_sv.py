"""Tests for prd-sv agent targeting and item inference."""
import importlib.machinery
import importlib.util
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

SCRIPT = Path(__file__).resolve().parent.parent / "prd-sv"
loader = importlib.machinery.SourceFileLoader("prd_sv", str(SCRIPT))
spec = importlib.util.spec_from_loader(loader.name, loader)
mod = importlib.util.module_from_spec(spec)
loader.exec_module(mod)


class RegistryDiscoveryTests(unittest.TestCase):
    def test_latest_bugfix_registry_beats_parent_registry_and_directory_mtime(self):
        with tempfile.TemporaryDirectory() as td, mock.patch.dict(os.environ):
            plan = Path(td) / ".plan-files"
            parent = plan / "002_parent"
            bugfix = parent / "bugfix" / "001_active"
            parent_agents = parent / "agents"
            bugfix_agents = bugfix / "agents"
            parent_agents.mkdir(parents=True)
            bugfix_agents.mkdir(parents=True)
            parent_file = parent_agents / "impl-parent.json"
            bugfix_file = bugfix_agents / "impl-active.json"
            parent_file.write_text("{}")
            bugfix_file.write_text("{}")
            os.environ["PLAN_DIR"] = str(plan)
            os.environ.pop("PRD_SV_SESSION_DIR", None)
            os.utime(parent_file, (100, 100))
            os.utime(bugfix_file, (300, 300))
            # A parent directory touched later must not hide the active child.
            os.utime(bugfix, (200, 200))
            os.utime(parent, (500, 500))
            self.assertEqual(mod.registry_dir(), str(bugfix_agents))

    def test_explicit_session_directory_still_wins(self):
        with tempfile.TemporaryDirectory() as td, mock.patch.dict(os.environ):
            chosen = Path(td) / "chosen"
            os.environ["PRD_SV_SESSION_DIR"] = str(chosen)
            self.assertEqual(mod.registry_dir(), str(chosen / "agents"))


class FindEntryTests(unittest.TestCase):
    def setUp(self):
        self.old_entries = mod.registry_entries
        self.old_pids = mod.tagged_pids
        self.entries = []
        self.running = set()
        mod.registry_entries = lambda: self.entries
        mod.tagged_pids = lambda tag: [123] if tag in self.running else []

    def tearDown(self):
        mod.registry_entries = self.old_entries
        mod.tagged_pids = self.old_pids

    def add(self, item, running=False, role="impl", started=1):
        entry = {"role": role, "item": item, "key": item.replace(".", ""),
                 "tag": "tag-" + item, "started": started}
        self.entries.append(entry)
        if running:
            self.running.add(entry["tag"])
        return entry

    def test_sole_running_agent_is_inferred(self):
        expected = self.add("P1.M1.T1.S1", running=True)
        self.assertIs(mod.find_entry("impl", None, live_only=True), expected)

    def test_one_running_agent_wins_over_stopped_registrations(self):
        self.add("P1.M1.T1.S1")
        expected = self.add("P1.M1.T2.S1", running=True, started=2)
        self.assertIs(mod.find_entry("impl", None, live_only=True), expected)

    def test_multiple_running_agents_require_an_item(self):
        self.add("P1.M1.T1.S1", running=True)
        self.add("P1.M1.T2.S1", running=True)
        with self.assertRaises(SystemExit) as raised:
            mod.find_entry("impl", None, live_only=True)
        self.assertEqual(raised.exception.code, 2)

    def test_explicit_item_works_with_multiple_running_agents(self):
        self.add("P1.M1.T1.S1", running=True)
        expected = self.add("P1.M1.T2.S1", running=True, started=2)
        self.assertIs(mod.find_entry("impl", "P1.M1.T2.S1", live_only=True), expected)

    def test_ask_can_infer_sole_stopped_registration(self):
        expected = self.add("P1.M1.T1.S1")
        self.assertIs(mod.find_entry("impl", None), expected)

    def test_say_does_not_infer_a_stopped_agent(self):
        self.add("P1.M1.T1.S1")
        with self.assertRaises(SystemExit) as raised:
            mod.find_entry("impl", None, live_only=True)
        self.assertEqual(raised.exception.code, 3)

    def test_several_stopped_registrations_require_an_item(self):
        self.add("P1.M1.T1.S1")
        self.add("P1.M1.T2.S1")
        with self.assertRaises(SystemExit) as raised:
            mod.find_entry("impl", None)
        self.assertEqual(raised.exception.code, 2)


if __name__ == "__main__":
    unittest.main()

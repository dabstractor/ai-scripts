"""Local fixtures for the embedded pane viewer and its shell routing."""

import contextlib
import hashlib
import io
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
SCRIPT = (ROOT / "run-prd.sh").read_text()
VIEWER = {}
exec(SCRIPT.split("<<'PRD_PANE_VIEWER_EOF'\n", 1)[1].split("\nPRD_PANE_VIEWER_EOF", 1)[0], VIEWER)


def shell_function(name):
    return re.search(r"^" + name + r"\(\) \{\n.*?^\}", SCRIPT, re.M | re.S)[0]


class PaneTests(unittest.TestCase):
    def test_render_pi_and_claude_events(self):
        events = [
            {"type": "message_end", "message": {"role": "assistant", "content": [
                {"type": "text", "text": "Pi reply"}]}},
            {"type": "assistant", "message": {"content": [
                {"type": "thinking", "thinking": "Claude thinking"},
                {"type": "tool_use", "name": "Read", "input": {"file_path": "src.py"}},
                {"type": "text", "text": "Claude reply"}]}},
            {"type": "user", "message": {"content": [
                {"type": "tool_result", "content": "Read failed", "is_error": True}]}},
            {"type": "result", "is_error": True, "errors": ["stream failed"]},
        ]
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            for event in events:
                VIEWER["handle_line"](json.dumps(event))
        for text in ("Pi reply", "Claude thinking", "Read file_path=src.py", "Claude reply",
                     "✗", "Read failed", "stream failed"):
            self.assertIn(text, buf.getvalue())

    def test_resume_uses_launch_offset_and_waits_for_complete_line(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp, "session.jsonl")
            history = b"old transcript\n"
            path.write_bytes(history + b"new transcript\npartial UTF-8: \xc3")
            follower = VIEWER["Follower"](path, seek_end=False, start_offset=len(history))
            try:
                self.assertEqual(follower.poll(), ["new transcript"])
                self.assertEqual(follower.poll(), [])
                with path.open("ab") as f:
                    f.write(b"\xa9\n")
                self.assertEqual(follower.poll(), ["partial UTF-8: é"])
            finally:
                follower.f.close()

    def zsh(self, body, tmp):
        return subprocess.run(
            ["zsh", "-fc", 'source "$1/agent-config.zsh"\n' + body, "test", str(ROOT)],
            cwd=tmp, env={**os.environ, "HOME": str(tmp)}, text=True,
            check=True, capture_output=True,
        ).stdout

    def test_named_panes_use_expected_path_even_for_profile(self):
        with tempfile.TemporaryDirectory() as tmp:
            slug = re.sub(r"[^A-Za-z0-9]", "-", tmp)
            h = hashlib.md5(f"{tmp}:stage-test".encode()).hexdigest()
            name = f"{h[:8]}-{h[8:12]}-4{h[13:16]}-8{h[17:20]}-{h[20:]}.jsonl"
            path = Path(tmp, ".claude", "projects", slug, name)
            path.parent.mkdir(parents=True)
            path.write_bytes(b"history\n")
            stdout = self.zsh(shell_function("prd_pane_open") + r'''
                cco() { return 99; }
                RESEARCH_AGENT='PI_THINKING=high cco'
                _prd_configure_agent RESEARCH_AGENT || exit 1
                prd_pane_enabled() { return 0; }
                _prd_sync_window() { :; }
                prd_pane_borders_on() { :; }
                prd_pane_relayout() { :; }
                _pi_sessions_dir() { print -r -- /pi/sessions; }
                tmux() {
                    if [[ "$1" == split-window ]]; then
                        print -r -- "${@[-1]}" >> pane-commands
                        print -r -- %2
                    fi
                }
                prd_pane_open research stage-test "$RESEARCH_AGENT" >/dev/null || exit 1
                prd_pane_open impl pi-test piz >/dev/null || exit 1
                print -r -- "$(<pane-commands)"
            ''', tmp)
            self.assertIn(f"--session-file {path} --start-offset 8", stdout)
            self.assertIn("--sessions-dir /pi/sessions --session-id pi-test", stdout)

    def test_sessionless_stream_flags_follow_agent(self):
        with tempfile.TemporaryDirectory() as tmp:
            stdout = self.zsh(shell_function("run_with_retry_stdin") + r'''
                prd_pane_open() { PRD_PANE_LOG="$PWD/mock-log"; }
                prd_protect_snapshot() { :; }
                prd_protect_enforce() { :; }
                _run_with_retry_stdin_core() { print -r -- "${(j: :)@}"; }
                PRD_PANE_LABEL=fixer PRD_PANE_JSON=1 run_with_retry_stdin prompt ccs --no-session
                PRD_PANE_LABEL=validation PRD_PANE_JSON=1 run_with_retry_stdin prompt piz --no-session
                run_with_retry_stdin prompt ccs --no-session
            ''', tmp)
            self.assertEqual(stdout.splitlines(), [
                "prompt ccs --output-format=stream-json --verbose --no-session",
                "prompt piz --mode json --no-session",
                "prompt ccs --no-session",
            ])

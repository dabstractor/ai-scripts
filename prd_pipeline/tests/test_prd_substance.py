"""prd-substance.py — the ONE definition of "formatting only" for the PRD fence.

Formatting is ALWAYS OK: a formatter / quality-gate pass over the spec must never
read as a spec change. These tests pin both halves of that: formatter-style
rewrites compare EQUAL, and every kind of substantive change does not.
"""
import importlib.util
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent.parent / "prd-substance.py"
spec = importlib.util.spec_from_file_location("prd_substance", SCRIPT)
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
substance = mod.substance

SPEC = """---
title:   "Auth spec"
owner:   platform
---

Auth spec
=========

_Version_ 2.3 -- draft, see [the tracker](https://example.com/t).

Requirements
------------
The user **must** be able to sign in with an OIDC provider.
The session token expires after 15 minutes.

* Sign-in page
  + Email + password form
* Callback handling
  1. Validate the `state` parameter.
  1. Exchange the code for tokens.

Edge cases: an escaped \\* literal, snake_case_identifier, `a | b` in prose.

> Blockquote line one.
>lazy continuation.

| provider | timeout | notes |
|--|:-:|---:|
| google | 30s | default |

```python
def exchange(code):
    if not code:
        raise ValueError("no code")

    return tokens
```

***
End.
"""

# what a prettier / markdownlint --fix style pass does to SPEC (no content change)
FORMATTED = """---
title: "Auth spec",
owner: platform,
---

# Auth spec

_Version_ 2.3 -- draft, see [the tracker](https://example.com/t).

## Requirements

The user **must** be able to sign in with an OIDC provider.
The session token expires after 15 minutes.

- Sign-in page
  - Email + password form
- Callback handling
  1. Validate the `state` parameter.
  1. Exchange the code for tokens.

Edge cases: an escaped \\* literal, snake\\_case\\_identifier, `a | b` in prose.

> Blockquote line one.
> lazy continuation.

| provider | timeout |     notes |
| -------- | :-----: | -------: |
| google   |     30s |   default |

```python
def exchange(code):
    if not code:
        raise ValueError("no code")

    return tokens
```

---

End.
"""


def same(a: str, b: str) -> bool:
    return substance(a) == substance(b)


class FormattingOnly(unittest.TestCase):
    def assertSame(self, b, msg=None):
        self.assertTrue(same(SPEC, b), msg or "should be formatting-only")

    def test_formatter_style_pass(self):
        self.assertSame(FORMATTED, "ATX/setext, bullets, numbering, table padding, escapes, HR, front matter")

    def test_whitespace_and_line_endings(self):
        self.assertSame(SPEC.replace("\n", "\r\n"), "CRLF")
        self.assertSame(SPEC.rstrip("\n"), "final newline")
        self.assertSame("\n".join(l + "   " for l in SPEC.split("\n")), "trailing spaces")
        self.assertSame(SPEC.replace("* Sign-in page", "*   Sign-in   page"), "interior spaces")

    def test_soft_wrap_inside_paragraph(self):
        self.assertSame(SPEC.replace("The user **must** be able", "The user **must**\nbe able"))

    def test_table_edge_pipes_and_padding(self):
        rows = [l for l in SPEC.split("\n")]
        out = []
        for l in rows:
            if l.startswith("|"):
                l = l.strip("|").replace(" | ", "|")
            out.append(l)
        self.assertSame("\n".join(out))

    def test_heading_style_only(self):
        # setext H1 -> ATX H1 with trailing #s: style only. (## would be a LEVEL change - substantive.)
        self.assertSame(SPEC.replace("Auth spec\n=========", "# Auth spec ##"))

    def test_blank_lines_around_blocks(self):
        self.assertSame(SPEC.replace("***\nEnd.", "***\n\nEnd."), "blank line after a rule")
        self.assertSame(FORMATTED.replace("---\n\nEnd.", "---\nEnd."), "no blank line after a rule")


class Substantive(unittest.TestCase):
    def assertDifferent(self, b, msg=None):
        self.assertFalse(same(SPEC, b), msg or "should be substantive")

    def test_word_and_number(self):
        self.assertDifferent(SPEC.replace("15 minutes", "30 minutes"), "a number")
        self.assertDifferent(SPEC.replace("**must**", "**may**"), "must -> may")

    def test_heading_level(self):
        self.assertDifferent(FORMATTED.replace("## Requirements", "### Requirements"), "prd_selectors depend on levels")

    def test_emphasis_removed(self):
        self.assertDifferent(SPEC.replace("**must**", "must"))

    def test_list_item_and_table_row(self):
        self.assertDifferent(SPEC.replace("1. Exchange the code for tokens.", "1. Exchange the code and cache it."))
        self.assertDifferent(SPEC.replace("| google | 30s | default |\n", ""))
        self.assertDifferent(SPEC.replace("| google | 30s | default |", "| google | 30s |"), "a cell removed")

    def test_paragraph_split(self):
        self.assertDifferent(SPEC.replace("provider.\nThe session", "provider.\n\nThe session"))

    def test_code_and_links_and_front_matter(self):
        self.assertDifferent(SPEC.replace("return tokens", "return None"))
        self.assertDifferent(SPEC.replace("example.com/t", "evil.example/t"))
        self.assertDifferent(SPEC.replace("owner:   platform", "owner:   someone"))


class Cli(unittest.TestCase):
    def test_equal_exit_codes(self):
        with tempfile.NamedTemporaryFile("w", suffix=".md", delete=False) as f:
            f.write(FORMATTED)
            path = f.name
        try:
            r = subprocess.run([sys.executable, str(SCRIPT), "--equal", path], input=SPEC, text=True, capture_output=True)
            self.assertEqual(r.returncode, 0, r.stderr)
            r = subprocess.run([sys.executable, str(SCRIPT), "--equal", path], input=SPEC.replace("15", "30"), text=True, capture_output=True)
            self.assertEqual(r.returncode, 1, r.stderr)
            r = subprocess.run([sys.executable, str(SCRIPT), "--equal", "/nonexistent"], input=SPEC, text=True, capture_output=True)
            self.assertEqual(r.returncode, 2)
        finally:
            Path(path).unlink()

    def test_stdout_mode(self):
        r = subprocess.run([sys.executable, str(SCRIPT)], input=FORMATTED, text=True, capture_output=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(r.stdout, substance(SPEC))


if __name__ == "__main__":
    unittest.main()

#!/usr/bin/env python3
r"""prd-substance - print the SUBSTANCE of a Markdown document (stdin -> stdout).

The ONE definition of "formatting only" for every layer of the PRD fence
(prd-protect.ts, prd_protect_enforce, _prd_diff_is_formatting_only, the
[PRD CHECK] classifier short-circuit, determine_session_state). Two versions of
a document whose substance is identical differ in FORMATTING ONLY - and
formatting is always allowed: a formatter's pass over the spec (prettier,
markdownlint --fix, editorconfig, a pre-commit hook, a project pipeline) must
never read as a spec change, let alone be reverted.

SUBSTANCE (kept and compared): every word and number; punctuation inside text;
  heading LEVELS; code fences and their content (verbatim); link/image URLs;
  HTML tags; list structure (one bullet per item); table cells (boundaries);
  blockquote depth; paragraph boundaries; YAML front matter (keys and values).
FORMATTING (dropped): all whitespace, indentation and line wrapping; blank
  lines; trailing spaces; CRLF and the final newline; bullet style (* + -);
  ordered-list numbering; emphasis style (_x_ vs *x_, __x__ vs **x**); setext
  vs ATX headings and trailing #s; table alignment, padding and delimiter
  width; leading/trailing table pipes; escaped punctuation (\* -> *);
  horizontal-rule style; blockquote marker spacing.

Usage:
  prd-substance.py                 stdin -> substance on stdout
  prd-substance.py --equal FILE    exit 0 if stdin and FILE have the same
                                    substance, 1 if not, 2 on any error
                                    (callers treat 2 as SUBSTANTIVE, i.e. the
                                    pre-existing strict behaviour).
"""
import re
import sys


def _front_matter(lines):
    """YAML front matter: keys and values are substance; YAML style (spacing,
    quotes around plain scalars) is not - a formatter rewrites it."""
    if lines and lines[0].strip() == "---":
        for i in range(1, len(lines)):
            if lines[i].strip() in ("---", "..."):
                body = []
                for l in lines[1:i]:
                    l = re.sub(r"\s+", " ", l.strip()).rstrip(",")
                    l = re.sub(r"^([\w.-]+: )(['\"])(.*)\2$", r"\1\3", l)
                    body.append(l)
                return ["\x00" + "\x01".join(body) + "\x00"] + lines[i + 1 :]
    return lines


def _setext_to_atx(lines):
    """'Title' underlined with '===' / '---' -> '# Title' / '## Title' (what a
    formatter does to setext headings). Only after a plain paragraph line."""
    out = []
    in_fence = False
    for line in lines:
        m = re.match(r"^\s{0,3}(`{3,}|~{3,})", line)
        if m and not in_fence:
            in_fence = True
        elif in_fence and re.match(r"^\s{0,3}(`{3,}|~{3,})\s*$", line):
            in_fence = False
        if in_fence:
            out.append(line)
            continue
        m = re.match(r"^\s{0,3}(=+|-+)\s*$", line)
        prev = out[-1] if out else ""
        if (
            m
            and prev.strip()
            and not re.match(r"^\s*([-*+]|\d+[.)])\s", prev)
            and not prev.lstrip().startswith(("|", "#", ">", "<"))
        ):
            out[-1] = ("#" if m.group(1)[0] == "=" else "##") + " " + prev.strip()
            continue
        out.append(line)
    return out


def _table_rows(lines):
    """Indices of GFM table rows: a delimiter row, the header line above it, and
    the contiguous non-blank lines with pipes below it. A prose line with a
    pipe in it is NOT a table row."""
    rows = set()
    delim = re.compile(r"^\s*\|?\s*:?-+:?\s*(\|\s*:?-+:?\s*)*\|?\s*$")
    i, n = 0, len(lines)
    while i < n:
        if "|" in lines[i] and "-" in lines[i] and delim.match(lines[i]):
            if i > 0 and lines[i - 1].strip():
                rows.add(i - 1)
            rows.add(i)
            j = i + 1
            while j < n and lines[j].strip() and "|" in lines[j]:
                rows.add(j)
                j += 1
            i = j
            continue
        i += 1
    return rows


def _inline(s):
    """Inline formatting a formatter normalizes: escaped punctuation, emphasis style."""
    s = re.sub(r"\\([\\`*_{}\[\]()#+\-.!|>~])", r"\1", s)
    s = s.replace("__", "**")
    s = re.sub(r"(?<![\w])_(?=\S)", "*", s)
    s = re.sub(r"(?<=\S)_(?![\w])", "*", s)
    return s


def substance(text: str) -> str:
    text = text.replace("\r\n", "\n").replace("\r", "\n")
    lines = _setext_to_atx(_front_matter(text.split("\n")))
    table = _table_rows(lines)
    out = []
    code = []
    in_fence = False

    def flush_code():
        if code:
            # code block content is substance: verbatim except trailing whitespace
            out.append("\x00" + "\x01".join(l.rstrip() for l in code) + "\x00")
            code.clear()

    for idx, line in enumerate(lines):
        m = re.match(r"^\s{0,3}(`{3,}|~{3,})(.*)$", line)
        if m:
            if not in_fence:
                flush_code()
                in_fence = True
                out.append("<fence" + m.group(2).strip() + ">")
            else:
                in_fence = False
            continue
        if in_fence:
            code.append(line)
            continue
        flush_code()
        s = line.rstrip()
        if s.startswith("\x00"):
            out.append(s)
            continue
        # blockquote: keep depth, drop marker spacing
        s = re.sub(r"^(\s*>\s?)+", lambda mm: ">" * mm.group(0).count(">") + " ", s)
        # ATX heading: "##Title ##" -> "## Title" (level is substance)
        m = re.match(r"^\s{0,3}(#{1,6})\s*(.*?)\s*#*\s*$", s)
        if m:
            out.append(m.group(1) + " " + m.group(2))
            continue
        # horizontal rule: style is formatting
        if re.match(r"^\s{0,3}([-*_])(\s*\1){2,}\s*$", s):
            out.append("<hr>")
            continue
        # list markers: bullet style and numbering are formatting
        m = re.match(r"^\s*[-*+]\s+(.*)$", s)
        if m:
            s = "- " + m.group(1)
        else:
            m = re.match(r"^\s*\d+[.)]\s+(.*)$", s)
            if m:
                s = "1. " + m.group(1)
        # table rows: keep cell boundaries, drop pipes at the edges and padding
        if idx in table:
            cells = line.strip().strip("|").split("|")
            if cells and all(re.match(r"^\s*:?-+:?\s*$", c) for c in cells):
                out.append("<thead%d>" % len(cells))
            else:
                out.append("<tr>" + "|".join(_inline(c.strip()) for c in cells))
            continue
        out.append(_inline(s))
    flush_code()
    # Paragraph boundaries are substance; soft line breaks and runs of spaces are
    # not - and a blank line next to a block element (heading, rule, fence, table,
    # list, blockquote) is the formatter separating blocks, not a paragraph split.
    BLOCK = ("#", "<hr>", "<fence", "<tr>", "<thead", "\x00", ">", "- ", "1. ")

    def plain(tok):
        return tok != "" and not tok.startswith(BLOCK)

    parts = []
    i, n = 0, len(out)
    while i < n:
        if out[i] == "":
            j = i
            while j < n and out[j] == "":
                j += 1
            prev = parts[-1] if parts else None
            nxt = out[j] if j < n else None
            if prev is not None and nxt is not None and plain(prev) and plain(nxt):
                parts.append("<p>")
            i = j
            continue
        parts.append(out[i])
        i += 1
    text = re.sub(r"[ \t]+", " ", " ".join(parts))
    return text.strip()


def main(argv):
    if len(argv) == 2 and argv[0] == "--equal":
        try:
            a = substance(sys.stdin.read())
            with open(argv[1], encoding="utf-8", errors="surrogateescape") as f:
                b = substance(f.read())
        except Exception as e:  # noqa: BLE001
            print(f"prd-substance: {e}", file=sys.stderr)
            return 2
        return 0 if a == b else 1
    if argv:
        print(__doc__, file=sys.stderr)
        return 2
    try:
        sys.stdout.write(substance(sys.stdin.buffer.read().decode("utf-8", errors="surrogateescape")))
    except Exception as e:  # noqa: BLE001
        print(f"prd-substance: {e}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

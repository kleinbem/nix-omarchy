"""List the exec-ish call sites of a vendored Omarchy shell/ QML tree.

checks.omarchy-ux (tests/ux.nix, binary coverage) compares this output
with tests/fixtures/qml-exec-sites.txt, so an upstream bump that adds,
drops or changes an exec site shows up as a reviewable diff instead of
a bare count change.

A site is a QML line matching `Process {`, `Quickshell.execDetached` or
`Util.execDetached`. Output: one sorted line per site,
"<path relative to shell/>: <normalized site>":
  - execDetached: the call from the match through its closing
    parenthesis (continuation lines joined, whitespace collapsed);
  - Process: "Process <id>: command: <expr>" with the block's own `id`
    and `command` properties, "-" for one it does not declare (the
    command is then assigned from JavaScript elsewhere in the file).

Regenerate the fixture after reviewing the new sites (bump checklist,
docs/UPSTREAM.md):
  python3 tests/qml-exec-sites.py \
    "$(nix build --no-link --print-out-paths .#omarchy)/share/omarchy/shell" \
    > tests/fixtures/qml-exec-sites.txt
"""

import os
import re
import sys

SITE = re.compile(r"Process \{|Quickshell\.execDetached|Util\.execDetached")
OPEN = "([{"
CLOSE = ")]}"
REGEX_KEYWORDS = {
    "return",
    "typeof",
    "void",
    "delete",
    "in",
    "instanceof",
    "new",
    "of",
    "throw",
    "case",
    "yield",
    "await",
    "else",
    "do",
}


def skip_regex(text, i):
    """If text[i] opens a JS regex literal, return index just past it (with flags); else None."""
    n = len(text)
    j = i + 1
    in_class = False
    while j < n:
        c = text[j]
        if c in "\r\n":
            return None
        if c == "\\":
            j += 2
            continue
        if in_class:
            if c == "]":
                in_class = False
            j += 1
            continue
        if c == "[":
            in_class = True
            j += 1
            continue
        if c == "/":
            j += 1
            while j < n and text[j].isalpha():
                j += 1
            return j
        j += 1
    return None


def is_ident_char(c):
    return c.isalnum() or c in "_$"


def update_regex_context(text, i, can_regex):
    """Advance past one code token at text[i] and return (next_i, next_can_regex)."""
    c = text[i]
    if is_ident_char(c):
        j = i + 1
        n = len(text)
        while j < n and is_ident_char(text[j]):
            j += 1
        word = text[i:j]
        return j, word in REGEX_KEYWORDS
    if c in ")]}":
        return i + 1, False
    if c.isspace():
        return i + 1, can_regex
    return i + 1, True


def skip_string(text, i):
    """Return the index just past the string or template literal at text[i]."""
    quote = text[i]
    n = len(text)
    i += 1
    if quote != "`":
        while i < n:
            c = text[i]
            if c == "\\":
                i += 2
                continue
            if c == quote:
                return i + 1
            i += 1
        return n
    while i < n:
        c = text[i]
        if c == "\\":
            i += 2
            continue
        if c == "`":
            return i + 1
        if text.startswith("${", i):
            i += 2
            depth = 1
            can_regex = True
            while i < n and depth > 0:
                sc = text[i]
                if sc in "\"'`":
                    i = skip_string(text, i)
                    can_regex = False
                    continue
                if text.startswith("//", i):
                    nl = text.find("\n", i + 2)
                    i = n if nl < 0 else nl + 1
                    continue
                if text.startswith("/*", i):
                    end = text.find("*/", i + 2)
                    i = n if end < 0 else end + 2
                    continue
                if sc == "/" and can_regex:
                    end = skip_regex(text, i)
                    if end is not None:
                        i = end
                        can_regex = False
                        continue
                if sc == "{":
                    depth += 1
                    i += 1
                    can_regex = True
                    continue
                if sc == "}":
                    depth -= 1
                    i += 1
                    can_regex = False
                    continue
                i, can_regex = update_regex_context(text, i, can_regex)
            continue
        i += 1
    return n


def scan(text, start):
    """Yield (index, char) of code outside strings, regex literals, and comments."""
    i = start
    n = len(text)
    can_regex = True
    while i < n:
        c = text[i]
        if c in "\"'`":
            i = skip_string(text, i)
            can_regex = False
            continue
        if text.startswith("//", i):
            while i < n and text[i] != "\n":
                i += 1
            continue
        if text.startswith("/*", i):
            end = text.find("*/", i + 2)
            i = n if end < 0 else end + 2
            continue
        if c == "/" and can_regex:
            end = skip_regex(text, i)
            if end is not None:
                i = end
                can_regex = False
                continue
        if is_ident_char(c):
            j, can_regex = update_regex_context(text, i, can_regex)
            for k in range(i, j):
                yield k, text[k]
            i = j
            continue
        yield i, c
        i, can_regex = update_regex_context(text, i, can_regex)


def mask_non_code(text):
    """Replace strings, regex literals, and comments with spaces (preserving offsets and newlines)."""
    out = list(text)
    i = 0
    n = len(text)
    can_regex = True
    while i < n:
        c = text[i]
        if c in "\"'`":
            end = skip_string(text, i)
            for j in range(i, end):
                if out[j] != "\n":
                    out[j] = " "
            i = end
            can_regex = False
            continue
        if text.startswith("//", i):
            end = text.find("\n", i + 2)
            end = n if end < 0 else end
            for j in range(i, end):
                out[j] = " "
            i = end
            continue
        if text.startswith("/*", i):
            end = text.find("*/", i + 2)
            end = n if end < 0 else end + 2
            for j in range(i, end):
                if out[j] != "\n":
                    out[j] = " "
            i = end
            continue
        if c == "/" and can_regex:
            end = skip_regex(text, i)
            if end is not None:
                for j in range(i, end):
                    if out[j] != "\n":
                        out[j] = " "
                i = end
                can_regex = False
                continue
        i, can_regex = update_regex_context(text, i, can_regex)
    return "".join(out)


def strip_comments(text):
    """Remove comments outside string/template/regex literals while keeping token boundaries."""
    out = []
    i = 0
    n = len(text)
    can_regex = True
    while i < n:
        c = text[i]
        if c in "\"'`":
            end = skip_string(text, i)
            out.append(text[i:end])
            i = end
            can_regex = False
            continue
        if text.startswith("//", i):
            end = text.find("\n", i + 2)
            i = n if end < 0 else end
            out.append(" ")
            continue
        if text.startswith("/*", i):
            end = text.find("*/", i + 2)
            i = n if end < 0 else end + 2
            out.append(" ")
            continue
        if c == "/" and can_regex:
            end = skip_regex(text, i)
            if end is not None:
                out.append(text[i:end])
                i = end
                can_regex = False
                continue
        next_i, can_regex = update_regex_context(text, i, can_regex)
        out.append(text[i:next_i])
        i = next_i
    return "".join(out)


def balanced_end(text, start):
    """Index just past the bracket group opening at or after start."""
    depth = 0
    for i, c in scan(text, start):
        if c in OPEN:
            depth += 1
        elif c in CLOSE:
            depth -= 1
            if depth == 0:
                return i + 1
    return len(text)


def collapse(s):
    """Collapse whitespace outside string/template/regex literals; preserve literal contents."""
    s = strip_comments(s)
    out = []
    i = 0
    n = len(s)
    pending_space = False
    can_regex = True
    while i < n:
        c = s[i]
        if c in "\"'`":
            end = skip_string(s, i)
            if pending_space and out:
                out.append(" ")
            pending_space = False
            # Keep single-line output lossless when template literals contain newlines.
            out.append(s[i:end].replace("\r", "\\u000d").replace("\n", "\\u000a"))
            i = end
            can_regex = False
            continue
        if c == "/" and can_regex:
            end = skip_regex(s, i)
            if end is not None:
                if pending_space and out:
                    out.append(" ")
                pending_space = False
                out.append(s[i:end])
                i = end
                can_regex = False
                continue
        if c.isspace():
            pending_space = True
            i += 1
            continue
        if pending_space and out:
            out.append(" ")
        pending_space = False
        next_i, can_regex = update_regex_context(s, i, can_regex)
        out.append(s[i:next_i])
        i = next_i
    return "".join(out)


def exec_site(text, pos, match_len=0):
    call_start = pos + match_len
    paren = text.find("(", call_start)
    line_end = text.find("\n", pos)
    line_end = len(text) if line_end < 0 else line_end
    if paren < 0 or paren > line_end or strip_comments(text[call_start:paren]).strip():
        return collapse(text[pos:line_end])
    return collapse(text[pos : balanced_end(text, paren)])


def process_site(text, pos):
    brace = text.index("{", pos)
    end = balanced_end(text, brace)
    # Split the block body into its direct statements (newline or ';'
    # at nesting depth 0), so nested objects stay inside one statement.
    statements = []
    current = brace + 1
    depth = 0
    for i, c in scan(text, brace + 1):
        if i >= end - 1:
            break
        if c in OPEN:
            depth += 1
        elif c in CLOSE:
            depth -= 1
        elif depth == 0 and c in "\n;":
            statements.append(text[current:i])
            current = i + 1
    statements.append(text[current : end - 1])
    props = {}
    for statement in statements:
        cleaned = strip_comments(statement)
        m = re.match(r"\s*(id|command)\s*:\s*(.*)", cleaned, re.DOTALL)
        if m and m.group(1) not in props:
            props[m.group(1)] = collapse(m.group(2))
    return "Process %s: command: %s" % (props.get("id", "-"), props.get("command", "-"))


def sites(shell_dir):
    out = []
    for root, dirs, files in os.walk(shell_dir):
        dirs.sort()
        for name in sorted(files):
            if not name.endswith(".qml"):
                continue
            path = os.path.join(root, name)
            rel = os.path.relpath(path, shell_dir)
            with open(path, encoding="utf-8") as f:
                text = f.read()
            masked = mask_non_code(text)
            for m in SITE.finditer(masked):
                pos = m.start()
                if m.group(0) == "Process {":
                    site = process_site(text, pos)
                else:
                    site = exec_site(text, pos, len(m.group(0)))
                out.append("%s: %s" % (rel, site))
    return sorted(out)


if __name__ == "__main__":
    if len(sys.argv) != 2 or not os.path.isdir(sys.argv[1]):
        sys.exit("usage: qml-exec-sites.py <omarchy share/omarchy/shell dir>")
    found = sites(sys.argv[1])
    if not found:
        sys.exit("no exec sites found under %s (tree moved?)" % sys.argv[1])
    sys.stdout.write("".join(line + "\n" for line in found))

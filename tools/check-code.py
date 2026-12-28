#!/usr/bin/env python3
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def swift_comments(text):
    found = []

    def string(i):
        hashes = 0
        while text[i] == "#":
            hashes += 1
            i += 1
        quote = '"""' if text.startswith('"""', i) else '"'
        i += len(quote)
        end = quote + "#" * hashes
        escape = "\\" + "#" * hashes
        while i < len(text):
            if text.startswith(end, i):
                return i + len(end)
            if text.startswith(escape + "(", i):
                i = code(i + len(escape) + 1, True)
            elif text.startswith(escape, i):
                i += len(escape) + 1
            else:
                i += 1
        return i

    def code(i, nested):
        depth = 1
        while i < len(text):
            if re.compile(r'#*"').match(text, i):
                i = string(i)
                continue
            if text.startswith("//", i) or text.startswith("/*", i):
                found.append(text.count("\n", 0, i) + 1)
                end = text.find("\n", i) if text[i + 1] == "/" else text.find("*/", i) + 2
                if end < i + 2:
                    return len(text)
                i = end
                continue
            if nested and text[i] in "()":
                depth += 1 if text[i] == "(" else -1
                if depth == 0:
                    return i + 1
            i += 1
        return i

    code(0, False)
    return found


def comment_lines(path):
    text = path.read_text()
    if path.suffix == ".swift":
        allowed = path.name == "Package.swift" and text.startswith("// swift-tools-version")
        return [n for n in swift_comments(text) if not (allowed and n == 1)]
    if path.suffix == ".py":
        import io
        import tokenize
        tokens = tokenize.generate_tokens(io.StringIO(text).readline)
        found = [t.start[0] for t in tokens if t.type == tokenize.COMMENT]
    else:
        found = [n for n, line in enumerate(text.splitlines(), 1) if re.match(r"\s*#", line)]
    return [n for n in found if not (n == 1 and text.startswith("#!"))]


def check_code():
    listed = subprocess.run(
        ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"],
        cwd=ROOT, capture_output=True, text=True, check=True).stdout.split("\0")
    problems = []
    for name in listed:
        path = ROOT / name
        if path.suffix not in (".swift", ".py", ".sh") or not path.is_file():
            continue
        problems += [f"{name}:{n}: comment" for n in comment_lines(path)]
        if name.startswith("Tests/"):
            for n, line in enumerate(path.read_text().splitlines(), 1):
                if re.search(r"\.disabled\(|withKnownIssue", line):
                    problems.append(f"{name}:{n}: disabled test")
    print("\n".join(problems) or "no comments and no disabled tests")
    return not problems


sys.exit(not check_code())

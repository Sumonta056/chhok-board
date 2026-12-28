#!/usr/bin/env python3
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TICKETS = ROOT / "docs/tickets"
CASES = ROOT / ".claude/test-cases"
STATES = ["todo", "in-progress", "review", "done"]
SIZES = ["Normal", "Risky"]
FIRST_WITH_SIZE = 17
MOST_PLANNED = 15
MOST_ADDED = 5


def fail(message):
    sys.exit(f"error: {message}")


def load():
    tickets = {}
    for path in sorted(TICKETS.glob("[0-9][0-9]-*.md")):
        text = path.read_text()
        title = re.search(r"^# (\d\d): (.+)$", text, re.M)
        blocked = re.search(r"^\*\*Blocked by:\*\* (.+)$", text, re.M)
        state = re.search(r"^\*\*Status:\*\* (.+)$", text, re.M)
        if not (title and blocked and state):
            fail(f"{path.name} needs a title, Blocked by and Status")
        if state[1] not in STATES:
            fail(f"{path.name} has the unknown state {state[1]}")
        size = re.search(r"^\*\*Size:\*\* (.+)$", text, re.M)
        if int(title[1]) >= FIRST_WITH_SIZE and not (size and size[1] in SIZES):
            fail(f"{path.name} needs a Size line with one of these sizes: {', '.join(SIZES)}")
        tickets[title[1]] = {
            "path": path,
            "title": title[2],
            "state": state[1],
            "blockers": re.findall(r"\b(\d\d): ", blocked[1]),
        }
    for number, ticket in tickets.items():
        for blocker in ticket["blockers"]:
            if blocker not in tickets:
                fail(f"ticket {number} has the unknown blocker {blocker}")
    finished = set()
    while len(finished) < len(tickets):
        free = {n for n, t in tickets.items() if set(t["blockers"]) <= finished} - finished
        if not free:
            fail(f"these tickets wait for each other: {', '.join(sorted(set(tickets) - finished))}")
        finished |= free
    return tickets


def is_ready(tickets, number):
    ticket = tickets[number]
    return ticket["state"] == "todo" and not open_blockers(tickets, number)


def open_blockers(tickets, number):
    return [b for b in tickets[number]["blockers"] if tickets[b]["state"] != "done"]


def table(text):
    found = {}
    for line in text.splitlines():
        cells = [c.strip() for c in line.strip().strip("|").split("|")]
        if re.fullmatch(r"T\d\d-\d{2,3}", cells[0]) and len(cells) >= 4:
            found[cells[0]] = cells
    return found


def rows(path):
    return table(path.read_text()) if path.exists() else {}


def check_limits(tickets, number):
    if int(number) < FIRST_WITH_SIZE:
        print(f"ticket {number} is older than the limits")
        return True
    name = f".claude/test-cases/{tickets[number]['path'].name}"
    shown = subprocess.run(["git", "show", f"main:{name}"], cwd=ROOT, capture_output=True, text=True)
    planned = table(shown.stdout) if shown.returncode == 0 else {}
    if not planned:
        fail(f"main has no test cases in {name}. Commit the approved plan to main first")
    added = [c for c in rows(ROOT / name) if c not in planned]
    print(f"{len(planned)} planned test cases (at most {MOST_PLANNED}), {len(added)} added (at most {MOST_ADDED})")
    if len(planned) > MOST_PLANNED:
        print("too many planned test cases: split the ticket")
    if len(added) > MOST_ADDED:
        print("too many added test cases: move the others to docs/BACKLOG.md")
    return len(planned) <= MOST_PLANNED and len(added) <= MOST_ADDED


def tested_ids():
    ids = set()
    for path in (ROOT / "Tests").rglob("*.swift"):
        for name in re.findall(r'@Test\(\s*"((?:[^"\\]|\\.)*)"', path.read_text()):
            ids.update(re.findall(r"T\d\d-\d{2,3}", name))
    return ids


def case_states(number, tickets, tested):
    slug = tickets[number]["path"].name
    results = rows(CASES / "results" / f"{number}.md")
    states = {}
    for case, cells in rows(CASES / slug).items():
        if cells[1] == "auto":
            states[case] = "pass" if case in tested else "no test"
        else:
            result = results.get(case)
            if not result:
                states[case] = "no result"
            elif result[1] == "pass" and not result[3]:
                states[case] = "pass without a proof"
            else:
                states[case] = result[1]
    return states


def write_progress(tickets):
    tested = tested_ids()
    lines = []
    proved = total = 0
    for number, ticket in tickets.items():
        states = case_states(number, tickets, tested)
        passed = sum(s == "pass" for s in states.values())
        proved += passed
        total += len(states)
        state = "ready" if is_ready(tickets, number) else ticket["state"]
        waits = ", ".join(open_blockers(tickets, number)) or "-"
        link = f"[{ticket['title']}](tickets/{ticket['path'].name})"
        lines.append(f"| {number} | {link} | {state} | {waits} | {passed} / {len(states)} |")
    done = sum(t["state"] == "done" for t in tickets.values())
    filled = round(20 * done / len(tickets))
    text = "\n".join([
        "# Progress",
        "",
        "`tools/ticket.py` writes this file. Do not edit it by hand.",
        "",
        f"`{'#' * filled}{'-' * (20 - filled)}` {done} of {len(tickets)} tickets done, {proved} of {total} test cases proved",
        "",
        "| No. | Ticket | State | Waits for | Test cases proved |",
        "|---|---|---|---|---|",
        *lines,
        "",
    ])
    (ROOT / "docs/PROGRESS.md").write_text(text)


def set_state(tickets, number, state):
    if state not in STATES:
        fail(f"use one of these states: {', '.join(STATES)}")
    if state != "todo" and open_blockers(tickets, number):
        fail(f"ticket {number} waits for {', '.join(open_blockers(tickets, number))}")
    ticket = tickets[number]
    text = ticket["path"].read_text()
    text = re.sub(r"^\*\*Status:\*\* .+$", f"**Status:** {state}", text, count=1, flags=re.M)
    if state == "done":
        text = text.replace("- [ ]", "- [x]")
    ticket["path"].write_text(text)
    ticket["state"] = state


def check_cases(tickets, number):
    states = case_states(number, tickets, tested_ids())
    if not states:
        fail(f"ticket {number} has no test cases")
    open_cases = {c: s for c, s in states.items() if s != "pass"}
    for case, state in open_cases.items():
        print(f"{case}: {state}")
    print(f"{len(states) - len(open_cases)} of {len(states)} test cases proved")
    return not open_cases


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


def main():
    arguments = sys.argv[1:]
    command = arguments[0] if arguments else ""
    tickets = load()
    needs = {"ready": 1, "progress": 1, "code": 1, "cases": 2, "limits": 2, "set": 3}
    if needs.get(command) != len(arguments):
        fail("use: ready | progress | code | cases <number> | limits <number> | set <number> <state>")
    if len(arguments) > 1 and arguments[1] not in tickets:
        fail(f"no ticket {arguments[1]}")
    if command == "ready":
        for number in tickets:
            if is_ready(tickets, number):
                print(f"{number} {tickets[number]['title']}")
    elif command == "progress":
        write_progress(tickets)
    elif command == "set":
        set_state(tickets, arguments[1], arguments[2])
        write_progress(tickets)
    elif command == "code":
        sys.exit(not check_code())
    elif command == "cases":
        sys.exit(not check_cases(tickets, arguments[1]))
    elif command == "limits":
        sys.exit(not check_limits(tickets, arguments[1]))


main()

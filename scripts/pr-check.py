#!/usr/bin/env python3
"""Checks a pull request against the PR rules of AGENTS.md. No build, no network (except `gh pr view` when you give no body).

Usage: scripts/pr-check.py [--base REF] [--head REF] [--branch NAME] [--body-file FILE]
  base: origin/main, head: HEAD, branch: the current branch, body: --body-file, else $PR_BODY, else `gh pr view`.
CI (.github/workflows/pr-check.yml) runs it on the merge commit with --base HEAD^1.

The rules:
  ticket    the body has a line `Ticket: HORION-<n>`
  findings  the diff adds or changes a file findings/<name>.md
  media     the diff adds or changes no picture or video outside design/ (mockup assets and the icon live there)
  length    a file in Sources/ or scripts/ that grows past 500 lines is named in the body (with the reason). verify.sh
            already stops a file from growing past its number; this catches a PR that raises the number with no reason.
A miss of `media` or `length` fails for every PR. A miss of `ticket` or `findings` fails for an agent's PR and only
warns for a person's PR (a quick docs fix must still merge). An agent's PR: the branch starts with t3/, codex/ or
claude/, or the body says "Generated with". Exit 1 when a rule fails.
"""
import argparse, os, re, subprocess, sys

LIMIT = 500
MEDIA = (".png", ".jpg", ".jpeg", ".gif", ".webp", ".heic", ".tif", ".tiff", ".bmp",
         ".mov", ".mp4", ".m4v", ".webm", ".avi", ".mkv")
AGENT_BRANCHES = ("t3/", "codex/", "claude/")


def git(*args):
    return subprocess.run(["git", *args], check=True, capture_output=True).stdout


def lines_at(ref, path):
    """The number of lines of path at ref, or None for a missing or binary file."""
    try:
        data = git("show", f"{ref}:{path}")
    except subprocess.CalledProcessError:
        return None
    return None if b"\0" in data else len(data.splitlines())


def changes(base, head):
    """[(status, old path, new path)] of base...head, renames found."""
    out = git("diff", "--name-status", "-M", "-z", f"{base}...{head}").decode().split("\0")
    result, i = [], 0
    while i < len(out) and out[i]:
        status = out[i][0]
        if status == "R":
            result.append((status, out[i + 1], out[i + 2])); i += 3
        else:
            result.append((status, out[i + 1], out[i + 1])); i += 2
    return result


def check(body, branch, files, count):
    """Returns [(rule, "fail" or "warn", message)]. files: changes(); count(side, path) -> lines or None."""
    agent = branch.startswith(AGENT_BRANCHES) or "Generated with" in body
    soft = "fail" if agent else "warn"
    problems = []
    if not re.search(r"^Ticket: HORION-\d+\s*$", body, re.M):
        problems.append(("ticket", soft, "the PR body has no line `Ticket: HORION-<n>`"))
    if not any(s != "D" and re.fullmatch(r"findings/[^/]+\.md", new) and new != "findings/README.md" for s, _, new in files):
        problems.append(("findings", soft, "the diff adds or changes no file findings/<branch-name>.md"))
    for s, _, new in files:
        if s != "D" and new.lower().endswith(MEDIA) and not new.startswith("design/"):
            problems.append(("media", "fail", f"{new} is a picture or video: upload it to the PR (gh pr comment --attach), do not commit it"))
    for s, old, new in files:
        if s == "D" or not new.startswith(("Sources/", "scripts/")):
            continue
        after = count("head", new)
        before = count("base", old) or 0
        named = re.search(r"(?<![\w.-])" + re.escape(os.path.basename(new)) + r"(?![\w-]|\.\w)", body)
        if after is not None and after > LIMIT and after > before and not named:
            problems.append(("length", "fail", f"{new} grows to {after} lines ({before} before): split it, or name it in the PR body with the reason"))
    return problems


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--base", default="origin/main")
    p.add_argument("--head", default="HEAD")
    p.add_argument("--branch")
    p.add_argument("--body-file")
    a = p.parse_args(argv)
    branch = a.branch or git("rev-parse", "--abbrev-ref", "HEAD").decode().strip()
    body = open(a.body_file).read() if a.body_file else os.environ.get("PR_BODY")
    if body is None:
        r = subprocess.run(["gh", "pr", "view", "--json", "body", "-q", ".body"], capture_output=True, text=True)
        if r.returncode != 0:
            sys.exit("no PR body: open the PR first, or give --body-file")
        body = r.stdout
    files = changes(a.base, a.head)
    fork = git("merge-base", a.base, a.head).decode().strip()   # what base...head compares with
    problems = check(body, branch, files, lambda side, path: lines_at(fork if side == "base" else a.head, path))
    for rule, level, message in problems:
        print(f"{level.upper()} {rule}: {message}")
    if not problems:
        print(f"ok: {len(files)} changed files, every PR rule holds")
    return 1 if any(level == "fail" for _, level, _ in problems) else 0


if __name__ == "__main__":
    sys.exit(main())

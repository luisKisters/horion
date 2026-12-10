#!/usr/bin/env python3
"""Tests for pr-check.py: the rules on made-up diffs, and once on a real git repo in a temp folder. No network.
Run: scripts/pr-check-tests.py"""
import contextlib, importlib.util, io, os, subprocess, tempfile, unittest

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("prcheck", os.path.join(HERE, "pr-check.py"))
pc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pc)

BODY = "## What changed\nA fix.\n\nTicket: HORION-31\n"
FINDINGS = ("M", "findings/t3-x.md", "findings/t3-x.md")


def write(path, data):
    with open(path, "wb") as f:
        f.write(data.encode() if isinstance(data, str) else data)


def run(body=BODY, branch="t3/horion-31-x", files=(FINDINGS,), lines=None):
    lines = lines or {}
    return {(rule, level) for rule, level, _ in pc.check(body, branch, list(files), lambda side, path: lines.get((side, path)))}


class Rules(unittest.TestCase):
    def test_a_good_agent_pr_passes(self):
        self.assertEqual(run(), set())

    def test_no_ticket_line_fails_for_an_agent_and_warns_for_a_person(self):
        self.assertEqual(run(body="Ticket: HORION-\n"), {("ticket", "fail")})
        self.assertEqual(run(body="Typo fix", branch="fix-typo"), {("ticket", "warn")})

    def test_generated_with_in_the_body_makes_it_an_agent_pr(self):
        self.assertEqual(run(body="🤖 Generated with [Claude Code]", branch="fix-typo"), {("ticket", "fail")})

    def test_the_findings_file_must_be_in_the_diff(self):
        self.assertEqual(run(files=[("M", "README.md", "README.md")]), {("findings", "fail")})
        self.assertEqual(run(files=[("M", "findings/README.md", "findings/README.md")]), {("findings", "fail")})
        self.assertEqual(run(files=[("D", "findings/old.md", "findings/old.md")]), {("findings", "fail")})
        self.assertEqual(run(branch="fix-typo", files=[]), {("findings", "warn")})

    def test_a_new_picture_or_video_fails_also_for_a_person(self):
        self.assertEqual(run(branch="fix-typo", files=[FINDINGS, ("A", "artifacts/shot.PNG", "artifacts/shot.PNG")]), {("media", "fail")})
        self.assertEqual(run(files=[FINDINGS, ("A", "a/demo.mov", "a/demo.mov")]), {("media", "fail")})

    def test_a_picture_by_rename_or_over_an_old_one_fails_too(self):
        self.assertEqual(run(files=[FINDINGS, ("R", "notes.txt", "demo.mov")]), {("media", "fail")})
        self.assertEqual(run(files=[FINDINGS, ("M", "artifacts/a.png", "artifacts/a.png")]), {("media", "fail")})

    def test_a_deleted_picture_an_svg_and_the_icon_are_fine(self):
        files = [FINDINGS, ("D", "c.gif", "c.gif"), ("A", "d/icon.svg", "d/icon.svg"), ("A", "design/icon/a.png", "design/icon/a.png")]
        self.assertEqual(run(files=files), set())

    def test_a_picture_in_a_mockup_folder_fails(self):
        self.assertEqual(run(files=[FINDINGS, ("A", "design/mockup-v24/shots/a.png", "design/mockup-v24/shots/a.png")]), {("media", "fail")})

    def test_a_file_that_grows_past_500_lines_must_be_named(self):
        grow = [FINDINGS, ("M", "Sources/Horion/Big.swift", "Sources/Horion/Big.swift")]
        lines = {("base", "Sources/Horion/Big.swift"): 498, ("head", "Sources/Horion/Big.swift"): 503}
        self.assertEqual(run(files=grow, lines=lines), {("length", "fail")})
        self.assertEqual(run(body=BODY + "Big.swift: 503 lines, split in HORION-99.\n", files=grow, lines=lines), set())
        self.assertEqual(run(body=BODY + "Sources/Horion/Big.swift is long.\n", files=grow, lines=lines), set())
        self.assertEqual(run(body=BODY + "The table is in Big.swift.\n", files=grow, lines=lines), set())
        self.assertEqual(run(body=BODY + "NotBig.swift and Big.swift.bak are long.\n", files=grow, lines=lines), {("length", "fail")})

    def test_a_long_file_that_shrinks_or_stays_is_fine_and_other_folders_do_not_count(self):
        lines = {("base", "scripts/a.sh"): 700, ("head", "scripts/a.sh"): 650, ("head", "Tests/T.swift"): 900}
        self.assertEqual(run(files=[FINDINGS, ("M", "scripts/a.sh", "scripts/a.sh"), ("A", "Tests/T.swift", "Tests/T.swift")], lines=lines), set())

    def test_a_new_long_file_and_a_renamed_one_that_grows_count(self):
        lines = {("head", "scripts/new.py"): 501, ("base", "Sources/Old.swift"): 600, ("head", "Sources/New.swift"): 610}
        files = [FINDINGS, ("A", "scripts/new.py", "scripts/new.py"), ("R", "Sources/Old.swift", "Sources/New.swift")]
        self.assertEqual([p[0] for p in pc.check(BODY, "t3/x", files, lambda s, p: lines.get((s, p)))], ["length", "length"])


class RealRepo(unittest.TestCase):
    """main() on a git repo: base on main, a branch that adds a picture and grows a script past 500 lines."""

    def setUp(self):
        self.cwd = os.getcwd()
        self.tmp = tempfile.TemporaryDirectory()
        os.chdir(self.tmp.name)
        g = lambda *a: subprocess.run(["git", "-c", "core.hooksPath=/dev/null", "-c", "commit.gpgsign=false", *a], check=True, capture_output=True)
        g("init", "-q", "-b", "main"); g("config", "user.email", "t@t"); g("config", "user.name", "t")
        os.mkdir("scripts"); os.mkdir("findings")
        write("scripts/long.sh", "x\n" * 499)
        g("add", "."); g("commit", "-qm", "base")
        g("checkout", "-qb", "t3/horion-1-x")
        write("scripts/long.sh", "x\n" * 520)
        write("shot.png", b"\x89PNG\0")
        write("findings/t3-horion-1-x.md", "- finding\n")
        g("add", "."); g("commit", "-qm", "change")
        g("checkout", "-q", "main")
        write("other.txt", "main moved on\n")   # base...head compares with the fork point, not main's tip
        g("add", "."); g("commit", "-qm", "later")

    def tearDown(self):
        os.chdir(self.cwd)
        self.tmp.cleanup()

    def main(self, body):
        os.environ["PR_BODY"] = body
        out = io.StringIO()
        try:
            with contextlib.redirect_stdout(out):
                rc = pc.main(["--base", "main", "--head", "t3/horion-1-x", "--branch", "t3/horion-1-x"])
        finally:
            del os.environ["PR_BODY"]
        return rc, out.getvalue()

    def test_media_and_length_fail_and_naming_the_file_fixes_length(self):
        rc, out = self.main("Ticket: HORION-1\n")
        self.assertEqual(rc, 1)
        self.assertIn("FAIL media: shot.png", out)
        self.assertIn("FAIL length: scripts/long.sh grows to 520 lines (499 before)", out)
        self.assertNotIn("other.txt", out)
        rc, out = self.main("Ticket: HORION-1\nlong.sh is long because of a test table.\n")
        self.assertNotIn("length", out)


if __name__ == "__main__":
    unittest.main()

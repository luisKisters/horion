#!/usr/bin/env python3
"""Tests for ticket.py and findings-digest.py with a fake Plane: no network, no real ticket.  Run: scripts/ticket-tests.py"""
import datetime, importlib.util, os, stat, subprocess, sys, tempfile, unittest

HERE = os.path.dirname(os.path.abspath(__file__))


def load(name, file):
    spec = importlib.util.spec_from_file_location(name, os.path.join(HERE, file))
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


ticket = load("ticket", "ticket.py")
digest = load("digest", "findings-digest.py")


class Body(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp()
        self.calls = []
        ticket.COPIES = os.path.join(self.tmp, "copies")
        ticket.project_id = lambda: "p1"
        ticket.item = lambda key: {"id": "i1", "name": "The plan", "description_html": "<h2>Plan</h2><p>Keep <strong>this</strong></p><ul><li>a</li></ul>"}
        ticket.call = lambda *a: self.calls.append(a) or {}

    def write(self, text):
        path = os.path.join(self.tmp, "new.txt")
        open(path, "w").write(text)
        return path

    def test_empty_file_is_refused_and_nothing_is_written(self):
        with self.assertRaises(SystemExit):
            ticket.main(["body", "HORION-1", self.write(" \n\n")])
        self.assertEqual(self.calls, [])

    def test_a_description_with_only_a_picture_is_saved_too(self):
        ticket.item = lambda key: {"id": "i1", "name": "P", "description_html": '<p><img src="a.png"></p>'}
        ticket.main(["body", "HORION-1", self.write("New")])
        self.assertEqual(os.listdir(ticket.COPIES)[0][-5:], ".html")
        self.assertEqual(len(os.listdir(ticket.COPIES)), 1)

    def test_two_replacements_in_one_second_keep_both_copies(self):
        strftime = ticket.time.strftime
        ticket.time.strftime = lambda f: "20261210-120000"
        try:
            ticket.main(["body", "HORION-1", self.write("One")])
            ticket.main(["body", "HORION-1", self.write("Two")])
        finally:
            ticket.time.strftime = strftime
        self.assertEqual(sorted(os.listdir(ticket.COPIES)), ["HORION-1-20261210-120000-2.html", "HORION-1-20261210-120000-2.txt",
                                                             "HORION-1-20261210-120000.html", "HORION-1-20261210-120000.txt"])

    def test_old_text_is_saved_and_can_be_written_back(self):
        ticket.main(["body", "HORION-1", self.write("# New\n- **b**")])
        (copy,) = [n for n in os.listdir(ticket.COPIES) if n.endswith(".txt")]
        old = open(os.path.join(ticket.COPIES, copy)).read()
        self.assertTrue(open(os.path.join(ticket.COPIES, copy[:-4] + ".html")).read().startswith("<h2>Plan</h2>"))
        self.assertEqual(old, "## Plan\nKeep **this**\n- a\n")
        self.assertEqual(ticket.to_html(old), "<h2>Plan</h2><p>Keep <strong>this</strong></p><ul><li>a</li></ul>")
        self.assertEqual(self.calls, [("PATCH", "/projects/p1/work-items/i1/", {"description_html": "<h1>New</h1><ul><li><strong>b</strong></li></ul>"})])


GIT_VARS = ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR")  # from a git hook they would point at the real repo


def git(*a, cwd, date=None):
    env = {k: v for k, v in os.environ.items() if k not in GIT_VARS}
    env.update(GIT_CONFIG_GLOBAL="/dev/null", GIT_CONFIG_NOSYSTEM="1",
               GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@t", GIT_COMMITTER_NAME="t", GIT_COMMITTER_EMAIL="t@t")
    if date:
        env.update(GIT_AUTHOR_DATE=date, GIT_COMMITTER_DATE=date)
    subprocess.run(["git", *a], cwd=cwd, env=env, check=True, capture_output=True)


class Token(unittest.TestCase):
    """The key: $PLANE_TOKEN first, then .env in the main checkout, also from a worktree. ~/.plane_token is not read."""

    def setUp(self):
        self.tmp = os.path.realpath(tempfile.mkdtemp())
        self.main, self.wt = os.path.join(self.tmp, "main"), os.path.join(self.tmp, "wt")
        os.makedirs(self.main)
        git("init", "-q", cwd=self.main)
        git("commit", "-q", "--allow-empty", "-m", "x", cwd=self.main)
        git("worktree", "add", "-q", self.wt, cwd=self.main)
        self.saved = dict(os.environ), ticket.HERE
        for k in ("PLANE_TOKEN",) + GIT_VARS:
            os.environ.pop(k, None)
        os.environ["HOME"] = self.tmp  # an old ~/.plane_token here must not count
        open(os.path.join(self.tmp, ".plane_token"), "w").write("old\n")
        ticket.HERE = self.wt

    def tearDown(self):
        env, ticket.HERE = self.saved
        os.environ.clear()
        os.environ.update(env)

    def env_file(self, text):
        path = os.path.join(self.main, ".env")
        with open(path, "w") as f:
            f.write(text)
        os.chmod(path, 0o644)
        return path

    def test_key_from_the_environment_comes_first(self):
        self.env_file("PLANE_TOKEN=from-file\n")
        os.environ["PLANE_TOKEN"] = " from-env\n"
        self.assertEqual(ticket.token(), "from-env")

    def test_key_from_env_file_in_the_main_checkout_and_the_file_becomes_private(self):
        path = self.env_file('HORION_GOOGLE_CLIENT_ID=a.apps.googleusercontent.com\r\nPLANE_TOKEN=old\r\nexport PLANE_TOKEN="secret"\r\n')
        self.assertEqual(ticket.token(), "secret")  # the last line wins, no "\r" at the end
        self.assertEqual(stat.S_IMODE(os.stat(path).st_mode), 0o600)

    def test_no_key_names_env_and_plane_token_and_ignores_the_old_file(self):
        self.env_file("HORION_GOOGLE_CLIENT_ID=a\nPLANE_TOKEN=\n")
        with self.assertRaises(SystemExit) as e:
            ticket.token()
        self.assertIn("PLANE_TOKEN", str(e.exception))
        self.assertIn(os.path.join(self.main, ".env"), str(e.exception))

    def test_no_checkout_and_no_key(self):
        ticket.HERE = self.tmp
        with self.assertRaises(SystemExit) as e:
            ticket.token()
        self.assertIn(".env", str(e.exception))


class Usage(unittest.TestCase):
    def setUp(self):
        self.calls = []
        self.saved = ticket.call, ticket.project_id
        ticket.call = lambda *a: self.calls.append(a) or {"sequence_id": 1}
        ticket.project_id = lambda: "p1"

    def tearDown(self):
        ticket.call, ticket.project_id = self.saved

    def test_help_and_titles_that_look_like_options_make_no_ticket(self):
        for a in (["--help"], ["-h"], ["new", "--help"], ["new", "-h"], ["new", "--path", "fix"],
                  ["new", "A title", "--help"], ["new", "--body", "x", "--path", "fix"]):
            with self.assertRaises(SystemExit) as e:
                ticket.main(a)
            self.assertIn("scripts/ticket.py new", str(e.exception), a)
        self.assertEqual(self.calls, [])

    def test_a_normal_title_still_makes_a_ticket(self):
        ticket.main(["new", "Fix the --help flag"])
        self.assertEqual(self.calls, [("POST", "/projects/p1/work-items/", {"name": "Fix the --help flag"})])


LOG = """# t3/x

- 2026-11-01 | review | high | Google sync | a | b | no: its own ticket
- 2026-12-05 | review | low | google-sync | fixed one | fixed: yes
- 2026-12-06 | review | medium | panel | named | no: its own ticket HORION-7
- 2026-12-10 | review | low | panel | gone | no longer applies
not a finding | x | y | z | w | v
"""

DIFF = """diff --git a/findings/README.md b/findings/README.md
+++ b/findings/README.md
+- 2026-12-05 | review | low | docs | not a finding, the README | no: x
diff --git a/findings/t3-x.md b/findings/t3-x.md
+++ b/findings/t3-x.md
@@ -1,2 +1,3 @@
 - 2026-12-01 | review | low | panel | already on main | no: small
+- 2026-12-06 | review | low | panel | new | yes
-- 2026-12-02 | review | low | panel | removed | no: small
"""


class Digest(unittest.TestCase):
    def test_parse_keeps_pipes_in_the_text(self):
        f = digest.parse("t3-x", LOG)
        self.assertEqual(len(f), 4)
        self.assertEqual(f[0]["what"], "a | b")
        self.assertEqual(f[1]["fixed"], "yes")

    def test_only_lines_added_to_main_count_and_not_the_readme(self):
        self.assertEqual([(f["branch"], f["what"]) for f in digest.added(DIFF)], [("t3-x", "new")])

    def test_week_groups_by_area_and_flags_missing_ticket_numbers(self):
        title, text = digest.digest(digest.parse("t3-x", LOG), datetime.date(2026, 12, 11))
        self.assertEqual(title, "Findings digest, 2026-12-04 to 2026-12-10")
        self.assertIn("4 findings reached main from 2026-12-04 to 2026-12-10, from 1 branches. Not fixed: 2, of them high: 1.", text)
        missing = text.split("## Own ticket, but no ticket number\n")[1].split("\n## ")[0]
        self.assertEqual(missing, "- t3-x: a | b")
        self.assertLess(text.index("### google sync (2, not fixed 1)"), text.index("### panel (2, not fixed 1)"))

    def test_empty_week_makes_no_ticket(self):
        self.assertIsNone(digest.digest([], datetime.date(2026, 12, 30)))

    def test_week_reads_exactly_the_days_in_the_title(self):
        tmp = tempfile.mkdtemp()
        up, down = os.path.join(tmp, "up"), os.path.join(tmp, "down")
        os.makedirs(os.path.join(up, "findings"))
        git("init", "-q", "-b", "main", cwd=up)
        for day, what in (("2026-12-06T23:59:00", "too early"), ("2026-12-07T00:00:01", "first day"),
                          ("2026-12-13T23:59:00", "last day"), ("2026-12-14T08:00:00", "today")):
            with open(os.path.join(up, "findings", "t3-x.md"), "a") as f:
                f.write(f"- {day[:10]} | review | low | panel | {what} | yes\n")
            git("add", "-A", cwd=up)
            git("commit", "-q", "-m", what, cwd=up, date=day)
        git("clone", "-q", up, down, cwd=tmp)
        repo, digest.REPO = digest.REPO, down
        try:
            week = digest.read_week(datetime.date(2026, 12, 14))
        finally:
            digest.REPO = repo
        self.assertEqual([f["what"] for f in week], ["last day", "first day"])
        self.assertEqual(digest.digest(week, datetime.date(2026, 12, 14))[0], "Findings digest, 2026-12-07 to 2026-12-13")

    def test_launch_agent_is_a_valid_plist(self):
        import plistlib
        log, digest.LOG = digest.LOG, "/Volumes/Work & Data/log"
        try:
            p = plistlib.loads(digest.plist("/tmp/a & b").encode())
        finally:
            digest.LOG = log
        self.assertEqual(p["EnvironmentVariables"]["HORION_REPO"], "/tmp/a & b")
        self.assertEqual(p["StandardOutPath"], "/Volumes/Work & Data/log")
        self.assertEqual(p["StartCalendarInterval"], {"Weekday": 1, "Hour": 9, "Minute": 0})


if __name__ == "__main__":
    unittest.main()

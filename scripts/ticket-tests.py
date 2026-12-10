#!/usr/bin/env python3
"""Tests for ticket.py and findings-digest.py with a fake Plane: no network, no real ticket.  Run: scripts/ticket-tests.py"""
import datetime, importlib.util, os, stat, sys, tempfile, unittest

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

    def test_old_text_is_saved_and_can_be_written_back(self):
        ticket.main(["body", "HORION-1", self.write("# New\n- **b**")])
        (copy,) = [n for n in os.listdir(ticket.COPIES) if n.endswith(".txt")]
        old = open(os.path.join(ticket.COPIES, copy)).read()
        self.assertTrue(open(os.path.join(ticket.COPIES, copy[:-4] + ".html")).read().startswith("<h2>Plan</h2>"))
        self.assertEqual(old, "## Plan\nKeep **this**\n- a\n")
        self.assertEqual(ticket.to_html(old), "<h2>Plan</h2><p>Keep <strong>this</strong></p><ul><li>a</li></ul>")
        self.assertEqual(self.calls, [("PATCH", "/projects/p1/work-items/i1/", {"description_html": "<h1>New</h1><ul><li><strong>b</strong></li></ul>"})])


class Token(unittest.TestCase):
    def test_token_file_becomes_private(self):
        home = tempfile.mkdtemp()
        path = os.path.join(home, ".plane_token")
        open(path, "w").write("secret\n")
        os.chmod(path, 0o644)
        env = dict(os.environ)
        os.environ["HOME"] = home
        os.environ.pop("PLANE_TOKEN", None)
        try:
            self.assertEqual(ticket.token(), "secret")
        finally:
            os.environ.clear()
            os.environ.update(env)
        self.assertEqual(stat.S_IMODE(os.stat(path).st_mode), 0o600)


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
        title, text = digest.digest(digest.parse("t3-x", LOG), datetime.date(2026, 12, 10))
        self.assertEqual(title, "Findings digest, 2026-12-04 to 2026-12-10")
        self.assertIn("4 findings reached main from 2026-12-04 to 2026-12-10, from 1 branches. Not fixed: 2, of them high: 1.", text)
        missing = text.split("## Own ticket, but no ticket number\n")[1].split("\n## ")[0]
        self.assertEqual(missing, "- t3-x: a | b")
        self.assertLess(text.index("### google sync (2, not fixed 1)"), text.index("### panel (2, not fixed 1)"))

    def test_empty_week_makes_no_ticket(self):
        self.assertIsNone(digest.digest([], datetime.date(2026, 12, 30)))

    def test_launch_agent_is_a_valid_plist(self):
        import plistlib
        p = plistlib.loads(digest.plist("/tmp/a & b").encode())
        self.assertEqual(p["EnvironmentVariables"]["HORION_REPO"], "/tmp/a & b")
        self.assertEqual(p["StartCalendarInterval"], {"Weekday": 1, "Hour": 9, "Minute": 0})


if __name__ == "__main__":
    unittest.main()

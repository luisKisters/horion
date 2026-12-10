#!/usr/bin/env python3
"""A weekly digest of the findings log (findings/*.md on origin/main) as one Plane ticket.

  scripts/findings-digest.py --dry-run     print the digest of the last 7 days, change nothing
  scripts/findings-digest.py               make the ticket "Findings digest, <first day> to <today>"
                                           (nothing happens when that ticket is already there)
  scripts/findings-digest.py --install     run it every Monday at 09:00 on this Mac (a LaunchAgent)

The digest groups the week's lines by area, most findings first, and lists every
"own ticket" line that names no ticket number (findings/README.md asks for one).
The LaunchAgent takes this script and ticket.py fresh from origin/main each week,
so it does not depend on the branch a checkout is on. Its output: ~/.horion/findings-digest.log
"""
import datetime, os, re, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.environ.get("HORION_REPO", HERE)  # the LaunchAgent runs a copy from a temp folder and sets this
LABEL = "com.horion.findings-digest"
LOG = os.path.expanduser("~/.horion/findings-digest.log")


def parse(name, text):
    """The findings lines of one file: (date, source, severity, area, what, fixed, branch)."""
    out = []
    for line in text.splitlines():
        if not re.match(r"- \d{4}-\d\d-\d\d +\|", line):
            continue
        parts = [p.strip() for p in line[2:].split("|")]
        if len(parts) < 6:
            continue
        date, source, severity, area, fixed = *parts[:4], parts[-1]
        out.append(dict(date=date, source=source, severity=severity.lower(),
                        area=area.lower().replace("-", " "), what=" | ".join(parts[4:-1]),
                        fixed=re.sub(r"^fixed: *", "", fixed), branch=name))
    return out


def not_fixed(f):
    return bool(re.match(r"no *[,:(]|no$", f["fixed"].lower()))


def no_ticket(f):
    """Not fixed because it is "its own ticket", but no HORION-<n> is named."""
    return not_fixed(f) and "own ticket" in f["fixed"].lower() and not re.search(r"HORION-\d+", f["fixed"])


def digest(findings, today):
    """(title, text) for the 7 days up to today, or None when the week has no findings."""
    first = (today - datetime.timedelta(days=6)).isoformat()
    week = [f for f in findings if first <= f["date"] <= today.isoformat()]
    if not week:
        return None
    areas = {}
    for f in week:
        areas.setdefault(f["area"], []).append(f)
    open_ = [f for f in week if not_fixed(f)]
    high = [f for f in open_ if f["severity"] == "high"]
    lines = [f"{len(week)} findings from {first} to {today.isoformat()} in {len({f['branch'] for f in week})} branches. "
             f"Not fixed: {len(open_)}, of them high: {len(high)}.",
             "Repeated findings in one area can become a machine check in scripts/verify.sh. You decide."]
    missing = [f for f in week if no_ticket(f)]
    if missing:
        lines.append("## Own ticket, but no ticket number")
        lines += [f"- {f['branch']}: {f['what']}" for f in missing]
    lines.append("## By area")
    for area, fs in sorted(areas.items(), key=lambda kv: (-len(kv[1]), kv[0])):
        lines.append(f"### {area} ({len(fs)}, not fixed {sum(f in open_ for f in fs)})")
        lines += [f"- {f['severity']} | {f['what']} | {f['fixed']} ({f['branch']})" for f in fs]
    return f"Findings digest, {first} to {today.isoformat()}", "\n".join(lines)


def read_main():
    """Every findings file on origin/main, fetched fresh."""
    git = ["git", "-C", REPO]
    subprocess.run(git + ["fetch", "-q", "origin", "main"], check=True)
    names = subprocess.run(git + ["ls-tree", "--full-tree", "--name-only", "origin/main:findings"],
                           check=True, capture_output=True, text=True).stdout.splitlines()
    out = []
    for n in names:
        if n.endswith(".md") and n != "README.md":
            text = subprocess.run(git + ["show", f"origin/main:findings/{n}"], check=True, capture_output=True, text=True).stdout
            out += parse(n[:-3], text)
    return out


def plist(repo):
    """The LaunchAgent: every Monday 09:00, take both scripts from origin/main into a temp folder and run them."""
    sh = ('cd "$HORION_REPO" && git fetch -q origin main && d=$(mktemp -d) && '
          'git archive origin/main scripts/ticket.py scripts/findings-digest.py | tar -x -C "$d" && '
          '/usr/bin/python3 "$d/scripts/findings-digest.py"')
    return f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>{LABEL}</string>
  <key>ProgramArguments</key><array><string>/bin/sh</string><string>-c</string><string>{escape(sh)}</string></array>
  <key>EnvironmentVariables</key><dict><key>PATH</key><string>/usr/bin:/bin:/opt/homebrew/bin</string>
    <key>HORION_REPO</key><string>{escape(repo)}</string></dict>
  <key>StartCalendarInterval</key><dict><key>Weekday</key><integer>1</integer><key>Hour</key><integer>9</integer>
    <key>Minute</key><integer>0</integer></dict>
  <key>StandardOutPath</key><string>{LOG}</string><key>StandardErrorPath</key><string>{LOG}</string>
</dict></plist>
"""


def escape(s):
    return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def install():
    common = subprocess.run(["git", "-C", HERE, "rev-parse", "--path-format=absolute", "--git-common-dir"],
                            check=True, capture_output=True, text=True).stdout.strip()
    repo = os.path.dirname(common)  # the main checkout, which outlives the worktrees
    path = os.path.expanduser(f"~/Library/LaunchAgents/{LABEL}.plist")
    os.makedirs(os.path.dirname(LOG), exist_ok=True)
    open(path, "w").write(plist(repo))
    domain = f"gui/{os.getuid()}"
    subprocess.run(["launchctl", "bootout", f"{domain}/{LABEL}"], capture_output=True)
    subprocess.run(["launchctl", "bootstrap", domain, path], check=True)
    print(f"Installed {path}: every Monday at 09:00. Output: {LOG}")


def main(a):
    if a not in ([], ["--dry-run"], ["--install"]):
        sys.exit(__doc__)
    if a == ["--install"]:
        return install()
    d = digest(read_main(), datetime.date.today())
    if not d:
        return print("No findings in the last 7 days: no ticket.")
    title, text = d
    if a == ["--dry-run"]:
        return print(f"{title}\n\n{text}")
    sys.path.insert(0, HERE)
    import ticket
    pid = ticket.project_id()
    for i in ticket.rows(f"/projects/{pid}/work-items/?per_page=100"):
        if i["name"] == title:
            return print(f"{ticket.PROJECT}-{i['sequence_id']} is already there: {title}")
    i = ticket.call("POST", f"/projects/{pid}/work-items/", {"name": title, "description_html": ticket.to_html(text)})
    key = f"{ticket.PROJECT}-{i['sequence_id']}"
    print(f"{key}  {ticket.WEB}/browse/{key}/")


if __name__ == "__main__":
    main(sys.argv[1:])

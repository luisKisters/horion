#!/usr/bin/env python3
"""A weekly digest of the findings log as one Plane ticket: the lines that reached main in the 7 days before today.

  scripts/findings-digest.py --dry-run     print the digest, change nothing
  scripts/findings-digest.py               make the ticket "Findings digest, <first day> to <yesterday>"
                                           (nothing happens when that ticket is already there)
  scripts/findings-digest.py --install     run it every Monday at 09:00 on this Mac (a LaunchAgent)

The digest groups the week's lines by area, most findings first, and lists every
"own ticket" line that names no ticket number (findings/README.md asks for one).
The LaunchAgent takes this script and ticket.py fresh from origin/main each week,
so it does not depend on the branch a checkout is on. Its output: ~/.horion/findings-digest.log
"""
import datetime, os, re, subprocess, sys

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


def added(diff):
    """The findings lines that a `git log -p` of findings/ adds, per file."""
    files, name = {}, None
    for line in diff.splitlines():
        if line.startswith("+++ "):
            m = re.fullmatch(r"\+\+\+ b/findings/(.+)\.md", line)
            name = m.group(1) if m and m.group(1) != "README" else None
        elif name and line.startswith("+"):
            files[name] = files.get(name, "") + line[1:] + "\n"
    return [f for n, text in files.items() for f in parse(n, text)]


def days(today):
    """The 7 whole days before today: (first, last). Runs on the same weekday cover each day once."""
    return today - datetime.timedelta(days=7), today - datetime.timedelta(days=1)


def digest(week, today):
    """(title, text) for the findings that reached main in days(today), or None when there are none."""
    first, last = (d.isoformat() for d in days(today))
    if not week:
        return None
    areas = {}
    for f in week:
        areas.setdefault(f["area"], []).append(f)
    open_ = [f for f in week if not_fixed(f)]
    high = [f for f in open_ if f["severity"] == "high"]
    lines = [f"{len(week)} findings reached main from {first} to {last}, from {len({f['branch'] for f in week})} branches. "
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
    return f"Findings digest, {first} to {last}", "\n".join(lines)


def read_week(today):
    """The findings lines that reached origin/main in days(today), by the day they merged, not their date."""
    first, last = days(today)
    git = ["git", "-C", REPO]
    subprocess.run(git + ["fetch", "-q", "origin", "main"], check=True)  # the job fetches too, for git archive
    return added(subprocess.run(git + ["log", "origin/main", "--first-parent", "--diff-merges=first-parent", "-p",
                                       "--format=", f"--since={first} 00:00:00", f"--until={last} 23:59:59", "--", ":(top)findings/"],
                                check=True, capture_output=True, text=True).stdout)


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
  <key>StandardOutPath</key><string>{escape(LOG)}</string><key>StandardErrorPath</key><string>{escape(LOG)}</string>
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
    os.makedirs(os.path.dirname(path), exist_ok=True)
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
    today = datetime.date.today()
    d = digest(read_week(today), today)
    if not d:
        return print("No findings in the 7 days before today: no ticket.")
    title, text = d
    if a == ["--dry-run"]:
        return print(f"{title}\n\n{text}")
    sys.path.insert(0, HERE)
    import ticket
    ticket.HERE = REPO  # the LaunchAgent runs a copy from a temp folder: .env is found from the checkout
    pid = ticket.project_id()
    for i in ticket.rows(f"/projects/{pid}/work-items/?per_page=100"):
        if i["name"] == title:
            return print(f"{ticket.PROJECT}-{i['sequence_id']} is already there: {title}")
    i = ticket.call("POST", f"/projects/{pid}/work-items/", {"name": title, "description_html": ticket.to_html(text)})
    key = f"{ticket.PROJECT}-{i['sequence_id']}"
    print(f"{key}  {ticket.WEB}/browse/{key}/")


if __name__ == "__main__":
    main(sys.argv[1:])

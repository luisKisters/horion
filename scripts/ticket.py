#!/usr/bin/env python3
"""Tickets for Horion live in Plane (project HORION). This is the one command agents use for them.

  scripts/ticket.py list                               open tickets
  scripts/ticket.py show HORION-12                     title, state, path, text
  scripts/ticket.py new "<title>" [--path fix|visual|project] [--parent HORION-3] [--body "<text>"]
  scripts/ticket.py body HORION-12 <file>              replace the text with the file's contents
                                                       (the old text is saved first, see COPIES)
  scripts/ticket.py start HORION-12                    state: In Progress
  scripts/ticket.py done HORION-12                     state: Done (after the PR is merged)

The Plane key comes from $PLANE_TOKEN, or from a line PLANE_TOKEN=<key> in .env in the main checkout
(worktrees share it; the file is made readable only by you). It is never printed.
Text: one paragraph per line; lines that start with "- " become a list, "# " to "### " a heading, **x** bold.
"""
import html, json, os, re, subprocess, sys, time, urllib.error, urllib.request

WORKSPACE, PROJECT = "luis-projects", "HORION"
API = f"https://api.plane.so/api/v1/workspaces/{WORKSPACE}"
WEB = f"https://app.plane.so/{WORKSPACE}"
PATHS = {"fix": "fix", "visual": "visual change", "project": "project"}
COPIES = os.path.expanduser("~/.horion/ticket-copies")  # old text before each `body`; restore with `body <key> <copy>.txt`


HERE = os.path.dirname(os.path.abspath(__file__))


def main_checkout():
    """The main checkout, where .env is. Worktrees share its .git. The weekly digest runs a copy from a temp folder
    with the main checkout as its working folder, so that is the second place to look."""
    for d in (HERE, "."):
        r = subprocess.run(["git", "-C", d, "rev-parse", "--path-format=absolute", "--git-common-dir"],
                           capture_output=True, text=True)
        if r.returncode == 0:
            return os.path.dirname(r.stdout.strip())
    return None


def token():
    t = os.environ.get("PLANE_TOKEN", "").strip()
    if t:
        return t
    repo = main_checkout()
    path, text = os.path.join(repo or "", ".env"), ""
    if repo and os.path.isfile(path):
        with open(path) as f:
            text = f.read()
    found = re.findall(r"(?m)^[ \t]*(?:export[ \t]+)?PLANE_TOKEN[ \t]*=[ \t]*(.*?)[ \t]*$", text)
    t = found[-1].strip("'\"") if found else ""  # the last line wins, as when a shell reads the file
    if not t:
        sys.exit(f"No Plane key: set PLANE_TOKEN, or add a line PLANE_TOKEN=<key> to "
                 f"{path if repo else '.env in the main checkout'}.")
    if os.stat(path).st_mode & 0o077:
        os.chmod(path, 0o600)
    return t


def call(method, path, body=None):
    req = urllib.request.Request(API + path, method=method,
                                 data=json.dumps(body).encode() if body is not None else None,
                                 headers={"X-API-Key": token(), "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        sys.exit(f"Plane answered {e.code} for {method} {path}: {e.read().decode()[:300]}")


def rows(path):
    """Every row of a list, following Plane's pages (100 rows each)."""
    out, cursor = [], None
    while True:
        d = call("GET", path + (("&" if "?" in path else "?") + f"cursor={cursor}" if cursor else ""))
        if not isinstance(d, dict):
            return out + d
        out += d["results"]
        cursor = d.get("next_cursor")
        if not d.get("next_page_results") or not cursor:
            return out


def project_id():
    for p in rows("/projects/"):
        if p["identifier"] == PROJECT:
            return p["id"]
    sys.exit(f"No Plane project {PROJECT} in workspace {WORKSPACE}.")


def by_name(pid, kind, name):
    for x in rows(f"/projects/{pid}/{kind}/"):
        if x["name"].lower() == name.lower():
            return x["id"]
    sys.exit(f"Plane project {PROJECT} has no {kind[:-1]} named '{name}'.")


def item(key):
    if not re.fullmatch(rf"{PROJECT}-\d+", key):
        sys.exit(f"'{key}' is not a ticket key like {PROJECT}-12.")
    return call("GET", f"/work-items/{key}/?expand=state,labels")


def inline(s):
    return re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", html.escape(s))


def to_html(text):
    out, in_list = [], False
    for line in text.splitlines():
        line = line.strip()
        if line.startswith("- "):
            out.append(("" if in_list else "<ul>") + f"<li>{inline(line[2:])}</li>")
            in_list = True
            continue
        if in_list:
            out.append("</ul>")
            in_list = False
        head = re.match(r"(#{1,3}) +(.+)", line)
        if head:
            n = len(head.group(1))
            out.append(f"<h{n}>{inline(head.group(2))}</h{n}>")
        elif line:
            out.append(f"<p>{inline(line)}</p>")
    return "".join(out) + ("</ul>" if in_list else "")


def to_text(h):
    h = re.sub(r"<li[^>]*>", "- ", h or "")
    h = re.sub(r"<h(\d)[^>]*>", lambda m: "#" * int(m.group(1)) + " ", h)
    h = re.sub(r"</?(strong|b)>", "**", h)
    h = re.sub(r"</(p|li|h\d|div)>|<br ?/?>", "\n", h)
    return re.sub(r"\n{2,}", "\n", html.unescape(re.sub(r"<[^>]+>", "", h))).strip()


def name_of(x):
    return x["name"] if isinstance(x, dict) else str(x)


def line(i):
    labels = ", ".join(name_of(l) for l in i.get("labels") or [])
    return f"{PROJECT}-{i['sequence_id']}  [{name_of(i['state'])}]  {i['name']}" + (f"  ({labels})" if labels else "")


def set_state(key, name):
    pid = project_id()
    call("PATCH", f"/projects/{pid}/work-items/{item(key)['id']}/", {"state": by_name(pid, "states", name)})
    print(f"{key}: {name}")


def main(a):
    if not a or "-h" in a or "--help" in a:
        sys.exit(__doc__)
    cmd, a = a[0], a[1:]
    if cmd == "list":
        pid = project_id()
        for i in sorted(rows(f"/projects/{pid}/work-items/?expand=state,labels&per_page=100"),
                        key=lambda i: i["sequence_id"]):
            if isinstance(i["state"], dict) and i["state"].get("group") in ("completed", "cancelled"):
                continue
            print(line(i))
    elif cmd == "show" and len(a) == 1:
        i = item(a[0])
        print(line(i))
        print(f"{WEB}/browse/{a[0]}/")
        text = to_text(i.get("description_html"))
        if text:
            print("\n" + text)
    elif cmd == "new" and a:
        title, opts = a[0], dict(zip(a[1::2], a[2::2]))
        if title.startswith("--") or len(a) % 2 == 0 or set(opts) - {"--path", "--parent", "--body"}:
            sys.exit(__doc__)
        pid = project_id()
        body = {"name": title}
        if "--path" in opts:
            if opts["--path"] not in PATHS:
                sys.exit("--path is one of: fix, visual, project")
            body["labels"] = [by_name(pid, "labels", PATHS[opts["--path"]])]
        if "--parent" in opts:
            body["parent"] = item(opts["--parent"])["id"]
        if "--body" in opts:
            body["description_html"] = to_html(opts["--body"])
        i = call("POST", f"/projects/{pid}/work-items/", body)
        key = f"{PROJECT}-{i['sequence_id']}"
        print(f"{key}  {WEB}/browse/{key}/")
    elif cmd == "body" and len(a) == 2:
        new = to_html(open(a[1]).read())
        if not new:
            sys.exit(f"{a[1]} is empty: the text of {a[0]} stays as it is.")
        pid, i = project_id(), item(a[0])
        old = i.get("description_html") or ""
        if old.strip():
            os.makedirs(COPIES, exist_ok=True)
            copy = base = os.path.join(COPIES, f"{a[0]}-{time.strftime('%Y%m%d-%H%M%S')}")
            n = 1
            while os.path.exists(copy + ".html"):  # two replacements in one second keep both copies
                n += 1
                copy = f"{base}-{n}"
            with open(copy + ".html", "w") as f:
                f.write(old)  # all of it, also what to_text drops (links, code, pictures)
            if to_text(old):
                with open(copy + ".txt", "w") as f:
                    f.write(to_text(old) + "\n")
            print(f"{a[0]}  {i['name']}: old text saved to {copy}.{'txt' if to_text(old) else 'html'}")
        call("PATCH", f"/projects/{pid}/work-items/{i['id']}/", {"description_html": new})
        print(f"{a[0]}  {i['name']}: text replaced")
    elif cmd == "start" and len(a) == 1:
        set_state(a[0], "In Progress")
    elif cmd == "done" and len(a) == 1:
        set_state(a[0], "Done")
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])

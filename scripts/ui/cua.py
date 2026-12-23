"""The one file that knows which Cua is installed: the Cua Spaces app (`cua do`) or cua-driver. Both send real clicks and keys.
Points are screen points from the top left. Every action is one call of the command line tool, about a second."""
import json, os, re, shutil, subprocess, time
from collections import namedtuple

SPACES = "/Applications/Cua Spaces.app/Contents/MacOS/cua"
Element = namedtuple("Element", "role name value x y w h")


class NotSetUp(Exception):
    """Cua is missing on this Mac, or may not use the screen."""


def run(*args, timeout=40):
    r = subprocess.run(args, capture_output=True, text=True, timeout=timeout)
    if r.returncode != 0:
        raise RuntimeError(f"cua failed: {' '.join(args[1:6])}: {(r.stderr or r.stdout).strip()[:300]}")
    return r.stdout


def find():
    """The Cua of this Mac, ready to use."""
    os.environ["PATH"] += os.pathsep + os.path.expanduser("~/.local/bin")
    if os.path.exists(SPACES):
        return Spaces()
    if shutil.which("cua-driver"):
        return Driver()
    raise NotSetUp("no Cua on this Mac: install the Cua Spaces app, or cua-driver (https://cua.ai/docs/cua-driver/quickstart)")


class Spaces:
    holds_keys = False     # `cua do drag` cannot hold a key
    loses_keys = True      # 1 of 19 by `key`, 2 of 9 by `type` (23 Dec 2026, cua 0.31.26); cua-driver on the Air lost 0 of 24

    def __init__(self):
        if "host" not in self.do("status"):
            raise NotSetUp("Cua Spaces does not control this Mac: run `cua do-host-consent`, then `cua do switch host`")
        self.scale = None

    def ready(self, x, y, pointer):
        """Cua clicks in pixels of its own, smaller screenshot, not in points. One move of the pointer tells how large they are.
        It moves only over the app in front, so x, y is a point of Horion's window. pointer() tells where the pointer is
        (`cua do cursor` answers with half of it on a Retina screen)."""
        if not self.scale:
            self.do("move", round(x), round(y))
            time.sleep(0.3)
            self.scale = x / max(pointer()[0], 1)
            self.do("move", *self.px(x, y))
            time.sleep(0.3)
            if max(abs(a - b) for a, b in zip((x, y), pointer())) > 2:
                self.scale = None
                raise RuntimeError("the mouse does not go where Cua sends it (somebody moved it?)")

    def do(self, *args):
        out = run(SPACES, "do", "--no-record", *[str(a) for a in args])
        if out.startswith("❌"):      # it says so and still exits with 0
            raise RuntimeError(out[:300])
        return out

    def px(self, *points):
        if not self.scale:      # measured by `ready`, which needs Horion in front
            raise RuntimeError("another app keeps the front, and Cua Spaces cannot click before it is measured: try again later")
        return [round(p * self.scale) for p in points]

    def click(self, x, y, count=1, button="left", behind=False):
        self.do("dclick" if count == 2 else "click", *self.px(x, y), *([button] if button != "left" else []))

    def drag(self, x1, y1, x2, y2, hold=None, outside=False):
        self.do("drag", *self.px(x1, y1, x2, y2))

    def scroll(self, x, y, direction, amount):
        self.do("move", *self.px(x, y))
        self.do("scroll", direction, amount)

    def keys(self, combo):
        self.do("hotkey" if "+" in combo else "key", combo)

    def type(self, text):
        self.do("type", text)

    def tree(self, pid, window):
        # its own window ids; a hidden window has none. A line: id, app, title, frame, two spaces between them
        own = [l.split()[0] for l in self.do("window", "ls", "Horion").splitlines() if re.split(r"\s{2,}", l.strip())[1:2] == ["Horion"]]
        if not own:
            return []
        nodes = json.loads(self.do("--json", "a11y", "tree", "--window", own[0]))["nodes"]
        return [Element(n["role"], n["name"] or "", str(n["value"] or ""), *n["bounds"]) for n in nodes if n["bounds"]]

    def picture(self, pid, window, path):
        run("screencapture", "-x", "-o", f"-l{window}", path)      # that window only


class Driver:
    holds_keys, loses_keys = True, False
    SESSION = "horion-check"

    def __init__(self):
        if run("cua-driver", "permissions", "status").count("✅ on") < 2:
            raise NotSetUp("cua-driver lacks Accessibility or Screen Recording: run cua-driver permissions grant")
        if subprocess.run(["cua-driver", "status"], capture_output=True).returncode != 0:
            subprocess.Popen(["cua-driver", "serve"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            for _ in range(20):
                time.sleep(0.5)
                if subprocess.run(["cua-driver", "status"], capture_output=True).returncode == 0:
                    break
        # a recording cua-driver would save pictures of the desktop with every key press
        if self.call("get_recording_state")["enabled"]:
            raise NotSetUp("cua-driver is recording: run cua-driver recording stop first")
        self.scale = self.call("get_screen_size")["scale_factor"]
        # Cua's own drawn pointer glides to every action: 0.6 s for a key, 0.08 s without it. Only for this session; the real mouse still moves.
        self.call("set_agent_cursor_enabled", enabled=False, session=self.SESSION)

    def ready(self, x, y, pointer):
        pass

    def call(self, tool, **args):
        return json.loads(run("cua-driver", "call", tool, json.dumps(args)))

    def act(self, tool, **args):
        self.call(tool, scope="desktop", session=self.SESSION, **args)

    def at(self, x, y, prefix=""):
        return {prefix + "x": round(x * self.scale), prefix + "y": round(y * self.scale)}

    def click(self, x, y, count=1, button="left", behind=False):
        """behind: Horion is not the app in front (its menu is open while it is hidden). cua-driver refuses such a click unless told."""
        # its double_click knows no desktop points
        self.act("click", count=count, button=button, **({"delivery_mode": "foreground"} if behind else {}), **self.at(x, y))

    def drag(self, x1, y1, x2, y2, hold=None, outside=False):
        """outside: the end is not over Horion."""
        self.act("drag", **({"delivery_mode": "foreground"} if outside else {}), **({"modifier": [hold]} if hold else {}), **self.at(x1, y1, "from_"), **self.at(x2, y2, "to_"))

    def scroll(self, x, y, direction, amount):
        self.act("scroll", direction=direction, amount=amount, **self.at(x, y))

    def keys(self, combo):
        parts = combo.replace("backspace", "delete").split("+")      # its name for the key above Return
        if len(parts) > 1:
            self.act("hotkey", keys=parts)
        else:
            self.act("press_key", key=combo)

    def type(self, text):
        self.act("type_text", text=text)

    def tree(self, pid, window):
        d = self.call("get_window_state", pid=pid, window_id=window, include_screenshot=False, tree_format="elements", max_elements=2000, timeout_ms=3000)
        return [Element(e.get("subrole") or e["role"], e.get("label") or "", str(e.get("value") or ""), f["x"], f["y"], f["w"], f["h"])
                for e in d.get("elements", []) + d.get("observations", []) if (f := e.get("frame"))]

    def picture(self, pid, window, path):
        self.call("get_window_state", pid=pid, window_id=window, include_accessibility_tree=False, include_screenshot=True, screenshot_out_file=path)

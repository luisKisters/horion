"""Horion as a check sees it: find an element by its name, click it, press keys, wait for what must be true.
A check never names a pixel. A click lands only when Horion's own window is in front at that point."""
import os, re, subprocess, time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TMP = os.path.join(ROOT, "artifacts", "tmp")
BIN = os.path.join(ROOT, "build/Horion.app/Contents/MacOS/Horion")
MAC = os.path.join(TMP, "ui-mac")
# Where every check starts: x y width height from the bottom left, then the screen it was measured on. Left of the corner where macOS
# shows its banners: they lie over the window, take the click, and cannot be seen from outside.
# HORION_UI_FRAME: another place for one run, when something that nobody may click lies over this one.
FRAME = os.environ.get("HORION_UI_FRAME", "0 90 1290 900 0 0 1680 1019 ")
EVENT = re.compile(r"^(?P<title>.*), (?P<day>\w{3} \w{3} \d+), (?P<h1>\d\d):(?P<m1>\d\d)–(?P<h2>\d\d):(?P<m2>\d\d)$")
FIELDS = ("AXTextField", "AXTextArea", "text_field", "textfield", "text_area", "textarea")


class Failed(Exception):
    """Something that must be true is not."""


class TakenOver(Exception):
    """Somebody uses the mouse: the whole run stops at once."""


class Skipped(Exception):
    """This Mac cannot run the check, and that says nothing about Horion."""


def saved_frame(value=None):
    """Where Horion's window opens. The demo shares this with the person's Horion: run.py reads it before the checks and writes it back."""
    where = "com.luiskisters.horion", "NSWindow Frame main"
    if value is None:
        return subprocess.run(["defaults", "read", *where], capture_output=True, text=True).stdout.rstrip("\n")
    subprocess.run(["defaults", "write", *where, "-string", value] if value else ["defaults", "delete", *where], capture_output=True)


class Horion:
    bundle = os.path.join(ROOT, "build/Horion.app")

    def __init__(self, cua):
        self.cua, self.app, self.pointer, self.bar = cua, None, None, None

    def start(self, *flags, restore=False):
        """Starts Horion on the demo week with these flags; one that runs is quit first. restore: as on a Mac where System Settings keeps the
        windows of an app that quits. The other checks start without them: one check must not decide how the next one begins."""
        self.stop()
        if not restore:
            saved_frame(FRAME)
        remembers = ["-NSQuitAlwaysKeepsWindows", "YES"] if restore else ["-ApplePersistenceIgnoreState", "YES"]
        self.app = subprocess.Popen([BIN, "--demo", "--no-open-links", *remembers, *flags], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.until("Horion shows its window", lambda: self.state()["window"], 20)
        x, y, w, h = map(int, self.mac("frame").split())
        self.come_to_front((x + 300, y + 22))
        self.cua.ready(x + w / 3, y + h / 3, lambda: [int(v) for v in self.mac("pointer").split()])

    def come_to_front(self, header):
        """A question of macOS that waits for its answer keeps the front when Horion starts. One click on Horion's own header, between the
        title and the view switch where nothing reacts, brings Horion forward, as a person does it. The question is never touched."""
        end = time.time() + 3
        while not self.state()["active"] and time.time() < end:
            time.sleep(0.15)
        if not self.state()["active"]:
            print("      another app kept the front: one click on Horion's header")
            self.guard(header)      # only when the point is Horion's
            self.cua.click(*header, behind=True)
            self.acted(header)
            self.until("Horion is in front after a click on it", lambda: self.state()["active"], 3)
            time.sleep(1)
            if not self.state()["active"]:
                raise Failed("Horion stays in front after the click (another app took the front back)")

    def stop(self):
        if self.app:
            self.app.terminate()
            try:
                self.app.wait(10)
            except subprocess.TimeoutExpired:
                self.app.kill()
            self.app = None

    # What is true now

    def mac(self, *args):
        r = subprocess.run([MAC, args[0], str(self.app.pid), *[str(a) for a in args[1:]]], capture_output=True, text=True)
        return r.stdout.strip() if r.returncode == 0 else ""      # not up yet, or gone

    def state(self):
        """hidden, active, window (on screen), menu (open): True or False. windows: how many Horion has."""
        d = {k: v == "1" for k, v in (p.split("=") for p in self.mac("state").split() if "=" in p)}
        return {"hidden": False, "active": False, "window": False, "menu": False, **d, "windows": len(self.main())}

    def windows(self):
        """(number, layer, on screen, width, height) of each window."""
        return [tuple(int(float(v)) for v in l.split()) for l in self.mac("windows").splitlines()]

    def main(self):
        """The main windows, also hidden ones: there must never be two. The app has small helper windows too."""
        return [w for w in self.windows() if w[1] == 0 and w[3] >= 890 and w[4] >= 590]

    def tree(self):
        """Everything on screen that has a name or a value. Never empty: then the wrong window was read, and nothing would be "gone"."""
        left, _, width, _ = map(int, self.mac("frame").split() or (0, 0, 0, 0))
        # the strip of days holds some more days on both sides of the window: they are not on screen
        seen = lambda e: not width or left <= e.x + e.w / 2 <= left + width
        return self.until("Horion's window can be read", lambda: [e for e in self.cua.tree(self.app.pid, self.main()[0][0]) if seen(e)])

    def evidence(self, path):
        """After a failure: a picture of Horion's window, and what every element is called."""
        self.cua.picture(self.app.pid, self.main()[0][0], path + ".png")
        with open(path + ".txt", "w") as f:
            f.writelines(f"{e.role}  “{e.name}”  {e.value[:60]!r}  {e.x:.0f},{e.y:.0f} {e.w:.0f}x{e.h:.0f}\n" for e in self.tree())

    def named(self, name, role=None):
        """Every element with this name. A compiled pattern matches with search."""
        hit = name.search if hasattr(name, "search") else lambda n: n == name
        return [e for e in self.tree() if hit(e.name) and e.w > 0 and e.h > 0 and (role is None or role.lower() in e.role.lower())]

    def switch(self, name):
        """The switch of this name, not the text beside it."""
        return self.until(f"the switch “{name}” is on screen", lambda: [e for e in self.named(name) if re.search("toggle|switch|check", e.role.lower())])[0]

    def inside(self, name):
        """This element lies in the window, not above or below it: the month keeps some weeks more on both sides."""
        _, top, _, height = map(int, self.mac("frame").split() or (0, 0, 0, 0))
        return any(top <= e.y and e.y + e.h <= top + height for e in self.named(name))

    def fields(self):
        """The texts in the text fields."""
        return [e.value for e in self.tree() if e.role in FIELDS]

    def opened(self, title):
        """The column shows this event."""
        self.until(f"“{title}” is open", lambda: title in self.fields())

    # Waiting. The first thing that does not become true ends the check.

    def until(self, what, test, seconds=6):
        end = time.time() + seconds
        while not (got := test()):
            if time.time() > end:
                raise Failed(what)
            time.sleep(0.15)
        return got

    def see(self, name, role=None):
        return self.until(f"“{getattr(name, 'pattern', name)}” is on screen", lambda: self.named(name, role))[0]

    def gone(self, name):
        self.until(f"“{getattr(name, 'pattern', name)}” is gone", lambda: not self.named(name))

    def middle(self, target):
        """The point to click for a name, an element or a point."""
        if type(target) is tuple:
            return target
        if hasattr(target, "role"):
            return target.x + target.w / 2, target.y + target.h / 2
        last = None
        while (e := self.see(target)) and (at := (e.x + e.w / 2, e.y + e.h / 2)) != last:      # a sliding week or month comes to rest first
            last = at
        return at

    # Input

    def guard(self, *points, bar=False):
        """No click or key goes to another app, and a person who takes the mouse stops the run. bar: it is for the system, not the window."""
        if self.pointer and self.mac("pointer") != self.pointer:
            raise TakenOver
        for x, y in () if bar else points:
            if (at := self.mac("at", round(x), round(y))) != "mine=1":
                raise Failed(f"Horion is in front at the point to click ({at})")
        if not points and not bar:
            self.until("Horion is in front when a key is pressed", lambda: self.state()["active"], 3)

    def acted(self, at=None):
        """After every click or key. at: where a click must have landed."""
        time.sleep(0.1)      # it settles before the next look, and no person is faster
        self.pointer = self.mac("pointer")
        if at and max(abs(a - b) for a, b in zip(at, map(int, self.pointer.split()))) > 2:
            raise Failed(f"the mouse is at {at[0]:.0f} {at[1]:.0f} after the click (it is at {self.pointer})")

    def click(self, target, count=1, button="left"):
        """A real click on an element, given by itself or by its name, or on a point."""
        p = self.middle(target)
        self.guard(p)
        self.cua.click(*p, count, button, behind=not self.state()["active"])
        self.acted(p)

    def click_menu_bar(self):
        """A real click on Horion's item in the menu bar. The bar belongs to the system, so Horion need not be in front."""
        if self.state()["window"]:      # a hidden Horion has nothing to read: its item stays where it was
            own = lambda: [e for e in self.tree() if e.y < 12 and re.search("menubaritem|menuextra", e.role.lower().replace("_", ""))]
            e = max(self.until("Horion's item in the menu bar can be found", own), key=lambda e: e.x)      # right of the app's own menus
            self.bar = self.middle(e)
        p = self.bar
        if cover := self.mac("cover", round(p[0]), round(p[1])):
            raise Skipped(f"{cover} covers Horion's item in the menu bar on this Mac")
        self.guard(p, bar=True)
        self.cua.click(*p)
        self.acted(p)

    def menu(self, target, row):
        """A right-click there, then the row of the menu that starts with these letters. macOS draws the menu: it is no part of the window."""
        self.click(target, button="right")
        self.until("the right-click opens a menu", lambda: self.state()["menu"])
        self.type(row)
        self.keys("enter")
        self.until("the menu closes", lambda: not self.state()["menu"])

    def drag(self, a, b, hold=None):
        """hold: a key held all the way, "option"."""
        if hold and not self.cua.holds_keys:
            raise Skipped(f"Cua Spaces cannot hold {hold} while it drags: run this on the MacBook Air")
        a, b = self.middle(a), self.middle(b)
        self.guard(a, b)
        self.cua.drag(*a, *b, hold)
        self.acted(b)

    def resize(self, width, height):
        """Drags the window's lower right corner until it is this large."""
        x, y, w, h = map(int, self.mac("frame").split())
        corner, to = (x + w - 2, y + h - 2), (x + width - 2, y + height - 2)
        self.guard(corner)      # the end may lie outside: the drag stays Horion's
        self.cua.drag(*corner, *to, outside=True)
        self.acted(to)
        self.until(f"the window is {width} x {height}", lambda: [abs(int(v) - n) < 4 for v, n in zip(self.mac("frame").split()[2:], (width, height))] == [True, True])

    def scroll(self, target, direction, amount=3):
        p = self.middle(target)
        self.guard(p)
        self.cua.scroll(*p, direction, amount)
        self.acted()

    def roll(self, target, direction, test):
        """Turns the wheel over this point, a little at a time, until the test is true: how far one notch goes depends on the Mac."""
        p = self.middle(target)
        for _ in range(16):
            self.scroll(p, direction, 12)
            time.sleep(0.6)      # it comes to rest on a whole day or week
            if test():
                return
        raise Failed(f"the wheel gets there ({direction})")

    def keys(self, *combos):
        """Keys for Horion: "j", "enter", "cmd+f"."""
        for k in combos:
            self.guard()
            self.cua.keys(k)
            self.acted()

    def anywhere(self, combo):
        """A global shortcut: pressed whatever app is in front."""
        self.guard(bar=True)
        self.cua.keys(combo)
        self.acted()

    def type(self, text):
        self.guard()
        self.cua.type(text)
        self.acted()

    # The time grid

    def slot(self, day, time_):
        """The point of a time on a day of the week on screen ("Thu Oct 1", "14:15"), read from the events around it."""
        ev = [(m, e) for e in self.tree() if (m := EVENT.match(e.name)) and "button" in e.role.lower()]
        start = lambda m: int(m["h1"]) * 60 + int(m["m1"])
        # the right column lists events too, one below the other: the grid's are as tall as they are long
        length = lambda m: int(m["h2"]) * 60 + int(m["m2"]) - start(m)
        grid = [(m, e) for m, e in ev if length(m) >= 60]
        if not grid:
            raise Failed("the grid shows an event of an hour or more")
        first, last = min(grid, key=lambda p: start(p[0])), max(grid, key=lambda p: start(p[0]))
        per_minute = (last[1].y - first[1].y) / (start(last[0]) - start(first[0]))
        column = max((e for m, e in grid if m["day"] == day), key=lambda e: e.w)
        h, m = map(int, time_.split(":"))
        return column.x + column.w / 2, first[1].y + (h * 60 + m - start(first[0])) * per_minute

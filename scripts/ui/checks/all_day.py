"""An all-day event is dragged into the hours and back, its end is pulled, and 3 shows three days"""


def check(app):
    name = "Quarterly check-in, Wed Sep 30"
    chip = lambda: app.see(f"{name}, all day")
    c, row = chip(), chip().y
    middle = lambda e: (e.x + e.w / 2, e.y + e.h / 2)

    app.drag(middle(c), app.slot("Wed Sep 30", "10:00"))
    timed = app.see(f"{name}, 10:00–11:00")
    app.drag(middle(timed), (timed.x + timed.w / 2, row + c.h / 2))
    c = chip()

    app.drag((c.x + c.w - 2, c.y + c.h / 2), (c.x + c.w * 1.6, c.y + c.h / 2))
    app.until("its end pulled makes it longer", lambda: chip().w > c.w * 1.8)
    app.keys("cmd+z")
    app.until("one undo makes it short again", lambda: chip().w < c.w * 1.2)

    app.keys("escape", "3")
    app.until("3 makes the days wider", lambda: [e for e in app.tree() if "button" in e.role.lower() and ", all day" in e.name and e.w > c.w * 1.8])

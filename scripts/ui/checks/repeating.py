"""A repeating event: delete and change this one, this and following, and all; each time the right ones change"""
THIS = "Sun Oct 18"
DAYS = THIS, "Sun Sep 27", "Sun Oct 11", "Sun Oct 25"
AT = "09:45–11:30", "10:00–11:45", "10:15–12:00"      # 15 minutes later each time


def check(app):
    def runs(what, this, before, after):
        """The time of the run on October 18, on the two Sundays before it and on the one after it; None: no run."""
        def true():
            names = [e.name for e in app.tree() if e.name.startswith(("Long run, Sun", "Flat dinner, Sun Oct 18"))]
            runs = [f"Long run, {day}, {t}" for day, t in zip(DAYS, (this, before, before, after)) if t]
            return sorted(n for n in names if any(d in n for d in DAYS)) == sorted(runs + ["Flat dinner, Sun Oct 18, 19:00–20:00"])
        app.until(what, true)

    def answer(time_, key, button):
        app.click(f"Long run, {THIS}, {time_}")
        app.keys(key)
        app.click(app.see(button, "button"))

    app.keys("m")      # a month shows them all
    runs("a run each Sunday", AT[0], AT[0], AT[0])
    for button, *want in (("This event", None, AT[0], AT[0]), ("This and following", None, AT[0], None), ("All events", None, None, None)):
        answer(AT[0], "backspace", button)
        runs(f"Delete, {button}", *want)
        app.keys("cmd+z")
        runs(f"⌘Z after Delete, {button}", AT[0], AT[0], AT[0])

    # Horion offers no ⌘Z for a change to several events, so each one goes on from the last
    answer(AT[0], "alt+down", "This event")
    runs("15 minutes later, This event", AT[1], AT[0], AT[0])
    app.keys("escape", "cmd+z")
    runs("⌘Z after a change to one", AT[0], AT[0], AT[0])
    answer(AT[0], "alt+down", "This and following")
    runs("15 minutes later, This and following", AT[1], AT[0], AT[1])
    app.keys("escape")
    answer(AT[1], "alt+down", "All events")
    runs("15 minutes later, All events", AT[2], AT[2], AT[2])

"""Month: drag an event to another day, undo, double-click a free day for an all-day event, the wheel moves the weeks"""


def check(app):
    app.keys("m")
    a = app.see("Deep work, Mon Oct 5, 08:00–09:45", "button")
    b = app.see("Standup, Tue Oct 6, 10:00–10:30", "button")
    day, y = b.x - a.x, a.y + a.h / 2

    app.drag((a.x + 40, y), (a.x + 40 + 2 * day, y))
    app.see("Deep work, Wed Oct 7, 08:00–09:45")
    app.keys("escape", "cmd+z")
    app.see("Deep work, Mon Oct 5, 08:00–09:45")
    app.gone("Deep work, Wed Oct 7, 08:00–09:45")

    # above the events, right of the number: free on every day
    free = type(a)("", "", "", a.x + day * 0.6, a.y - 22, 20, 14)
    app.click(free, 2)
    app.see("New event, Mon Oct 5, all day")
    app.type("Water the plants")
    app.keys("enter", "escape")
    app.see("Water the plants, Mon Oct 5, all day")

    top = lambda: app.see("Standup, Tue Oct 6, 10:00–10:30", "button").y
    before = top()
    app.scroll("Standup, Tue Oct 6, 10:00–10:30", "up", 1)
    app.until("the wheel moves the weeks", lambda: top() > before + 60)

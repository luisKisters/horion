"""A drag moves an event to another day, a drag at an edge makes it longer; ⌘Z takes each one back"""


def check(app):
    first, moved = "Lunch, Thu Oct 1, 13:00–14:00", "Lunch, Fri Oct 2, 13:00–14:00"
    app.drag(first, app.slot("Fri Oct 2", "13:30"))
    e = app.see(moved, "button")
    app.gone(first)

    x = e.x + e.w / 2
    app.drag((x, e.y + e.h - 2), app.slot("Fri Oct 2", "14:30"))
    longer = app.see("Lunch, Fri Oct 2, 13:00–14:30", "button")
    app.drag((x, longer.y + 2), app.slot("Fri Oct 2", "12:30"))
    app.see("Lunch, Fri Oct 2, 12:30–14:30")

    app.keys("escape", "cmd+z")
    app.see("Lunch, Fri Oct 2, 13:00–14:30")
    app.keys("cmd+z")
    app.see(moved)
    app.keys("cmd+z")
    app.see(first)
    app.gone(moved)

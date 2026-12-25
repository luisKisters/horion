"""A drag with ⌥ held copies the event and leaves the first one where it was; ⌘Z takes the copy away"""


def check(app):
    app.drag("Lunch, Thu Oct 1, 13:00–14:00", app.slot("Fri Oct 2", "13:30"), hold="option")
    app.see("Lunch, Fri Oct 2, 13:00–14:00")
    app.see("Lunch, Thu Oct 1, 13:00–14:00")
    app.keys("cmd+z")
    app.gone("Lunch, Fri Oct 2, 13:00–14:00")
    app.see("Lunch, Thu Oct 1, 13:00–14:00")

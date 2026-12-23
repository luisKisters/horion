"""The week scrolls sideways to later days and back; in a narrow window it moves for an event under the column, and back"""


def check(app):
    monday, lunch, later = "Team lunch, Mon Sep 28, 12:00–13:40", "Lunch, Thu Oct 1, 13:00–14:00", "Standup, Tue Oct 6, 10:00–10:30"
    app.see(monday)
    middle = app.middle(lunch)
    app.roll(middle, "right", lambda: app.named(later))
    app.gone(monday)
    app.roll(middle, "left", lambda: app.named(monday))
    app.see(monday)

    # a narrow window: the column lies over Friday to Sunday
    dinner = "Flat dinner, Sun Oct 4, 19:00–20:00"
    x, y, w, h = map(int, app.mac("frame").split())
    app.cua.drag(x + w - 1, y + h / 2, x + 939, y + h / 2)
    app.acted()
    app.until("the window is narrow", lambda: int(app.mac("frame").split()[2]) < 980)
    place = lambda: app.see(dinner, "button").x
    before = app.until("the days are narrow too", lambda: place() + 40 < x + 940 and place())
    app.click(dinner)
    app.until("the event moves beside the column", lambda: place() + 80 < x + 940 - 300)
    app.keys("escape")
    app.until("the week goes back", lambda: abs(place() - before) < 2)

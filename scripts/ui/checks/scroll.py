"""The wheel over the week: down the day and back up, sideways to later days and back"""


def check(app):
    lunch = "Lunch, Thu Oct 1, 13:00–14:00"
    top = lambda: app.see(lunch).y
    before = top()
    app.scroll(lunch, "up")
    app.until("the wheel moves the grid down", lambda: top() > before + 20)
    moved = top()
    app.scroll(lunch, "down")
    app.until("and back up", lambda: top() < moved - 20)

    monday, later = "Team lunch, Mon Sep 28, 12:00–13:40", "Standup, Tue Oct 6, 10:00–10:30"
    app.see(monday)
    middle = app.middle(lunch)
    app.roll(middle, "right", lambda: app.named(later))
    app.gone(monday)
    app.roll(middle, "left", lambda: app.named(monday))

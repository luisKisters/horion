"""The week scrolls sideways to later days and back"""


def check(app):
    monday, lunch, later = "Team lunch, Mon Sep 28, 12:00–13:40", "Lunch, Thu Oct 1, 13:00–14:00", "Standup, Tue Oct 6, 10:00–10:30"
    app.see(monday)
    middle = app.middle(lunch)
    app.roll(middle, "right", lambda: app.named(later))
    app.gone(monday)
    app.roll(middle, "left", lambda: app.named(monday))
    app.see(monday)

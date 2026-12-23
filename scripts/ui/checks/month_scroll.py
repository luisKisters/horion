"""The month scrolls over the line where November begins and back; "+n more" lists a day, a day number opens it"""
import re


def check(app):
    app.keys("m")
    app.until("October 1 is on screen", lambda: app.inside("Thu Oct 1"))
    middle = app.middle("Thu Oct 15")
    app.roll(middle, "down", lambda: app.named("November 2026", "text"))      # the title, not the small month
    app.until("October 1 has left the screen", lambda: not app.inside("Thu Oct 1"))
    app.roll(middle, "up", lambda: app.inside("Thu Oct 1"))
    app.see("October 2026", "text")

    app.click(re.compile(r"^\+\d+ more, Tue Sep 29$"))
    app.see("Tuesday 29 September")
    app.keys("escape")
    app.gone("Tuesday 29 September")
    app.click("Tue Sep 29")
    app.gone("Deep work, Mon Sep 28, 08:00–09:45")      # the day is open, not the month
    app.see("Standup, Tue Sep 29, 10:00–10:30")

"""The month scrolls over the line where November begins and back; "+n more" lists a day, a day number opens it; in a narrow window the days move for an event under the column"""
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

    # a narrow window: the wheel over the column does not move the weeks under it, and an event under the column slides out
    app.keys("m")
    dinner = "Flat dinner, Sun Oct 11, 19:00–20:00"
    x, y, w, h = map(int, app.mac("frame").split())
    app.cua.drag(x + w - 1, y + h / 2, x + 939, y + h / 2)
    app.acted()
    app.until("the window is narrow", lambda: int(app.mac("frame").split()[2]) < 980)
    place = lambda: app.see(dinner, "button")
    at = place()
    app.click(dinner)
    app.until("the event moves beside the column", lambda: place().x + 60 < x + 940 - 300)
    app.scroll((x + 940 - 150, y + h - 60), "down", 12)
    app.until("the weeks stay", lambda: abs(place().y - at.y) < 2)
    app.keys("escape")
    app.until("the month goes back", lambda: abs(place().x - at.x) < 2)

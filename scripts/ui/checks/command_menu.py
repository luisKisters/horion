"""The command menu takes what is typed after a search, hides and shows a calendar, and starts at its first row under a resting mouse"""

import re


def check(app):
    cinema = "Cinema, Fri Oct 2, 19:00–22:00"      # in the calendar Family
    app.see(cinema)
    app.keys("cmd+f")
    app.type("walk")
    app.keys("escape", "cmd+k")
    app.type("hide family")
    app.keys("enter")
    app.gone(cinema)
    app.keys("cmd+k")
    app.type("show family")
    app.keys("enter")
    app.see(cinema)

    app.click("Lunch, Thu Oct 1, 13:00–14:00")      # the menu opens under the mouse
    app.keys("escape", "cmd+k", "enter")
    app.see(re.compile(r"^New event, "))

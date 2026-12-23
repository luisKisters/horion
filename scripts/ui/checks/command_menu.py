"""The command menu takes what is typed after a search and over an open event, hides and shows a calendar, and starts at its first row under a resting mouse"""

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

    app.keys("escape")
    dinner = "Flat dinner, Sun Oct 4, 19:00–20:00"
    app.click(dinner)
    app.keys("cmd+k")
    app.type("month")      # it went into the title of the open event
    app.until("the menu has the word", lambda: "month" in app.fields())
    app.keys("enter")
    app.opened("Flat dinner")      # its title is as it was; behind the open menu nothing has a name
    app.see("October 2026", "text")
    app.see("Flat dinner, Sun Oct 25, 19:00–20:00")

"""Right-click: duplicate and delete an event, make one on empty time"""
import re


def check(app):
    brunch = "Brunch, Sat Oct 3, 11:00–12:30"
    app.menu(brunch, "Dup")
    app.until("Duplicate makes a second Brunch", lambda: len(app.named(brunch)) == 2)
    app.keys("cmd+z")
    app.until("⌘Z takes it away", lambda: len(app.named(brunch)) == 1)
    app.menu(brunch, "Del")
    app.gone(brunch)

    app.menu(app.slot("Thu Oct 1", "15:10"), "New")
    app.type("Water the plants")
    app.keys("enter")
    app.see(re.compile(r"^Water the plants, Thu Oct 1, 15:00–"))

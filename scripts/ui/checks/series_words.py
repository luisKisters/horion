"""A new title for one of a series: the message says so, and Change all gives it to every one"""
import re


def check(app):
    app.click("Long run, Sun Oct 4, 09:45–11:30")
    app.keys("enter", "cmd+a")
    app.type("River run")
    app.see("Only this event changed")
    app.click(app.see("Change all", "button"))
    app.see("All events changed")
    app.keys("escape", "escape", "m")
    app.until("every Sunday in the month has the new title", lambda: len(app.named(re.compile("^River run, Sun Oct"))) >= 4)
    app.gone(re.compile("^Long run, Sun Oct"))

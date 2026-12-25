"""A new title for one of a series: the message says so, and Change all gives it to every one"""
import re


def check(app):
    app.click("Flat dinner, Sun Oct 4, 19:00–20:00")
    app.until("the notes can be read without a click", lambda: any("Everyone brings" in e.name + e.value for e in app.tree()))
    app.keys("escape")
    app.click("Long run, Sun Oct 4, 09:45–11:30")
    app.keys("enter", "cmd+a")
    app.type("River run")
    app.see("Only this event changed")
    app.click(app.see("Change all", "button"))
    app.see("All events changed")
    app.keys("escape", "escape", "m")
    app.until("every Sunday in the month has the new title", lambda: all(app.named(re.compile(f"^River run, Sun Oct {day}, ")) for day in (11, 18, 25)))
    app.gone(re.compile("^Long run, Sun Oct"))

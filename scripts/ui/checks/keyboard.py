"""Keys only: next week and back, a new event, save"""
import re


def check(app):
    app.keys("j")
    app.gone("Flat dinner, Sun Oct 4, 19:00–20:00")
    app.keys("t")
    app.see("Flat dinner, Sun Oct 4, 19:00–20:00")
    app.keys("c")
    app.see(re.compile(r"^New event, "))
    app.type("Water the plants")
    app.keys("enter")
    app.see(re.compile(r"^Water the plants, "), "button")
    app.keys("escape")
    app.until("Esc closes the event", lambda: "Water the plants" not in app.fields())
    app.see(re.compile(r"^Water the plants, "))      # saved, not only typed

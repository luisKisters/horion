"""A sentence as a new event: Return takes the day and time from the title, Esc leaves the words"""
import re

OFFER = "Set to Mon 5 Oct, 13:00\u201314:00"      # today is Sunday, 4 October; a new event is an hour long


def check(app):
    app.keys("c")
    app.see(re.compile(r"^New event, "))
    app.type("Lunch with Maya tomorrow 13:00")
    app.see(OFFER)
    app.keys("enter")
    app.gone(OFFER)
    app.until("the words leave the title", lambda: "Lunch with Maya" in app.fields())
    app.keys("enter")      # saves
    app.keys("escape")
    app.until("the event is saved and closed", lambda: "Lunch with Maya" not in app.fields())
    app.see("Lunch with Maya, Mon Oct 5, 13:00\u201314:00", "button")

    app.keys("t", "c")
    app.type("Tea with Theo tomorrow 13:00")
    app.see(OFFER)
    app.keys("escape")
    app.gone(OFFER)
    app.until("Esc leaves the title as it is", lambda: "Tea with Theo tomorrow 13:00" in app.fields())
    app.keys("enter", "escape")
    app.see(re.compile(r"^Tea with Theo tomorrow 13:00, Sun Oct 4, "), "button")

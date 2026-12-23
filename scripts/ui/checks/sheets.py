"""Esc closes every sheet and list, and the event under it stays as it was"""
import re

FLAGS = ("--fixture", "v11")      # its events repeat


def check(app):
    series, meeting = "Deep work, Tue Nov 3, 10:00–12:00", "Onboarding review, Tue Nov 3, 14:30–16:00"

    def closes(shown, *events):
        app.see(shown)
        app.keys("escape")
        app.gone(shown)
        for e in events:
            app.see(e)

    app.keys("cmd+k"); closes("Search, go to a date, or run a command")
    app.type("?"); closes("Keyboard shortcuts")
    app.keys("cmd+,"); closes("New events last")
    app.click("Calendars"); closes("Birthdays")

    app.click(series)
    app.keys("backspace"); closes("Delete recurring event “Deep work”", series)
    app.keys("alt+down"); closes("Edit recurring event “Deep work”", series)
    app.click(meeting)
    app.keys("backspace"); closes("Delete “Onboarding review”?", meeting)

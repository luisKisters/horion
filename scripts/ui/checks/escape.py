"""Esc from every state goes one step back, and at the end nothing is open; what was under it stays"""
import re


def check(app):
    series, meeting = "Long run, Sun Oct 4, 09:45–11:30", "Lunch with Theo, Wed Sep 30, 14:00–16:00"
    column = lambda: app.see("Next month")      # the column at rest: small month and calendars

    def closes(shown, *events):
        app.see(shown)
        app.keys("escape")
        app.gone(shown)
        for e in events:
            app.see(e)

    app.click(meeting); app.opened("Lunch with Theo")
    app.keys("cmd+k"); closes("Search, go to a date, or run a command"); app.opened("Lunch with Theo")
    app.keys("enter", "escape"); app.opened("Lunch with Theo")      # out of its title
    app.keys("escape"); column()

    app.keys("c"); app.type("Water the plants"); app.opened("Water the plants")
    app.keys("escape"); column()
    app.gone(re.compile("^Water the plants, "))

    # with an event open, a search opens the result, and nothing comes back
    app.click("Flat dinner, Sun Oct 4, 19:00–20:00"); app.opened("Flat dinner")
    app.keys("cmd+f"); app.type("usability")
    app.keys("enter"); app.opened("Usability test")
    app.keys("escape"); column()
    app.until("neither the search nor the first event comes back", lambda: not {"usability", "Flat dinner", "Usability test"} & set(app.fields()))
    app.keys("cmd+f"); app.type("usability"); app.gone("Next month")
    app.keys("escape"); column()

    app.keys("cmd+k"); app.type("go to"); app.keys("enter", "escape"); closes("Search, go to a date, or run a command")
    app.type("?"); closes("Keyboard shortcuts")
    app.keys("cmd+,"); closes("New events last")
    app.click("Calendars"); closes("Settings, ⌘,")
    column()

    app.keys("t")      # the search went to another week
    app.click(series)
    app.keys("backspace"); closes("Delete recurring event “Long run”", series)
    app.keys("alt+down"); closes("Edit recurring event “Long run”", series)
    app.click(meeting)
    app.keys("backspace"); closes("Delete “Lunch with Theo”?", meeting); app.opened("Lunch with Theo")
    app.keys("escape"); column()

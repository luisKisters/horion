"""Settings: each switch and choice changes the calendar at once, every page opens"""
import re


def check(app):
    sunday, cinema = "Flat dinner, Sun Oct 4, 19:00–20:00", "Cinema, Fri Oct 2, 19:00–22:00"
    declined, monday = "Flat cleaning, Wed Sep 30, 18:00–19:00", "Deep work, Mon Sep 28, 08:00–09:45"
    calendars = lambda: min(app.named("Calendars", "button"), key=lambda e: e.y)      # the page, not the button in the column
    app.see(sunday); app.see(declined); app.see(cinema)

    # what lies behind Settings has no names (it is modal for VoiceOver): close it, then look
    app.keys("cmd+,")
    app.click(app.switch("Hide weekends"))
    app.click(app.switch("Show declined events"))
    app.click(app.switch("Show week numbers"))
    app.click(app.see("30 min", "button"))
    app.click(calendars())
    app.see("Calendars of this Mac")
    app.click(app.switch("Family"))
    app.click("Shortcuts"); app.see("Show or hide Horion")
    app.click("Close"); app.gone("Show or hide Horion")
    app.see(monday)
    app.see("40", "button")      # its week number, in the small month
    app.gone(sunday); app.gone(declined); app.gone(cinema)

    app.keys("cmd+,")
    app.click(calendars())
    app.click(app.switch("Family"))
    app.click("General")
    app.click(app.switch("Hide weekends"))
    app.click(app.switch("Show declined events"))
    app.keys("escape")
    app.see(sunday); app.see(declined); app.see(cinema)

    app.keys("cmd+,")
    app.click(app.see("Sunday", "button"))
    app.keys("escape")
    app.see(sunday); app.gone(monday)      # today is a Sunday: its week begins now

    app.keys("c")
    length = lambda m: (int(m[3]) * 60 + int(m[4])) - (int(m[1]) * 60 + int(m[2]))
    new = re.compile(r"^New event, .*, (\d+):(\d+)–(\d+):(\d+)$")
    app.until("a new event lasts 30 minutes", lambda: [e for e in app.named(new) if length(new.match(e.name)) == 30])

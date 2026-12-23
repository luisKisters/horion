"""A narrow window (1000 x 700, then almost the smallest): an event, a new one, Settings; the column over the calendar comes and goes, and the days make room"""
import re, time


def check(app):
    meeting = "Deep work, Mon Sep 28, 08:00–09:45"

    app.resize(1000, 700)
    app.click("Design review, Mon Sep 28, 14:00–16:00"); app.opened("Design review")
    app.keys("escape")
    app.drag(app.slot("Thu Oct 1", "14:15"), app.slot("Thu Oct 1", "15:15"))
    app.see("New event, Thu Oct 1, 14:15–15:15")
    app.keys("escape")
    app.gone(re.compile("^New event, "))

    app.resize(900, 640)
    app.gone("Next month")      # no room beside the calendar: the column closes
    app.click("Design review, Mon Sep 28, 14:00–16:00"); app.opened("Design review")
    app.click("Close")
    app.gone("Close")
    app.click("Show the column"); app.see("Next month")
    app.keys("escape"); app.gone("Next month")
    app.click("Search events")
    app.type("usability")
    app.keys("enter"); app.opened("Usability test")
    app.keys("escape"); app.gone("Close")

    # an event under the column: the days move until it is beside it, and go back
    left, top, width, height = map(int, app.mac("frame").split())
    column = left + width - 300
    for view, event in (("w", "Test, Sun Oct 4, 14:45–15:45"), ("m", "Long run, Sun Oct 25, 09:45–11:30")):
        app.keys("t", view)
        place = lambda: app.see(event, "button")
        at = place()
        app.click(at)
        app.until("the event moves beside the column", lambda: place().x + 60 < column)
        if view == "m":
            time.sleep(0.5)      # nothing moves any more
            app.scroll((column + 150, top + height - 60), "down", 12)
            time.sleep(0.5)      # a wrong scroll would show by now
            app.until("the wheel over the column leaves the weeks under it", lambda: abs(place().y - at.y) < 2)
        app.keys("escape")
        app.until("the days go back", lambda: abs(place().x - at.x) < 2)
    app.keys("w")

    app.keys("cmd+,")
    last = "Once more 1 minute before a call"
    app.roll("New events last", "down", lambda: app.inside(last))
    was = app.switch(last).value
    app.click(app.switch(last))
    app.until("the switch turns", lambda: app.switch(last).value != was)
    app.click("Close"); app.gone("New events last")

    app.resize(1200, 800)
    app.see("Next month")      # it comes back with the room

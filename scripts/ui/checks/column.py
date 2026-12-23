"""The right column: a calendar ticked off and on, a day of the small month opens its week, the arrows turn the month"""


def check(app):
    cinema = "Cinema, Fri Oct 2, 19:00–22:00"
    outside = app.middle(cinema)
    # what lies behind an open list has no names (it is modal for VoiceOver): close it, then look
    app.click("Calendars")
    app.click(app.see("Family", "button"))
    app.keys("escape")
    app.see("Calendars, 1 hidden")
    app.gone(cinema)
    app.click("Calendars, 1 hidden")
    app.click(app.see("Family", "button"))
    app.click(outside)      # a click outside closes the list, and opens nothing
    app.gone("Settings, ⌘,")
    app.see(cinema)
    app.see("Next month")

    app.click("21", 1)
    app.see("Focus block, Wed Oct 21, 09:00–11:00")
    app.click("Next month")
    app.see("November 2026", "button")      # its title
    app.click("18", 1)
    app.see("Focus block, Wed Nov 18, 09:00–11:00")
    app.click("Previous month")
    app.click(app.see("October 2026", "button"))      # its title goes back to the month of the calendar
    app.see("November 2026", "button")

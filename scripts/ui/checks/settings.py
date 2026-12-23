"""Settings: a switch and a choice change the calendar at once, every page opens"""


def check(app):
    sunday = "Flat dinner, Sun Oct 4, 19:00–20:00"
    app.see(sunday)
    app.keys("cmd+,")
    app.click(app.switch("Hide weekends"))
    app.keys("escape")
    app.gone(sunday)
    app.keys("cmd+,")
    app.click(app.switch("Hide weekends"))
    app.click(min(app.named("Calendars", "button"), key=lambda e: e.y))      # the page, not the button in the column
    app.see("Calendars of this Mac")
    app.click("Shortcuts")
    app.see("Show or hide Horion")
    app.click("Close")
    app.gone("Show or hide Horion")
    app.see(sunday)

"""The small month: a click on a day opens its week, the arrow turns it to the next month"""


def check(app):
    app.click("21", 1)
    app.see("Focus block, Wed Oct 21, 09:00–11:00")
    app.click("Next month")
    app.see("November 2026", "button")      # its title
    app.click("18", 1)
    app.see("Focus block, Wed Nov 18, 09:00–11:00")

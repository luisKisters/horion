"""The last day of an all-day event: picked in the small month, typed, and taken back"""


def check(app):
    name = "Quarterly check-in, Wed Sep 30, all day"
    width = lambda: app.see(name, "button").w
    one = width()
    app.click(name)
    field = app.see("Last day", "textfield")
    app.click(field)
    app.keys("right", "enter")      # Thursday in the small month
    app.until("the event takes two days", lambda: width() > one * 1.8)
    app.keys("escape", "cmd+z")
    app.until("one undo gives it back its day", lambda: width() < one * 1.2)
    app.click(app.see("Last day", "textfield"))
    app.keys("cmd+a")
    app.type("2 oct")
    app.keys("enter")
    app.until("typed: three days", lambda: width() > one * 2.7)

"""Drag on empty space makes an event, downwards, upwards and over two days on top; a click opens it, its name changes, Delete removes it"""


def check(app):
    at = lambda time_: app.slot("Thu Oct 1", time_)
    app.drag(at("14:15"), at("15:15"))
    app.see("New event, Thu Oct 1, 14:15–15:15")
    app.type("Paint the door")
    app.keys("enter")
    app.see("Paint the door, Thu Oct 1, 14:15–15:15")
    app.keys("escape")

    app.click("Paint the door, Thu Oct 1, 14:15–15:15")
    app.keys("enter", "cmd+a")
    app.type("Paint the fence")
    app.keys("enter")
    app.see("Paint the fence, Thu Oct 1, 14:15–15:15")

    app.keys("escape")
    app.click("Paint the fence, Thu Oct 1, 14:15–15:15")
    app.keys("backspace")
    app.gone("Paint the fence, Thu Oct 1, 14:15–15:15")

    app.drag(at("16:40"), at("15:15"))      # upwards
    app.see("New event, Thu Oct 1, 15:15–16:45")
    app.keys("escape")
    app.gone("New event, Thu Oct 1, 15:15–16:45")

    # in the lane of all-day events: Tuesday has none
    monday = app.see("[P1] Send the invoices, Mon Sep 28, all day", "button")
    y = monday.y + monday.h / 2
    app.drag((app.slot("Tue Sep 29", "12:00")[0], y), (app.slot("Wed Sep 30", "12:00")[0], y))
    app.see("New event, Tue Sep 29, all day", "button")
    app.until("it is two days long", lambda: app.see("New event, Tue Sep 29, all day", "button").w > monday.w * 1.6)
    app.type("Paint the hall")
    app.keys("enter", "escape")
    app.until("it is saved two days long", lambda: app.see("Paint the hall, Tue Sep 29, all day", "button").w > monday.w * 1.6)

"""Drag on the grid makes an event; a click opens it, its name changes, Delete removes it"""


def check(app):
    app.drag(app.slot("Thu Oct 1", "14:15"), app.slot("Thu Oct 1", "15:15"))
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

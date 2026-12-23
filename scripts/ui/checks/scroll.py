"""The wheel over the grid scrolls the day, down and back up"""


def check(app):
    top = lambda: app.see("Lunch, Thu Oct 1, 13:00–14:00").y
    before = top()
    app.scroll("Lunch, Thu Oct 1, 13:00–14:00", "up")
    app.until("the wheel moves the grid down", lambda: top() > before + 20)
    moved = top()
    app.scroll("Lunch, Thu Oct 1, 13:00–14:00", "down")
    app.until("and back up", lambda: top() < moved - 20)

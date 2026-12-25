"""Five minutes before a call its notification shows; ⌃⌘J joins from any app and the notification goes"""
FLAGS = ("--now", "2026-10-01T16:55")       # Office hours is at 17:00, with a Meet call


def check(app):
    # the notification is a small window of Horion above the others
    notes = lambda: sum(1 for _, layer, on, width, height in app.windows() if layer > 0 and on and 300 < width < 600 and height > 60)
    app.until("the notification shows", lambda: notes() == 1)
    app.anywhere("ctrl+cmd+j")
    app.until("the Join key takes it away", lambda: notes() == 0)

"""Ten minutes before an event without a call its reminder shows, without Join; a click on it opens the event"""
from horion import Failed

FLAGS = ("--now", "2026-09-30T13:50")       # Lunch with Theo is at 14:00


def check(app):
    # the notification is a small window of Horion above the others
    notes = lambda: [w[0] for w in app.windows() if w[1] > 0 and w[2] and 300 < w[3] < 600 and w[4] > 60]
    window = app.until("the reminder shows", notes)[0]
    parts = app.until("the reminder can be read", lambda: app.cua.tree(app.app.pid, window))
    if any("Join" in e.name for e in parts):
        raise Failed("a reminder without a call has Join")
    app.click(app.until("the reminder names the event", lambda: [e for e in parts if "Lunch with Theo" in e.name and e.w > 0])[0])
    app.until("the click takes it away", lambda: not notes())
    app.until("the event is open", lambda: "Lunch with Theo" in app.fields())

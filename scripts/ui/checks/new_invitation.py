"""A new invitation shows once as a notification; Yes answers it, there and in the column"""
import re

FLAGS = ("--new-invitation", "--now", "2026-09-28T10:00")       # Family dinner is at 19:00, from Nina, not answered


def check(app):
    # the notification is a small window of Horion above the others
    notes = lambda: [w[0] for w in app.windows() if w[1] > 0 and w[2] and 300 < w[3] < 600 and w[4] > 60]
    window = app.until("the invitation shows", notes)[0]
    app.see("Yes, Family dinner")                                 # the column asks too
    find = lambda name: [e for e in app.cua.tree(app.app.pid, window) if re.search(name, e.name) and e.w > 0]
    app.until("it says when and from whom", lambda: find("Today, 19:00.*from Nina"))
    app.click(app.until("it has Yes", lambda: find("^Yes, Family dinner"))[0])
    app.until("the answer takes it away", lambda: not notes())
    app.gone("Yes, Family dinner")

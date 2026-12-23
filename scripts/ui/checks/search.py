"""With an event open: search, Return opens the result, Esc closes it and nothing comes back"""


def check(app):
    app.click("Flat dinner, Sun Oct 4, 19:00–20:00")
    app.until("the panel shows Flat dinner", lambda: "Flat dinner" in app.fields())
    app.keys("cmd+f")
    app.type("usability")
    app.keys("enter")
    app.until("Return opens Usability test", lambda: "Usability test" in app.fields())
    app.keys("escape")
    app.until("Esc closes the event", lambda: "Usability test" not in app.fields())
    app.until("neither the search nor the first event comes back", lambda: not {"usability", "Flat dinner"} & set(app.fields()))

"""The date and the times of an event: typed, picked from the list and the small month, a wrong one refused, all day and back"""
import re


def check(app):
    lunch = lambda rest: app.see(f"Lunch, {rest}", "button")
    field = lambda name: app.until(f"the field {name} is there", lambda: [e for e in app.named(name) if "text" in e.role.lower()])[0]

    def enter(name, text):
        app.click(field(name))
        app.keys("cmd+a")
        app.type(text)
        app.keys("enter")

    app.click(lunch("Thu Oct 1, 13:00–14:00"))
    enter("Start time", "15"); lunch("Thu Oct 1, 15:00–16:00")
    enter("End time", "1730"); lunch("Thu Oct 1, 15:00–17:30")
    app.click(field("End time"))
    app.keys("cmd+a")
    app.type("14:00"); app.until("it is typed", lambda: field("End time").value == "14:00")
    app.keys("enter"); app.until("an end before the start is refused", lambda: field("End time").value == "17:30")
    enter("Date", "2 oct"); lunch("Fri Oct 2, 15:00–17:30")

    app.click(field("Start time"))
    app.click(app.see("15:30", "button")); lunch("Fri Oct 2, 15:30–18:00")
    app.click(field("End time"))
    app.click(app.see(re.compile("^18:30"), "button")); lunch("Fri Oct 2, 15:30–18:30")
    app.click(field("Date"))
    app.click(app.see("3", "button")); lunch("Sat Oct 3, 15:30–18:30")

    app.click(field("Date"))
    app.click(app.switch("All day")); lunch("Sat Oct 3, all day")
    app.click(app.switch("All day")); lunch("Sat Oct 3, 15:30–18:30")
    app.click("Next month")
    app.click(app.see("18", "button")); lunch("Wed Nov 18, 15:30–18:30")      # the calendar goes there too
    app.keys("escape", "t")
    app.see("Flat dinner, Sun Oct 4, 19:00–20:00")      # this week again, without Lunch
    app.gone(re.compile("^Lunch, (Thu Oct 1|Fri Oct 2|Sat Oct 3),"))

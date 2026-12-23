"""After a search the command menu still takes what is typed, and hides and shows a calendar"""


def check(app):
    cinema = "Cinema, Fri Oct 2, 19:00–22:00"      # in the calendar Family
    app.see(cinema)
    app.keys("cmd+f")
    app.type("walk")
    app.keys("escape", "cmd+k")
    app.type("hide family")
    app.keys("enter")
    app.gone(cinema)
    app.keys("cmd+k")
    app.type("show family")
    app.keys("enter")
    app.see(cinema)

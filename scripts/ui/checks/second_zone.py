"""A second time zone beside the hours: chosen in the command menu, changed in Settings, and off again"""


def check(app):
    app.keys("cmd+k")
    app.type("second time")
    app.keys("enter")
    app.type("new york")
    app.keys("enter")
    app.see("EDT", "text")
    app.keys("cmd+,")
    app.click(app.see("New York", "button"))
    app.type("tokyo")
    app.keys("enter")
    app.gone("EDT")
    app.see("GMT+9", "text")
    app.keys("cmd+k")
    app.type("second time")
    app.keys("enter", "enter")      # Off is the first row
    app.gone("GMT+9")

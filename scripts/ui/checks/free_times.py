"""Copy free times from the command menu and with its key"""

import re


def check(app):
    app.keys("cmd+k")
    app.type("free times")
    app.keys("enter")
    app.see(re.compile(r"^Copied the free times of "))
    app.keys("escape")
    app.gone(re.compile(r"^Copied the free times of "))
    app.keys("shift+cmd+c")
    app.see(re.compile(r"^Copied the free times of "))

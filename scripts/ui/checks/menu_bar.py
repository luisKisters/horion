"""The menu bar item with the real mouse: clicks open and close the menu, and its row Open Horion shows the window"""


def check(app):
    menu = lambda what, is_open: app.until(what, lambda: app.state()["menu"] == is_open)

    app.click_menu_bar(); menu("a click opens the menu", True)
    row = app.see("Open Horion")      # read now: a hidden Horion has nothing to read
    app.click_menu_bar(); menu("a second click closes it", False)
    app.anywhere("ctrl+cmd+r"); app.until("the app key hides Horion", lambda: app.state()["hidden"])
    app.click_menu_bar(); menu("Horion hidden: a click opens the menu", True)
    app.click(row); app.until("Open Horion shows the window", lambda: app.state()["window"] and len(app.main()) == 1)
    menu("and the menu is closed", False)

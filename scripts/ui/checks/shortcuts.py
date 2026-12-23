"""The global keys: ⌃⌘R shows and hides one window from every state, ⌃⌘E opens and closes the menu"""
APP, MENU = "ctrl+cmd+r", "ctrl+cmd+e"      # the defaults in GlobalShortcut.swift


def check(app):
    def expect(what, **want):
        app.until(what, lambda: all(app.state()[k] == v for k, v in want.items()))

    shown = dict(hidden=False, window=True, windows=1)
    expect("Horion starts with one window", active=True, **shown)
    app.anywhere(APP); expect("in front: the key hides it", hidden=True, window=False)
    app.anywhere(APP); expect("hidden: the key shows it", active=True, **shown)
    app.keys("cmd+m"); expect("⌘M minimises it", window=False)
    app.anywhere(APP); expect("minimised: the key brings the same window back", **shown)
    app.keys("cmd+w"); expect("⌘W closes it", window=False)
    app.anywhere(APP); expect("closed: the key opens one window", **shown)

    app.anywhere(MENU); expect("the menu key opens the menu", menu=True)
    app.anywhere(MENU); expect("the menu key closes the menu", menu=False)
    app.anywhere(MENU); expect("the menu key opens it again", menu=True)
    app.anywhere("escape"); expect("Esc closes the menu", menu=False)
    app.keys("cmd+h"); expect("⌘H hides it", hidden=True)
    app.anywhere(APP); expect("hidden with ⌘H: the key shows it", **shown)
    app.anywhere(APP); expect("the key hides it again", hidden=True)
    app.anywhere(MENU); expect("Horion hidden: the menu key opens the menu", menu=True)
    app.anywhere("escape"); expect("Esc closes it", menu=False)

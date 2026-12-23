"""Copy, cut, paste and duplicate with the keys, and paste with a right-click"""


def check(app):
    brunch = "Brunch, Sat Oct 3, 11:00–12:30"
    count = lambda n: app.until(f"there are {n} of Brunch", lambda: len(app.named(brunch)) == n)
    app.click(brunch)
    app.keys("cmd+d"); count(2)
    app.keys("escape", "cmd+z"); count(1)

    app.click(brunch)
    app.keys("cmd+c", "escape")
    app.menu(app.slot("Thu Oct 1", "15:10"), "Paste")
    app.see("Brunch, Thu Oct 1, 15:00–16:30")
    app.keys("escape", "cmd+z")
    app.gone("Brunch, Thu Oct 1, 15:00–16:30")

    app.click(brunch)
    app.keys("cmd+x")
    app.gone(brunch)
    app.keys("cmd+v")
    app.see(brunch)

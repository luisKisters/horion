"""macOS remembers that Horion was quit with its window closed: the next start shows it at its last place and size, and a click in the Dock brings a closed one back"""
import subprocess, time


def check(app):
    def closed():
        app.keys("cmd+w")
        app.until("⌘W closes the window", lambda: not app.state()["window"])
        time.sleep(1)      # macOS writes down which windows are open

    app.start(restore=True)
    time.sleep(1)
    first = app.mac("frame")
    x, y, w, h = map(int, first.split())
    app.drag((x + w - 2, y + h - 2), (x + w - 200, y + h - 120))      # another size than a new window gets
    app.until("a drag at the corner makes the window smaller", lambda: app.mac("frame") != first)
    time.sleep(0.5)
    place = app.mac("frame")
    for how in ("quit", "stopped"):      # ⌘Q, and the way a restart of the Mac ends it
        closed()
        if how == "quit":
            app.mac("quit")
            app.app.wait(10)
        app.start(restore=True)
        app.until(f"{how} with the window closed: the next start shows it at its last place and size", lambda: app.mac("frame") == place)

    closed()
    app.until("Horion still runs", lambda: app.app.poll() is None)      # else the next line starts it without --demo
    subprocess.run(["open", app.bundle])      # what a click in the Dock sends
    app.until("a click in the Dock brings it back", lambda: app.state()["window"] and len(app.main()) == 1)

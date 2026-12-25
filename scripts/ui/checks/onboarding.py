"""First launch: sign in with Google (the demo's own server), "You're set", then the calendar"""
FLAGS = ("--onboarding",)


def check(app):
    app.click("Continue with Google")
    app.see("Finish in your browser")
    app.see("You’re set")
    app.click("Open calendar")
    app.gone("You’re set")
    app.click("Lunch, Thu Oct 1, 13:00–14:00")      # the calendar is there and takes clicks
    app.until("a click opens the event", lambda: "Lunch" in app.fields())

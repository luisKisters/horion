"""First launch: Google is left for later in the browser, and the calendars of this Mac are the way on"""
FLAGS = ("--onboarding",)


def check(app):
    app.gone("Use the calendars of this Mac")       # not before Google was tried
    app.click("Continue with Google")
    app.see("Finish in your browser")
    app.click("Cancel")
    app.click("Use the calendars of this Mac")
    app.gone("Welcome to Horion")
    app.click("Lunch, Thu Oct 1, 13:00–14:00")
    app.until("a click opens the event", lambda: "Lunch" in app.fields())

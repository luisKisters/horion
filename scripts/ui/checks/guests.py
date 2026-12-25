"""Guests: a new event asks before it invites, a deleted one before it cancels; every answer, and the way back"""
import re

# Who gets an email is not on the screen: PanelGuestMailTests checks that.


def check(app):
    def new(title, answer):
        app.keys("c")
        app.type(title)
        app.click("Add guests")
        app.type("theo")
        app.keys("enter")
        app.see(re.compile("^Theo Park, "))
        app.click("Flat dinner, Sun Oct 4, 19:00–20:00")      # closes the list of people, which waits for the next guest
        app.click("Flat dinner, Sun Oct 4, 19:00–20:00")      # a click elsewhere
        app.see(f"Invite guests to “{title}”?")
        app.click(app.see(answer, "button"))
        app.gone(f"Invite guests to “{title}”?")
        return re.compile(f"^{title}, ")

    kept = new("Plan the picnic", "Keep editing")
    app.until("Keep editing goes back to the event", lambda: "Plan the picnic" in app.fields())
    app.click("Flat dinner, Sun Oct 4, 19:00–20:00")
    app.click(app.see("Save without sending", "button"))
    app.until("it is saved, and the other event is open", lambda: "Flat dinner" in app.fields() and app.named(kept))
    app.keys("escape")
    sent = new("Book the boat", "Send invite")
    app.until("it is saved, and the other event is open", lambda: "Flat dinner" in app.fields() and app.named(sent))

    for event, title, answer in ((kept, "Plan the picnic", "Delete without email"), (sent, "Book the boat", "Delete and send email")):
        app.keys("escape")
        app.click(event)
        app.keys("backspace")
        app.see(f"Delete “{title}”?")
        app.click(app.see(answer, "button"))
        app.gone(event)

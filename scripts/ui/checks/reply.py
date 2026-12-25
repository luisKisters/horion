"""An invitation: Yes, Maybe and No in the event, Yes in the column, and a change of mind after each"""
FLAGS = ("--now", "2026-09-28T09:00")       # a Monday: both invitations are still to come


def check(app):
    def answers(*pairs):
        for answer, guests in pairs:
            app.click(app.see(answer, "button"))
            app.see(guests)      # the line over the guests counts my answer

    dinner = "Family dinner, Mon Sep 28, 19:00–20:30"
    app.click(dinner)
    app.see("1 yes, 1 open")
    answers(("Yes", "2 yes"), ("Maybe", "1 yes, 1 maybe"), ("No", "1 yes, 1 no"), ("Yes", "2 yes"))
    app.keys("escape")
    app.gone("2 yes")
    app.click(dinner)
    app.see("2 yes")      # kept, not only shown

    app.keys("escape")
    board = "Club board meeting, Wed Sep 30, 19:00–20:00"
    app.click("Yes, Club board meeting")      # the card in the column
    app.gone("Yes, Club board meeting")
    app.click(board)
    app.see("3 yes, 1 open")
    answers(("No", "2 yes, 1 no, 1 open"))
    app.keys("escape")
    app.see(board)      # declined, and still in the calendar

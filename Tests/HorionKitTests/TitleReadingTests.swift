import Testing
import Foundation
@testable import HorionKit

/// HORION-2: what a title offers, and above all what it does not. Today is Tuesday, 29 September 2026.
@Suite("A day and time in a title")
struct TitleReadingTests {
    /// The event before: Thursday 1 October, 10:00 to 11:00.
    static let event = CalendarEvent(calendarID: "c", title: "", start: d(2026, 10, 1, 10), end: d(2026, 10, 1, 11))

    static func read(_ s: String) -> (title: String, event: CalendarEvent)? {
        TitleReading.read(s, now: now, math: berlin).map { ($0.title, $0.applied(to: event, length: 45, math: berlin)) }
    }

    static let read: [(String, String, Date, Date)] = [
        // a day and a time
        ("Lunch with Maya tomorrow 13:00 1h", "Lunch with Maya", d(2026, 9, 30, 13), d(2026, 9, 30, 14)),
        ("Lunch with Maya tomorrow, 13:00, 90 min", "Lunch with Maya", d(2026, 9, 30, 13), d(2026, 9, 30, 14, 30)),
        ("Lunch tomorrow at 1pm with Maya", "Lunch with Maya", d(2026, 9, 30, 13), d(2026, 9, 30, 14)),
        ("Lunch tomorrow 13:00 at Luigi's", "Lunch at Luigi's", d(2026, 9, 30, 13), d(2026, 9, 30, 14)),
        ("Friday 18:00 drinks", "drinks", d(2026, 10, 2, 18), d(2026, 10, 2, 19)),
        ("Tomorrow lunch 13:00", "lunch", d(2026, 9, 30, 13), d(2026, 9, 30, 14)),
        ("Dentist Friday 14:00 bring the card", "Dentist bring the card", d(2026, 10, 2, 14), d(2026, 10, 2, 15)),
        ("Dinner on Friday at 8 pm", "Dinner", d(2026, 10, 2, 20), d(2026, 10, 2, 21)),
        ("Dinner at 19:30 on Fri", "Dinner", d(2026, 10, 2, 19, 30), d(2026, 10, 2, 20, 30)),
        ("Dinner tonight 8", "Dinner", d(2026, 9, 29, 20), d(2026, 9, 29, 21)),
        ("Dinner tomorrow evening at 7", "Dinner", d(2026, 9, 30, 19), d(2026, 9, 30, 20)),
        ("Run tomorrow morning at 5", "Run", d(2026, 9, 30, 5), d(2026, 9, 30, 6)),
        ("Exam 5 November 9:00-12:00", "Exam", d(2026, 11, 5, 9), d(2026, 11, 5, 12)),
        ("Exam Nov 5, 9:00 for 3h", "Exam", d(2026, 11, 5, 9), d(2026, 11, 5, 12)),
        ("Exam 2026-11-05 14:00", "Exam", d(2026, 11, 5, 14), d(2026, 11, 5, 15)),
        ("Workshop tomorrow 12-16", "Workshop", d(2026, 9, 30, 12), d(2026, 9, 30, 16)),
        ("Work tomorrow from 9 to 5", "Work", d(2026, 9, 30, 9), d(2026, 9, 30, 17)),
        ("Party Friday 22:00-01:00", "Party", d(2026, 10, 2, 22), d(2026, 10, 3, 1)),
        ("Dentist in 3 days 14:00", "Dentist", d(2026, 10, 2, 14), d(2026, 10, 2, 15)),
        ("Review next friday 10:15", "Review", d(2026, 10, 9, 10, 15), d(2026, 10, 9, 11, 15)),
        ("Lunch 1pm Friday", "Lunch", d(2026, 10, 2, 13), d(2026, 10, 2, 14)),
        ("Lunch tomorrow 1pm 30 min", "Lunch", d(2026, 9, 30, 13), d(2026, 9, 30, 13, 30)),
        ("Lunch tomorrow 13:00.", "Lunch", d(2026, 9, 30, 13), d(2026, 9, 30, 14)),
        ("Lunch (tomorrow 13:00)", "Lunch", d(2026, 9, 30, 13), d(2026, 9, 30, 14)),
        // over the clock change: the typed end counts
        ("Party 24.10.2026 22:00-05:00", "Party", d(2026, 10, 24, 22), d(2026, 10, 25, 5)),
        // a time: the event keeps its day
        ("Lunch 13:00", "Lunch", d(2026, 10, 1, 13), d(2026, 10, 1, 14)),
        ("Lunch 1:30pm", "Lunch", d(2026, 10, 1, 13, 30), d(2026, 10, 1, 14, 30)),
        ("Lunch @ 1", "Lunch", d(2026, 10, 1, 13), d(2026, 10, 1, 14)),
        ("Drinks 8-9pm", "Drinks", d(2026, 10, 1, 20), d(2026, 10, 1, 21)),
        ("Drinks 8pm to 10pm", "Drinks", d(2026, 10, 1, 20), d(2026, 10, 1, 22)),
        ("Meeting 11-12pm", "Meeting", d(2026, 10, 1, 11), d(2026, 10, 1, 12)),
        ("Daily standup 9:30", "Daily standup", d(2026, 10, 1, 9, 30), d(2026, 10, 1, 10, 30)),
        ("Brunch 11-1pm", "Brunch", d(2026, 10, 1, 11), d(2026, 10, 1, 13)),
        ("9:30 Standup", "Standup", d(2026, 10, 1, 9, 30), d(2026, 10, 1, 10, 30)),
        ("Talk 14:00 in Room 12", "Talk in Room 12", d(2026, 10, 1, 14), d(2026, 10, 1, 15)),
        ("Room 12 14:00", "Room 12", d(2026, 10, 1, 14), d(2026, 10, 1, 15)),
        ("Train 14:07", "Train", d(2026, 10, 1, 14, 7), d(2026, 10, 1, 15, 7)),
        // a day: the event keeps its time
        ("Lunch tomorrow", "Lunch", d(2026, 9, 30, 10), d(2026, 9, 30, 11)),
        ("Lunch tomorrow with Maya", "Lunch with Maya", d(2026, 9, 30, 10), d(2026, 9, 30, 11)),
        ("Drinks on Friday", "Drinks", d(2026, 10, 2, 10), d(2026, 10, 2, 11)),
        ("Hike 3 October 4h", "Hike", d(2026, 10, 3, 10), d(2026, 10, 3, 14)),
        ("Nap for 30 min", "Nap", d(2026, 10, 1, 10), d(2026, 10, 1, 10, 30)),
        ("Read chapters 3-5 tomorrow", "Read chapters 3-5", d(2026, 9, 30, 10), d(2026, 9, 30, 11)),
        ("Dinner Friday at 7", "Dinner", d(2026, 10, 2, 19), d(2026, 10, 2, 20)),
        ("Dinner 7:30", "Dinner", d(2026, 10, 1, 19, 30), d(2026, 10, 1, 20, 30)),
        ("Run tomorrow at 7", "Run", d(2026, 9, 30, 7), d(2026, 9, 30, 8)),
        ("Meet Friday 14:00?", "Meet?", d(2026, 10, 2, 14), d(2026, 10, 2, 15)),
        // the hour that the clock change skips
        ("Night shift 28.3.2027 02:00-03:00", "Night shift", d(2027, 3, 28, 3), d(2027, 3, 28, 4)),
        // German
        ("Abendessen um 7", "Abendessen", d(2026, 10, 1, 19), d(2026, 10, 1, 20)),
        ("Mittagessen mit Maya morgen 13:00 1 Std", "Mittagessen mit Maya", d(2026, 9, 30, 13), d(2026, 9, 30, 14)),
        ("Mittagessen morgen um 13 Uhr mit Maya", "Mittagessen mit Maya", d(2026, 9, 30, 13), d(2026, 9, 30, 14)),
        ("Zahnarzt am Freitag um 8:30 für 45 Minuten", "Zahnarzt", d(2026, 10, 2, 8, 30), d(2026, 10, 2, 9, 15)),
        ("Zahnarzt Do 14 Uhr", "Zahnarzt", d(2026, 10, 1, 14), d(2026, 10, 1, 15)),
        ("Essen morgen 13 Uhr 90 Minuten", "Essen", d(2026, 9, 30, 13), d(2026, 9, 30, 14, 30)),
        ("Kino heute Abend um 8", "Kino", d(2026, 9, 29, 20), d(2026, 9, 29, 21)),
        ("Laufen morgen früh um 6", "Laufen", d(2026, 9, 30, 6), d(2026, 9, 30, 7)),
        ("Essen übermorgen 19.30 Uhr", "Essen", d(2026, 10, 1, 19, 30), d(2026, 10, 1, 20, 30)),
        ("Klausur 5. November 9-12 Uhr", "Klausur", d(2026, 11, 5, 9), d(2026, 11, 5, 12)),
        ("Klausur am 5.11. um 9", "Klausur", d(2026, 11, 5, 9), d(2026, 11, 5, 10)),
        ("Klausur 5.11.2026", "Klausur", d(2026, 11, 5, 10), d(2026, 11, 5, 11)),
        ("Treffen nächsten Freitag von 14 bis 16 Uhr", "Treffen", d(2026, 10, 9, 14), d(2026, 10, 9, 16)),
        ("Urlaub in 2 Wochen 9:00", "Urlaub", d(2026, 10, 13, 9), d(2026, 10, 13, 10)),
    ]
    @Test(arguments: read) func offers(_ typed: String, _ title: String, _ start: Date, _ end: Date) {
        let got = Self.read(typed)
        #expect(got?.title == title && got?.event.start == start && got?.event.end == end && got?.event.isAllDay == false,
                "\(typed) → \(got.map { "\($0.title) \($0.event.start) \($0.event.end)" } ?? "nothing")")
    }

    static let titles = [
        // numbers
        "Review 2026 plan", "Room 12", "Top 10", "Plan 2027", "Q4 review", "1:1 with Maya", "Sprint 12-16", "Chapters 3-5", "U12-16 training", "Version 2.10.",
        "Release 5.11", "24/7 support", "9/11 memorial", "50/50 split", "Ratio 16:9", "Scale 1:50 model", "John 3:16", "Psalm 23:4", "3:10 to Yuma",
        "The 3:10 to Yuma", "Pace 5:30/km", "Sub 3:30 marathon", "5 people for dinner", "Look at 8 flats", "At 10 Downing Street", "Lunch at 12 Main Street",
        "Party at Studio 54", "Grow from 1 to 10", "Class of 2026", "Hire 2 PMs", "Flight LH 1430", "Budget 1200", "Area 51", "iPhone 17", "100 m sprint", "B2B sales",
        "Friday the 13th", "Movie Friday 13", "Team 3 am Montag vorbereiten", "Buy 3 h", "Kapitel 3", "Raum 2.14", "Halle 5 aufbauen",
        // days that are names or the subject
        "Black Friday", "Black Friday sale", "Casual Friday", "Good Friday", "Easter Monday", "Cyber Monday deals", "Taco Tuesday", "Ruby Tuesday", "Bloody Sunday",
        "Monday", "Monday standup", "Sunday roast", "Friday drinks", "Tomorrow Never Dies", "Today show", "Edge of Tomorrow", "The Day After Tomorrow", "Heute Show",
        "Guten Morgen", "Gespräch am Morgen", "Jeden Morgen", "Review Monday notes", "Notes for Monday", "Slides for tomorrow", "Report by Friday", "Send by Friday 17:00",
        "Work until 17:00", "Prep for Monday 14:00", "Notes from Friday", "Move the call to Friday", "It's Friday", "Last Friday in October", "First Monday in October",
        "Abgabe bis Freitag", "Vorbereitung für Montag", "Folien für morgen", "Lunch yesterday", "Call Sam", "Meet Tom", "Talk to Mo", "Plan with May", "March",
        "Read the Sun", "Test SAT", "They wed", "Do laundry", "So what", "Mi casa", "Marathon in 3 weeks", "How to lose a guy in 10 days", "Tonight Show", "Dinner tonight",
        "Dinner tomorrow evening", "Remember 1 May demo", "All-day breakfast", "Rain or shine",
        // two readings, or half of one
        "Monday or Tuesday", "Office Monday to Friday", "Mon-Fri office", "Move 9:00 to 11:00 or 14:00", "Call 13:00 or 14:00", "Trip Friday for 2 days",
        "Standup every other Monday 9:00", "Sync alle 2 Wochen 9:00", "Party next weekend 14:00", "Lunch 10/12 13:00", "Conference tomorrow all day 9:00",
        "Tomorrow 10-20 pages", "Friday 5-10 min break", "Heute 5-10 Seiten lesen", "Sunday 3-5 km run", "Tomorrow 2-3 people", "Tonight 8 friends",
        "Party tonight at 12", "Demo 9:00-8:00", "Demo 17:00-12:00", "Meet midnight Friday", "Meet tomorrow 5pm-ish",
        "13:00 - 10 May", "9:00 - 5 Nov", "14:00 - 10 May lunch tomorrow", "Meet tomorrow 13h", "Essen morgen um 8 abends", "Essen morgen um 8 Uhr 30",
        "Call tomorrow 3pm PST", "Call tomorrow 15:00 GMT+2", "Lunch Friday in two weeks 13:00", "Lunch not tomorrow 13:00", "Meet on the 12th at 3pm",
        "Treffen am 12. um 15 Uhr", "Meet Fri & Sat 8pm", "Meet Fri/Sat 8pm", "Meet Friday 3pm and Saturday", "Lunch Friday week 13:00", "Lunch Monday, 2 October 13:00",
        "Lunch Mon 2 Oct 13:00", "Lunch 1:30 Friday", "Yoga weekly Monday 9:00", "Yoga Monday 18:00 monthly", "Yoga immer Montag 18 Uhr",
        "His Girl Friday", "TGI Friday", "Joe's Friday", "USA Today", "Never on Sunday", "Blauer Montag", "Von heute auf morgen", "Besser heute als morgen", "Schönen Sonntag",
        "", " ", "tomorrow", "13", "um 25 Uhr", "Lunch 25:00", "Lunch 31.02.2026",
    ]
    @Test(arguments: titles) func staysATitle(_ s: String) {
        let got = Self.read(s)
        #expect(got == nil, "\(s) → \(got.map { "\($0.title) \($0.event.start)" } ?? "")")
    }

    @Test func allDayAndRepeats() {
        for s in ["Conference tomorrow all day", "Conference all-day tomorrow", "Conference morgen ganztägig"] {
            let e = Self.read(s)?.event
            #expect(e?.title == "Conference" && e?.isAllDay == true && e?.start == d(2026, 9, 30) && e?.end == d(2026, 10, 1), "\(s)")
        }
        #expect(Self.read("Work from home all day")?.event.start == d(2026, 10, 1))
        for s in ["Standup every Monday 9:00", "Standup jeden Montag um 9 Uhr"] {
            let e = Self.read(s)?.event
            #expect(e?.title == "Standup" && e?.start == d(2026, 10, 5, 9) && e?.recurrence == Recurrence(frequency: .weekly, weekdays: [2]), "\(s)")
        }
        for s in ["Team meeting every Monday 9", "Team meeting Mondays 9:00", "Team meeting jeden Montag 9", "Team meeting montags 9 Uhr"] {
            let e = Self.read(s)?.event
            #expect(e?.title == "Team meeting" && e?.start == d(2026, 10, 5, 9) && e?.recurrence == Recurrence(frequency: .weekly, weekdays: [2]), "\(s)")
        }
        for s in ["Standup weekdays 9:30", "Standup werktags 9:30", "Standup every weekday 9:30", "Standup jeden Werktag 9:30"] {
            #expect(Self.read(s)?.event.recurrence == Recurrence(frequency: .weekly, weekdays: [2, 3, 4, 5, 6]) && Self.read(s)?.title == "Standup", "\(s)")
        }
        #expect(Self.read("Gym täglich 7 Uhr")?.event.recurrence == Recurrence(frequency: .daily))
        // a name, or half of what was meant
        for s in ["Daily Planet tour", "Read every Monday 9 pages", "Yoga except Fridays 9:00", "Dinner at Fridays 8pm", "Pushups every day 20", "Pushups daily 20", "Meeting 9 to 10 tomorrow", "Mondays with Morrie"] { #expect(Self.read(s) == nil, "\(s)") }
        #expect(Self.read("1 to 1 with Sam Friday 14:00")?.title == "1 to 1 with Sam" && Self.read("Upgrade 10 to 11 tomorrow 9am")?.title == "Upgrade 10 to 11")
        #expect(Self.read("Daily standup 9:30")?.title == "Daily standup")
        #expect(Self.read("Vitamins every day 8:00")?.event.recurrence == Recurrence(frequency: .daily))
    }

    @Test func anAllDayEventGetsALengthWithItsTime() {
        let day = CalendarEvent(calendarID: "c", title: "", start: d(2026, 10, 1), end: d(2026, 10, 3), isAllDay: true)
        func apply(_ s: String) -> CalendarEvent? { TitleReading.read(s, now: now, math: berlin)?.applied(to: day, length: 45, math: berlin) }
        #expect(apply("Lunch 13:00").map { !$0.isAllDay && $0.start == d(2026, 10, 1, 13) && $0.end == d(2026, 10, 1, 13, 45) } == true)
        #expect(apply("Trip on Friday").map { $0.isAllDay && $0.start == d(2026, 10, 2) && $0.end == d(2026, 10, 4) } == true)
    }

    @Test func goToDateReadsGerman() {
        func go(_ s: String) -> Date? { GoToDateParser.parse(s, now: now, math: berlin) }
        #expect(go("morgen") == d(2026, 9, 30) && go("Übermorgen") == d(2026, 10, 1) && go("in 2 Wochen") == d(2026, 10, 13))
        #expect(go("Freitag") == d(2026, 10, 2) && go("nächsten Freitag") == d(2026, 10, 9) && go("nächste Woche") == d(2026, 10, 5))
        #expect(go("12. Oktober") == d(2026, 10, 12) && go("3. März 2027") == d(2027, 3, 3) && go("12. oct") == d(2026, 10, 12))
        #expect(["dentist", "so", "do", "di", "mi"].allSatisfy { go($0) == nil } && go("march") == d(2027, 3, 1))
    }
}

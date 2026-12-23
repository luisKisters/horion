import Foundation
import HorionKit

/// Everyday events of the demo person in the weeks around the showcase week (`DemoDataV4`), so the month and the weeks beside it look
/// like a calendar in use. Invented, and the same on every run. The showcase week itself is left as it is.
enum DemoDataAround {
    private typealias V4 = DemoDataV4
    /// Weeks before and after the showcase week.
    static let weeks = -9...17

    /// Every week, or every `every`-th week from week `from` on: weekday (0 = Monday), start, end, title, calendar.
    private struct Habit {
        var day: Int, start: String, end: String, title: String, cal: String, every = 1, from = 0
        /// The event of the showcase week it repeats: same series, colour, guests and call.
        var like: String?
    }
    private static let habits = [
        Habit(day: 0, start: "08:00", end: "09:45", title: "Deep work", cal: "work"),
        Habit(day: 0, start: "14:00", end: "15:00", title: "Team planning", cal: "work"),
        Habit(day: 0, start: "19:00", end: "20:30", title: "Family dinner", cal: "family", every: 2),
        Habit(day: 1, start: "10:00", end: "10:30", title: "Standup", cal: "work"),
        Habit(day: 1, start: "14:30", end: "16:00", title: "Design review", cal: "work", every: 2, from: 1),
        Habit(day: 1, start: "18:30", end: "19:45", title: "Interval training", cal: "club"),
        Habit(day: 2, start: "09:00", end: "11:00", title: "Focus block", cal: "work"),
        Habit(day: 2, start: "12:30", end: "13:30", title: "Lunch with Theo", cal: "personal", every: 3, from: 1),
        Habit(day: 2, start: "19:00", end: "20:00", title: "Club board meeting", cal: "club", every: 4, from: 2),
        Habit(day: 3, start: "10:00", end: "10:30", title: "Standup", cal: "work"),
        Habit(day: 3, start: "17:00", end: "18:00", title: "Office hours", cal: "side", like: "d4"),
        Habit(day: 4, start: "08:00", end: "09:45", title: "Deep work", cal: "work"),
        Habit(day: 4, start: "15:00", end: "15:45", title: "Demo and drinks", cal: "work", every: 2),
        Habit(day: 5, start: "11:00", end: "12:30", title: "Brunch", cal: "family", every: 3, from: 2),
        Habit(day: 5, start: "10:00", end: "11:00", title: "Market", cal: "personal", every: 2, from: 1),
        Habit(day: 6, start: "09:45", end: "11:30", title: "Long run", cal: "club", like: "g1"),
        Habit(day: 6, start: "19:00", end: "20:00", title: "Flat dinner", cal: "personal", like: "wg"),
    ]

    /// Single events: days after Mon 28 Sep, start, end, title, calendar.
    private static let single: [(Int, String, String, String, String)] = [
        (-26, "13:00", "14:00", "Lunch with Lea", "personal"), (-20, "16:00", "17:00", "Budget talk", "work"), (-17, "20:00", "22:30", "Open air cinema", "family"),
        (-12, "11:00", "12:00", "Client call", "work"), (-9, "15:00", "18:00", "Help Jonas move", "personal"), (-5, "18:00", "19:30", "Pottery class", "personal"),
        (7, "11:00", "12:00", "Client call", "work"), (8, "12:30", "13:30", "Lunch with Ines", "personal"), (9, "15:30", "16:15", "Dentist", "personal"),
        (10, "19:30", "22:00", "Concert", "family"), (11, "12:00", "12:45", "Hiring call", "work"), (12, "15:00", "17:00", "Repair the bike", "personal"),
        (14, "11:00", "12:30", "Research interviews", "work"), (15, "20:00", "21:30", "Book club", "personal"), (16, "14:00", "15:00", "Contract review", "side"),
        (17, "19:00", "21:00", "Cook with Mara", "personal"), (21, "16:30", "17:30", "Parents' evening", "family"), (22, "12:00", "13:00", "Lunch with Sven", "work"),
        (23, "15:00", "16:30", "Pitch rehearsal", "side"), (24, "20:00", "22:00", "Theatre", "family"), (25, "11:00", "12:00", "Release check", "work"),
        (28, "11:00", "11:45", "Client call", "work"), (29, "20:00", "21:30", "Quiz night", "personal"), (30, "15:00", "16:00", "Eye test", "personal"),
        (31, "12:00", "13:30", "Team lunch", "work"), (32, "18:00", "20:00", "Pumpkin carving", "family"), (36, "13:00", "14:00", "Usability test", "work"),
        (37, "18:00", "19:30", "Pottery class", "personal"), (39, "19:30", "22:00", "Dinner at Nina's", "family"), (44, "16:00", "17:00", "Budget talk", "work"),
        (50, "20:00", "21:30", "Book club", "personal"), (58, "11:00", "12:00", "Client call", "work"), (65, "18:00", "19:30", "Christmas market", "family"),
    ]

    /// All-day events: days after Mon 28 Sep, length in days, title, calendar.
    private static let allDay: [(Int, Int, String, String)] = [
        (-24, 2, "Lake weekend", "family"), (-14, 1, "Pay the rent", "tasks"), (-11, 3, "Summer school", "side"),
        (8, 1, "Pay the insurance", "tasks"), (11, 3, "Theo in town", "personal"), (15, 1, "Jonas's birthday", "personal"),
        (18, 3, "Trip to Hamburg", "family"), (22, 2, "Team offsite", "work"), (26, 1, "Half marathon", "club"),
        (28, 1, "Send the invoices", "tasks"), (33, 1, "Mara's birthday", "personal"), (37, 2, "Design conference", "work"),
        (46, 3, "Trip to the coast", "family"), (56, 1, "Send the invoices", "tasks"), (87, 3, "Christmas holidays", "family"),
    ]

    static func events() -> [CalendarEvent] {
        let known = Dictionary(uniqueKeysWithValues: V4.seeds().map { ($0.id, $0) })
        var out: [CalendarEvent] = []
        for w in weeks where w != 0 {
            for (i, h) in habits.enumerated() where (w - h.from) % h.every == 0 {
                var s = h.like.flatMap { known[$0] } ?? V4.Seed(id: "", day: 0, title: h.title, cal: h.cal)
                s.day = w * 7 + h.day; s.start = V4.m(h.start); s.end = V4.m(h.end)
                var e = V4.event(s)
                e.id = "v4.around.\(w).\(i)"
                out.append(e)
            }
        }
        for (i, s) in single.enumerated() { out.append(V4.event(V4.Seed(id: "around.s\(i)", day: s.0, start: V4.m(s.1), end: V4.m(s.2), title: s.3, cal: s.4))) }
        for (i, s) in allDay.enumerated() {
            out.append(V4.event(V4.Seed(id: "around.a\(i)", day: s.0, title: s.2, cal: s.3, allDay: true, span: s.1, reminders: [], free: true)))
        }
        return out
    }
}

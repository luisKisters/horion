import Foundation

/// One row of the event panel, in the order the right column shows them.
public enum EditorRow: String, CaseIterable, Sendable {
    case title, when, calendar, going, call, location, participants, repeats, notes, reminders, availability, visibility

    /// The rows an event can get from the add strip under it, in the strip's order.
    public static let addable: [EditorRow] = [.participants, .call, .location, .repeats, .notes]

    /// The empty row of a new event.
    public var name: String? {
        switch self {
        case .participants: "Guests"
        case .call: "Video call"
        case .location: "Place"
        case .repeats: "Repeat"
        case .notes: "Notes"
        default: nil
        }
    }

    /// The add button's tooltip, and what the opened, still empty row shows.
    public var placeholder: String? {
        switch self {
        case .participants: "Add guests"
        case .call: "Add call"
        case .location: "Add location"
        case .repeats: "Repeat"
        case .notes: "Add notes"
        default: nil
        }
    }
}

/// What decides which rows an event shows.
public struct EditorContext: Equatable, Sendable {
    public var event: CalendarEvent
    /// The event as the store has it, when changes wait to be sent: a value they removed keeps its row (it can be put back).
    public var base: CalendarEvent?
    /// I may change the shared fields (title, time, guests, call, place, notes).
    public var canEdit: Bool
    /// The event is being created and not saved yet.
    public var isDraft: Bool
    /// A Google Meet link is made when the event is saved.
    public var newMeet: Bool
    /// The reminders a new event in this calendar gets.
    public var defaultReminders: [Int]
    /// The row the add strip opened, or whose field has the keyboard: it stays while it is empty.
    public var opened: EditorRow?

    /// There is more than one calendar to choose from: a new event names its own.
    public var choosesCalendar: Bool

    public init(_ event: CalendarEvent, base: CalendarEvent? = nil, canEdit: Bool, isDraft: Bool, newMeet: Bool = false,
                defaultReminders: [Int] = [], choosesCalendar: Bool = false, opened: EditorRow? = nil) {
        self.event = event; self.base = base; self.canEdit = canEdit; self.isDraft = isDraft; self.newMeet = newMeet
        self.defaultReminders = defaultReminders; self.opened = opened; self.choosesCalendar = choosesCalendar
    }
}

public enum EditorRows {
    /// Title and time, then only what the event has. Busy or free, visibility and reminders show when they differ from the default.
    public static func rows(_ c: EditorContext) -> [EditorRow] {
        EditorRow.allCases.filter { r in r == c.opened || has(r, c.event, c) || c.base.map { has(r, $0, c) } ?? false }
    }

    /// The add strip: what the event does not have yet.
    public static func adds(_ c: EditorContext) -> [EditorRow] {
        guard c.canEdit else { return [] }
        let there = rows(c)
        return EditorRow.addable.filter { !there.contains($0) }
    }

    /// The rows on screen. A new event shows what it does not have yet as empty rows, each where its filled row will stand.
    public static func shown(_ c: EditorContext) -> [EditorRow] {
        let there = rows(c)
        return c.isDraft && c.canEdit ? EditorRow.allCases.filter { there.contains($0) || EditorRow.addable.contains($0) } : there
    }

    private static func has(_ r: EditorRow, _ e: CalendarEvent, _ c: EditorContext) -> Bool {
        switch r {
        case .title, .when: true
        case .calendar: c.isDraft && c.choosesCalendar
        // only an invitation from someone else asks for an answer
        case .going: !c.isDraft && !e.iAmOrganizer && e.attendees.contains(where: \.isMe) && hasGuests(e)
        case .call: c.newMeet || !blank(e.conferencing) || CallLink.parse(e) != nil
        case .location: !blank(e.location)
        case .participants: hasGuests(e)
        case .repeats: e.isRecurring
        case .notes: !blank(MeetNotes.visible(e.notes).text)
        case .reminders: !e.reminders.isEmpty && e.reminders != c.defaultReminders
        case .availability: e.availability != defaultAvailability(allDay: e.isAllDay)
        case .visibility: e.visibility != .standard
        }
    }

    private static func blank(_ s: String) -> Bool { s.allSatisfy(\.isWhitespace) }

    /// Guests other than me.
    public static func hasGuests(_ e: CalendarEvent) -> Bool { e.attendees.contains { !$0.isMe } }

    /// An all-day event does not block the day.
    public static func defaultAvailability(allDay: Bool) -> Availability { allDay ? .free : .busy }

    /// Nothing was typed or chosen in a new event yet: a click elsewhere drops it.
    public static func isEmpty(_ e: CalendarEvent, newMeet: Bool) -> Bool {
        let c = EditorContext(e, canEdit: true, isDraft: true, newMeet: newMeet)
        return blank(e.title) && !EditorRow.addable.contains { has($0, e, c) }
    }

    /// "Mara Hoffmann", "Mara Hoffmann and Theo Park", "Mara Hoffmann, Theo Park and 3 more": the guests in one line, without me.
    public static func names(_ attendees: [Attendee]) -> String {
        let n = attendees.filter { !$0.isMe }.map(\.label)
        if n.count <= 2 { return n.joined(separator: " and ") }
        return "\(n[0]), \(n[1]) and \(n.count - 2) more"
    }

    /// The fields guests see. A change to one of them is an update to send; reminders, colour, calendar, availability and my reply are mine.
    public static func sharedChanged(_ a: CalendarEvent, _ b: CalendarEvent) -> Bool {
        a.title != b.title || a.start != b.start || a.end != b.end || a.isAllDay != b.isAllDay || a.recurrence != b.recurrence
            || a.location != b.location || a.notes != b.notes || a.conferencing != b.conferencing || guests(a) != guests(b)
    }

    /// `target` with my own fields (reminders, colour, calendar, availability, visibility, my reply) taken from `source`.
    public static func personal(of source: CalendarEvent, onto target: CalendarEvent) -> CalendarEvent {
        var t = target
        t.reminders = source.reminders; t.colorHex = source.colorHex; t.calendarID = source.calendarID
        t.availability = source.availability; t.visibility = source.visibility; t.status = source.status
        return t
    }

    /// What was changed between `a` and `b` besides the time, the rule and the guests, on another occurrence of the series.
    public static func carry(from a: CalendarEvent, to b: CalendarEvent, onto other: CalendarEvent) -> CalendarEvent {
        var o = other
        func take<T: Equatable>(_ key: WritableKeyPath<CalendarEvent, T>) { if a[keyPath: key] != b[keyPath: key] { o[keyPath: key] = b[keyPath: key] } }
        take(\.title); take(\.location); take(\.notes)
        // Google makes a Meet for one event; its address is not the series' own
        if !b.conferencing.contains("meet.google.com") { take(\.conferencing) }
        take(\.colorHex); take(\.reminders); take(\.availability); take(\.visibility)
        return o
    }

    /// The guest list without the replies (a reply is not a change to send).
    static func guests(_ e: CalendarEvent) -> [String] { e.attendees.map { "\($0.email)|\($0.name ?? "")|\($0.isOptional)" } }

    /// "2 yes, 1 maybe, 1 no, 1 open" (mockup `gsum`): every entry, mine included, the organizer counted as yes.
    public static func replySummary(_ attendees: [Attendee]) -> String {
        var yes = 0, maybe = 0, no = 0, none = 0
        for a in attendees {
            switch a.isOrganizer ? .confirmed : a.status {
            case .confirmed: yes += 1
            case .tentative: maybe += 1
            case .declined: no += 1
            case .needsAction: none += 1
            }
        }
        return [yes > 0 ? "\(yes) yes" : nil, maybe > 0 ? "\(maybe) maybe" : nil, no > 0 ? "\(no) no" : nil, none > 0 ? "\(none) open" : nil]
            .compactMap { $0 }.joined(separator: ", ")
    }

    /// "5 people", "1 person": me included.
    public static func participantCount(_ n: Int) -> String { n == 1 ? "1 person" : "\(n) people" }

    /// "organiser · you", "optional"
    public static func role(_ a: Attendee) -> String {
        [a.isOrganizer ? "organiser" : nil, a.isMe ? "you" : nil, a.isOptional ? "optional" : nil].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Reminder rows (mockup `remLabel`): minutes before the start.
public enum Reminders {
    /// The choices of the reminder menu.
    public static let choices = [0, 5, 10, 15, 30, 60, 1440]

    /// "At start", "10 min before", "1 hour before", "2 hours before", "1 day before"
    public static func label(_ m: Int) -> String {
        m == 0 ? "At start" : "\(amount(m)) before"
    }

    /// The panel's row: "10 min before", "10 min, 1 hour before", "At start, 10 min before".
    public static func text(_ list: [Int]) -> String {
        list.map(amount).joined(separator: ", ") + (list.contains { $0 > 0 } ? " before" : "")
    }

    /// "10 min", "1 hour", "2 days". "At start" for 0.
    public static func amount(_ m: Int) -> String {
        if m <= 0 { return "At start" }
        if m < 60 { return "\(m) min" }
        if m < 1440 { return m % 60 == 0 ? "\(m / 60) hour\(m > 60 ? "s" : "")" : "\(m / 60)h \(m % 60)m" }
        return m % 1440 == 0 ? "\(m / 1440) day\(m > 1440 ? "s" : "")" : "\(m / 60) hours"
    }

    /// Adds the reminder, or removes it when it is there. The list stays unique and sorted.
    public static func toggled(_ list: [Int], _ m: Int) -> [Int] {
        list.contains(m) ? list.filter { $0 != m } : Array(Set(list + [max(0, m)])).sorted()
    }
}

/// The 11 Google event colours (mockup `SWATCHES`), in Google's order.
public enum EventColors {
    public struct Swatch: Equatable, Sendable { public let hex: String; public let name: String }
    public static let google: [Swatch] = [
        Swatch(hex: "#D9443A", name: "Tomato"), Swatch(hex: "#C9736A", name: "Flamingo"), Swatch(hex: "#F2884B", name: "Tangerine"),
        Swatch(hex: "#F2C94C", name: "Banana"), Swatch(hex: "#5FB97E", name: "Sage"), Swatch(hex: "#9BD9C0", name: "Mint"),
        Swatch(hex: "#5DADE2", name: "Peacock"), Swatch(hex: "#5B8DEF", name: "Blueberry"), Swatch(hex: "#A9A6F5", name: "Lavender"),
        Swatch(hex: "#9254DE", name: "Grape"), Swatch(hex: "#B9B9B9", name: "Graphite"),
    ]
}

/// The notes as the editor shows them: Google's Meet block hidden.
public enum MeetNotes {
    /// The notes without the Meet block, and whether there was one.
    public static func visible(_ raw: String) -> (text: String, hidden: Bool) {
        let notes = NotesText.plain(raw)
        // The editor's own layout (text, a blank line, the block at the end) round-trips exactly, trailing new lines included.
        if let b = block(notes), notes.hasSuffix("\n\n" + b) { return (String(notes.dropLast(b.count + 2)), true) }
        let s = CallLink.stripMeetBoilerplate(notes)
        return (s.notes, s.hadMeet)
    }

    /// The notes after the user edited the visible part: the Meet block stays at the end, as Google wrote it.
    public static func replacingVisible(in notes: String, with text: String) -> String {
        guard let block = block(NotesText.plain(notes)) else { return text }
        return text.isEmpty ? block : text + "\n\n" + block
    }

    /// The first Meet block (both fence lines included), or nil.
    static func block(_ notes: String) -> String? {
        let lines = notes.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        func fence(_ l: String) -> Bool {
            l.trimmingCharacters(in: .whitespaces).range(of: #"^-::~[:~]*::-$"#, options: .regularExpression) != nil
        }
        var i = 0
        while i < lines.count {
            if fence(lines[i]), let close = lines[(i + 1)...].firstIndex(where: fence),
               lines[(i + 1)..<close].contains(where: { $0.contains("meet.google.com/") }) {
                return lines[i...close].joined(separator: "\n")
            }
            i += 1
        }
        return nil
    }

    /// Google's block for a Meet code (mockup `BOILER`), for the demo data.
    public static func boilerplate(_ code: String) -> String {
        let fence = "-::~:~::~:~:~:~:~:~:~:~:~:~:~:~:~:~:~:~::~:~::-"
        return "\(fence)\nJoin with Google Meet: https://meet.google.com/\(code)\n\nLearn more about Meet at: https://support.google.com/a/users/answer/9282720\n\nPlease do not edit this section.\n\(fence)"
    }
}

/// A place the location field suggests (MapKit's completer, or the demo list).
public struct PlaceSuggestion: Equatable, Hashable, Sendable {
    public var title: String
    public var subtitle: String
    public init(title: String, subtitle: String) { self.title = title; self.subtitle = subtitle }
    /// What the field takes: "Market Hall, 42 Station Road".
    public var text: String { subtitle.isEmpty ? title : "\(title), \(subtitle)" }

    /// The demo places (mockup `PLACES`, invented).
    public static let demo: [PlaceSuggestion] = [
        ("Northwind Studio", "40 Market Street"), ("Market Street", "City centre"), ("Market Street 12", "City centre"), ("Café Lumen", "2 Market Street"),
        ("Market Hall", "42 Station Road"), ("St. Mary's Hall", "8 Church Square"), ("Harbour Street 12", "Old town"), ("Riverside Park", "River Road"),
        ("Central Station", "1 Station Square"), ("Coworking Loft", "23 Canal Street"), ("City Library", "72 Park Avenue"), ("Common Field", "Airfield Road"),
    ].map { PlaceSuggestion(title: $0.0, subtitle: $0.1) }

    /// Mockup `placesFor`: two letters or more, matched anywhere in the name or address, at most 5, never the text itself.
    public static func filter(_ list: [PlaceSuggestion], _ query: String) -> [PlaceSuggestion] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard q.count >= 2 else { return [] }
        return Array(list.filter { "\($0.title) \($0.subtitle)".lowercased().contains(q) && $0.text != query }.prefix(5))
    }
}

import Foundation

/// My answer to an event. `needsAction`: invited, not answered yet.
public enum ResponseStatus: String, Sendable, Hashable, CaseIterable { case confirmed, tentative, declined, needsAction }
public enum Availability: String, Sendable, Hashable, CaseIterable { case busy, free }
public enum EventVisibility: String, Sendable, Hashable, CaseIterable { case standard, `public`, `private` }

public enum CalendarKindIcon: String, Sendable, Hashable { case standard, feed }

public struct CalendarInfo: Identifiable, Hashable, Sendable {
    public var id: String
    public var accountID: String
    public var title: String
    public var colorHex: String
    public var icon: CalendarKindIcon
    public var isDefault: Bool
    public var isVisibleByDefault: Bool
    public var isWritable: Bool
    /// Somebody else's busy times, without titles.
    public var isBusyOnly: Bool

    public init(id: String, accountID: String, title: String, colorHex: String, icon: CalendarKindIcon = .standard,
                isDefault: Bool = false, isVisibleByDefault: Bool = true, isWritable: Bool = true, isBusyOnly: Bool = false) {
        self.id = id; self.accountID = accountID; self.title = title; self.colorHex = colorHex; self.icon = icon
        self.isDefault = isDefault; self.isVisibleByDefault = isVisibleByDefault; self.isWritable = isWritable; self.isBusyOnly = isBusyOnly
    }
}

public struct CalendarAccount: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var calendars: [CalendarInfo]
    public init(id: String, name: String, calendars: [CalendarInfo]) {
        self.id = id; self.name = name; self.calendars = calendars
    }
}

public struct Teammate: Identifiable, Hashable, Sendable {
    public var id: String { email }
    public var name: String
    public var email: String
    public init(name: String, email: String) { self.name = name; self.email = email }
}

public struct Recurrence: Hashable, Sendable {
    public enum Frequency: String, Sendable, Hashable, CaseIterable { case daily, weekly, monthly, yearly }
    public var frequency: Frequency
    public var interval: Int
    /// Calendar weekday numbers (1 = Sunday ... 7 = Saturday). Empty means "the weekday of the start date".
    public var weekdays: [Int]
    public var until: Date?
    /// The calendar's own text of a rule that the fields above cannot hold all of (COUNT, BYDAY=1MO, BYMONTHDAY, BYSETPOS, a second
    /// rule). Horion shows such a rule read-only and writes this text back as it is. Empty when the fields hold the whole rule.
    public var original: [String] = []
    /// The series' skipped and added dates (Google's EXDATE and RDATE lines): a new rule keeps them. Not part of `==`, because the
    /// editor does not change them: a rule picked in the Repeat menu equals the same rule read from the calendar.
    public var dates: [String] = []
    public var isHeld: Bool { original.isEmpty }
    public init(frequency: Frequency, interval: Int = 1, weekdays: [Int] = [], until: Date? = nil) {
        self.frequency = frequency; self.interval = max(1, interval); self.weekdays = weekdays; self.until = until
    }
    public static func == (a: Recurrence, b: Recurrence) -> Bool {
        a.frequency == b.frequency && a.interval == b.interval && a.weekdays == b.weekdays && a.until == b.until && a.original == b.original
    }
    public func hash(into h: inout Hasher) { h.combine(frequency); h.combine(interval); h.combine(weekdays); h.combine(until); h.combine(original) }
}

public struct CalendarEvent: Identifiable, Hashable, Sendable {
    public var id: String
    /// Shared by every occurrence of a recurring event.
    public var seriesID: String?
    public var calendarID: String
    public var title: String
    public var start: Date
    /// Exclusive end. For all-day events this is the start of the day after the last day.
    public var end: Date
    public var isAllDay: Bool
    /// My answer. Kept in step with my own entry in `attendees`.
    public var status: ResponseStatus {
        didSet { if let i = attendees.firstIndex(where: \.isMe) { attendees[i].status = status } }
    }
    public var location: String
    public var notes: String
    public var recurrence: Recurrence?
    /// The guest list, my own entry and the organizer included.
    public var attendees: [Attendee]
    public var conferencing: String
    /// Minutes before the start, unique and sorted.
    public var reminders: [Int] { didSet { if reminders != Self.normalized(reminders) { reminders = Self.normalized(reminders) } } }
    public var availability: Availability
    public var visibility: EventVisibility
    public var timeZoneID: String
    /// Set for events that belong to an overlaid teammate.
    public var ownerEmail: String?
    /// Per-event color override (replaces the calendar color).
    public var colorHex: String?
    /// The id the server shares with other clients (Google `iCalUID`, EventKit `calendarItemExternalIdentifier`): the same event seen
    /// through EventKit's CalDAV copy and through the Google API has the same one.
    public var externalID: String? = nil
    /// The event's page on the calendar's website (Google's `htmlLink`), for what Horion cannot edit itself.
    public var webLink: URL? = nil

    public init(id: String = UUID().uuidString, seriesID: String? = nil, calendarID: String, title: String,
                start: Date, end: Date, isAllDay: Bool = false,
                status: ResponseStatus = .confirmed, location: String = "", notes: String = "",
                recurrence: Recurrence? = nil, attendees: [Attendee] = [], conferencing: String = "",
                reminders: [Int] = [], availability: Availability = .busy,
                visibility: EventVisibility = .standard, timeZoneID: String = "Europe/Berlin",
                ownerEmail: String? = nil, colorHex: String? = nil) {
        self.id = id; self.seriesID = seriesID; self.calendarID = calendarID; self.title = title
        self.start = start; self.end = max(end, start); self.isAllDay = isAllDay
        self.status = status; self.location = location; self.notes = notes; self.recurrence = recurrence
        self.attendees = attendees
        if let i = self.attendees.firstIndex(where: \.isMe) { self.attendees[i].status = status }
        self.conferencing = conferencing
        self.reminders = Self.normalized(reminders)
        self.availability = availability; self.visibility = visibility; self.timeZoneID = timeZoneID
        self.ownerEmail = ownerEmail; self.colorHex = colorHex
    }

    /// This edit of `base`, made to the event as it is now: only what the edit changed is taken over. The times are one thing.
    public func rebased(from base: CalendarEvent, onto now: CalendarEvent) -> CalendarEvent {
        var e = now
        func take<T: Equatable>(_ k: WritableKeyPath<CalendarEvent, T>) { if self[keyPath: k] != base[keyPath: k] { e[keyPath: k] = self[keyPath: k] } }
        take(\.calendarID); take(\.title); take(\.location); take(\.notes); take(\.recurrence); take(\.conferencing)
        take(\.reminders); take(\.availability); take(\.visibility); take(\.colorHex)
        if (start, end) != (base.start, base.end) || isAllDay != base.isAllDay || timeZoneID != base.timeZoneID {
            (e.start, e.end, e.isAllDay, e.timeZoneID) = (start, end, isAllDay, timeZoneID)
        }
        if let guests = GoogleMapping.mergedGuests(base: base, edited: self, now: now) { e.attendees = guests }
        take(\.status)
        return e
    }

    public var durationMinutes: Int { Int((end.timeIntervalSince(start) / 60).rounded()) }
    /// Has a part in `r`. An event without a length counts by its start.
    public func touches(_ r: DateInterval) -> Bool { end > r.start && start < r.end || start == end && start >= r.start && start < r.end }
    public var isRecurring: Bool { recurrence != nil || seriesID != nil }
    /// The Repeat menu may change the rule: Horion holds all of it, and a series' rule is known (a Google instance's is read later).
    public var ruleEditable: Bool { recurrence?.isHeld ?? (seriesID == nil) }

    static func normalized(_ r: [Int]) -> [Int] { Array(Set(r.filter { $0 >= 0 })).sorted() }

    /// The other guests' labels (name, else address), my own entry left out.
    public var participants: [String] { attendees.filter { !$0.isMe }.map(\.label) }

    /// The organizer's entry, when the guest list has one.
    public var organizer: Attendee? { attendees.first { $0.isOrganizer } }
    /// My own entry is the organizer's.
    public var iAmOrganizer: Bool { attendees.contains { $0.isMe && $0.isOrganizer } }

    /// My answer as the grid and the "+N" stack read it: the organizer counts as accepted (mockup `myResp`).
    public var myReply: ResponseStatus { iAmOrganizer ? .confirmed : status }
}

public enum ViewMode: Hashable, Sendable {
    case day, week, month
    /// 2...9 visible days.
    case custom(Int)

    public var dayCount: Int {
        switch self {
        case .day: 1
        case .week: 7
        case .month: 7
        case .custom(let n): min(9, max(2, n))
        }
    }
    public var title: String {
        switch self {
        case .day: "Day"
        case .week: "Week"
        case .month: "Month"
        case .custom(let n): "\(n) days"
        }
    }
}

/// A reversible change to the store, used by undo.
public enum EventChange: Sendable {
    case created(CalendarEvent)
    case deleted(CalendarEvent)
    /// A change or delete of "All events" or "This and following", made on this occurrence. The store knows it by the id.
    case series(CalendarEvent, UUID)
    case updated(old: CalendarEvent, new: CalendarEvent)
    /// A new event that was thrown away before it was saved: undo opens it again.
    case discarded(CalendarEvent)
}

public struct UndoStack: Sendable {
    public private(set) var changes: [EventChange] = []
    public let limit: Int
    public init(limit: Int = 100) { self.limit = limit }
    public var isEmpty: Bool { changes.isEmpty }
    public mutating func push(_ c: EventChange) {
        changes.append(c)
        if changes.count > limit { changes.removeFirst(changes.count - limit) }
    }
    public mutating func pop() -> EventChange? { changes.popLast() }
    /// Takes one change of a series off. Returns the event it was made on.
    public mutating func drop(series id: UUID) -> CalendarEvent? {
        for (i, c) in changes.enumerated() { if case .series(let e, id) = c { changes.remove(at: i); return e } }
        return nil
    }
    public mutating func map(_ f: (CalendarEvent) -> CalendarEvent) {
        changes = changes.map {
            switch $0 {
            case .created(let e): .created(f(e))
            case .deleted(let e): .deleted(f(e))
            case .series(let e, let id): .series(f(e), id)
            case .updated(let old, let new): .updated(old: f(old), new: f(new))
            case .discarded(let e): .discarded(f(e))
            }
        }
    }
}

import Foundation

/// Pulling an end of an event in the all-day lane.
public enum AllDaySpan {
    /// The event's new start and end when its last day (`end`) or its first day is pulled to `day`. It keeps at least one day. An event
    /// with times (24 hours or more) keeps its times of day, and stays long enough for the lane.
    public static func pulled(start: Date, end: Date, isAllDay: Bool, atEnd: Bool, to day: Date, math: CalendarMath) -> (start: Date, end: Date) {
        let first = math.startOfDay(start), last = math.startOfDay(end > start ? end.addingTimeInterval(-1) : end)
        func fits(_ s: Date, _ e: Date) -> Bool { isAllDay ? s < e : math.addDays(s, 1) <= e }
        if atEnd {
            var e = math.addDays(end, max(math.daysBetween(last, day), math.daysBetween(last, first)))
            while !fits(start, e) { e = math.addDays(e, 1) }
            return (start, e)
        }
        var s = math.addDays(start, min(math.daysBetween(first, day), math.daysBetween(first, last)))
        while !fits(s, end) { s = math.addDays(s, -1) }
        return (s, end)
    }
}

/// How many days a window has room for (keys 2 to 9).
public enum DayRoom {
    /// A narrower day cannot show the titles of its events.
    public static let narrowest = 80.0
    /// The chosen number of days, or as many as fit side by side in `width`; never fewer than two.
    public static func days(_ wanted: Int, in width: Double) -> Int { min(wanted, max(2, Int(min(width, 10_000) / narrowest))) }
}

/// "All events" after one occurrence was moved: the times of the series' first event.
public enum SeriesShift {
    /// Moved by as much as the occurrence, in days and time of day: seconds would put it an hour off, or on another day, when the clocks
    /// changed in between. `allDay`: the first event is an all-day event.
    public static func first(_ first: Date, allDay: Bool, old: CalendarEvent, new: CalendarEvent, math: CalendarMath) -> (start: Date, end: Date) {
        let days = math.daysBetween(old.start, new.start)
        if new.isAllDay {
            let day = math.addDays(math.startOfDay(first), days)
            return (day, math.addDays(day, math.daysBetween(new.start, new.end)))
        }
        let minutes = math.minutesSinceMidnight(new.start)
        let s = allDay || old.isAllDay ? math.date(on: math.addDays(math.startOfDay(first), days), minutes: minutes)
            : math.shift(first, days: days, minutes: minutes - math.minutesSinceMidnight(old.start))
        return (s, s.addingTimeInterval(new.end.timeIntervalSince(new.start)))
    }
}

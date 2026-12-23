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

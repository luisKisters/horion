import Foundation

/// All calendar arithmetic goes through this type so the week start and time zone are decided in one place.
public struct CalendarMath: Sendable {
    public var calendar: Calendar

    /// `firstWeekday` as in `Calendar` (1 = Sunday, 2 = Monday).
    public init(timeZone: TimeZone = TimeZone(identifier: "Europe/Berlin") ?? .current, firstWeekday: Int = 2) {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        c.locale = Locale(identifier: "en_US_POSIX")
        c.firstWeekday = firstWeekday
        c.minimumDaysInFirstWeek = 4
        calendar = c
    }

    /// The user's time zone and first weekday (System Settings, Language and Region).
    public static var system: CalendarMath { CalendarMath(timeZone: .current, firstWeekday: Calendar.autoupdatingCurrent.firstWeekday) }

    public var timeZone: TimeZone { calendar.timeZone }

    public func startOfDay(_ d: Date) -> Date { calendar.startOfDay(for: d) }

    public func addDays(_ d: Date, _ n: Int) -> Date {
        calendar.date(byAdding: .day, value: n, to: d) ?? d.addingTimeInterval(Double(n) * 86_400)
    }

    public func addMonths(_ d: Date, _ n: Int) -> Date {
        calendar.date(byAdding: .month, value: n, to: d) ?? d
    }

    /// 0 = first day of the week (Monday by default).
    public func weekdayIndex(_ d: Date) -> Int {
        (calendar.component(.weekday, from: d) - calendar.firstWeekday + 7) % 7
    }

    public func startOfWeek(_ d: Date) -> Date { addDays(startOfDay(d), -weekdayIndex(d)) }

    public func startOfMonth(_ d: Date) -> Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: d)) ?? startOfDay(d)
    }

    /// The start of the day that `d` is in by `old`, in this time zone.
    public func keepingDay(_ d: Date, from old: CalendarMath) -> Date {
        calendar.date(from: old.calendar.dateComponents([.year, .month, .day], from: d)) ?? d
    }
    /// An all-day event stays on its days in another time zone; any other event is a moment and stays as it is.
    public func keepingDay(_ e: CalendarEvent, from old: CalendarMath) -> CalendarEvent {
        guard e.isAllDay else { return e }
        var e = e
        e.start = keepingDay(e.start, from: old); e.end = keepingDay(e.end, from: old)
        return e
    }

    public func isWeekend(_ d: Date) -> Bool { let w = calendar.component(.weekday, from: d); return w == 1 || w == 7 }

    public func isSameDay(_ a: Date, _ b: Date) -> Bool { calendar.isDate(a, inSameDayAs: b) }

    public func isSameMonth(_ a: Date, _ b: Date) -> Bool {
        calendar.component(.month, from: a) == calendar.component(.month, from: b)
            && calendar.component(.year, from: a) == calendar.component(.year, from: b)
    }

    /// Whole calendar days from a to b (b - a), DST safe.
    public func daysBetween(_ a: Date, _ b: Date) -> Int {
        calendar.dateComponents([.day], from: startOfDay(a), to: startOfDay(b)).day ?? 0
    }

    public func days(from start: Date, count: Int) -> [Date] {
        let s = startOfDay(start)
        return (0..<count).map { addDays(s, $0) }
    }

    public func minutesSinceMidnight(_ d: Date) -> Int {
        let c = calendar.dateComponents([.hour, .minute], from: d)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    public func date(on day: Date, minutes: Int) -> Date {
        // Grid minutes describe a wall clock, not elapsed time since midnight.
        // Normalize whole days separately: 24:00 is the next midnight on 23/25-hour days too.
        let dayOffset = Int(floor(Double(minutes) / 1440))
        let minute = minutes - dayOffset * 1440
        let target = dayOffset == 0 ? day : addDays(day, dayOffset)
        var components = calendar.dateComponents([.year, .month, .day], from: target)
        components.hour = minute / 60; components.minute = minute % 60; components.second = 0
        let result = calendar.date(from: components) ?? startOfDay(target)
        // Component construction is cheap. Only a nonexistent spring-forward time needs a matching search.
        if minutesSinceMidnight(result) == minute { return result }
        return calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: target,
                             matchingPolicy: .nextTime, repeatedTimePolicy: .first) ?? result
    }

    /// `d` moved by whole days and by minutes on the wall clock, as the grid counts them. On a clock-change day
    /// 01:00 plus 120 minutes is 03:00, not the 02:00 that elapsed time gives.
    public func shift(_ d: Date, days: Int, minutes: Int) -> Date {
        guard days != 0 || minutes != 0 else { return d }
        let seconds = d.timeIntervalSince(calendar.dateInterval(of: .minute, for: d)?.start ?? d)   // an imported 09:00:45 keeps its 45 s
        return date(on: addDays(startOfDay(d), days), minutes: minutesSinceMidnight(d) + minutes).addingTimeInterval(seconds)
    }

    /// The ISO week number of the week row that holds `d`, counted by the row's Monday. With a Sunday start, ISO puts the
    /// row's Sunday in the week before; the other six days are in the week after.
    public func weekNumber(_ d: Date) -> Int {
        var iso = Calendar(identifier: .iso8601)
        iso.timeZone = timeZone
        let monday = addDays(startOfWeek(d), (2 - calendar.firstWeekday + 7) % 7)
        return iso.component(.weekOfYear, from: monday)
    }

    public func date(year: Int, month: Int, day: Int, hour: Int = 0, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)) ?? Date(timeIntervalSince1970: 0)
    }

    public func components(_ d: Date) -> DateComponents {
        calendar.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: d)
    }

    public func day(_ d: Date) -> Int { calendar.component(.day, from: d) }
    public func month(_ d: Date) -> Int { calendar.component(.month, from: d) }
    public func year(_ d: Date) -> Int { calendar.component(.year, from: d) }

    /// Six rows of seven days starting on the week start of the week containing the 1st (mini calendar and month view).
    public func monthGrid(for d: Date) -> [[Date]] {
        let first = startOfWeek(startOfMonth(d))
        return (0..<6).map { row in (0..<7).map { col in addDays(first, row * 7 + col) } }
    }

    /// Start day of the visible range for a view mode. `leftAligned` starts the range on `anchor` itself.
    public func visibleStart(mode: ViewMode, anchor: Date, leftAligned: Bool) -> Date {
        switch mode {
        case .day: return startOfDay(anchor)
        case .week: return leftAligned ? startOfDay(anchor) : startOfWeek(anchor)
        case .custom: return startOfDay(anchor)
        case .month: return startOfMonth(anchor)
        }
    }

    /// Anchor after moving one period forward (`direction` = 1) or back (-1).
    public func step(mode: ViewMode, anchor: Date, direction: Int) -> Date {
        switch mode {
        case .month: return addMonths(startOfMonth(anchor), direction)
        case .week: return addDays(anchor, 7 * direction)
        case .day: return addDays(anchor, direction)
        case .custom(let n): return addDays(anchor, min(7, max(2, n)) * direction)
        }
    }

    /// Range of days actually queried for a mode. Month covers the full 6-row grid.
    public func queryRange(mode: ViewMode, start: Date) -> DateInterval {
        switch mode {
        case .month:
            let first = startOfWeek(startOfMonth(start))
            return DateInterval(start: first, end: addDays(first, 42))
        default:
            let s = startOfDay(start)
            return DateInterval(start: s, end: addDays(s, mode.dayCount))
        }
    }
}

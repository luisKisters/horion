import Foundation

/// Fast, allocation-light formatting. No DateFormatter: month/weekday names are static tables.
public struct Fmt: Sendable {
    public var math: CalendarMath
    public var use24h: Bool
    public init(math: CalendarMath, use24h: Bool = true) { self.math = math; self.use24h = use24h }

    /// Whether the locale shows a 24-hour clock (follows the System Settings override through `Locale.current`).
    public static func uses24h(_ locale: Locale = .current) -> Bool {
        switch locale.hourCycle {
        case .zeroToEleven, .oneToTwelve: false
        case .zeroToTwentyThree, .oneToTwentyFour: true
        @unknown default: true
        }
    }

    public static let weekdayShort = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    public static let weekdayLong = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    public static let monthShort = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    public static let monthLong = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]

    private func pad(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }

    public func time(_ d: Date) -> String { time(minutes: math.minutesSinceMidnight(d)) }

    public func time(minutes m: Int) -> String {
        let m = ((m % 1440) + 1440) % 1440
        let h = m / 60, mm = m % 60
        if use24h { return "\(pad(h)):\(pad(mm))" }
        let h12 = h % 12 == 0 ? 12 : h % 12
        return "\(h12):\(pad(mm)) \(h < 12 ? "AM" : "PM")"
    }

    /// Times in the hour gutter, which has room for five figures. 12-hour clock: "5 PM" on an hour, else "5:15" (the hours around it say AM or PM).
    public func gutter(minutes m: Int) -> String {
        if use24h { return time(minutes: m) }
        let t = time(minutes: m)
        return m % 60 == 0 ? t.replacingOccurrences(of: ":00", with: "") : String(t.prefix { $0 != " " })
    }

    public func timeRange(_ s: Date, _ e: Date) -> String { "\(time(s))\u{2013}\(time(e))" }

    public func weekdayShort(_ d: Date) -> String { Self.weekdayShort[math.calendar.component(.weekday, from: d) - 1] }
    public func weekdayLong(_ d: Date) -> String { Self.weekdayLong[math.calendar.component(.weekday, from: d) - 1] }
    public func monthShort(_ d: Date) -> String { Self.monthShort[math.month(d) - 1] }
    public func monthLong(_ d: Date) -> String { Self.monthLong[math.month(d) - 1] }

    /// "September 2026"
    public func monthTitle(_ d: Date) -> String { "\(monthLong(d)) \(math.year(d))" }
    /// "Wed Sep 30"
    public func inspectorDate(_ d: Date) -> String { "\(weekdayShort(d)) \(monthShort(d)) \(math.day(d))" }
    /// "Thu Oct 1"
    public func sectionDate(_ d: Date) -> String { inspectorDate(d) }
    /// "Oct 12"
    public func monthDay(_ d: Date) -> String { "\(monthShort(d)) \(math.day(d))" }
}

public struct RecurrenceText: Equatable, Sendable {
    /// Bright part, e.g. "Every week".
    public var lead: String
    /// Dim part, e.g. "on Wed until Dec 18".
    public var rest: String
    public var full: String { rest.isEmpty ? lead : "\(lead) \(rest)" }
}

public enum RecurrenceDescriber {
    public static func describe(_ r: Recurrence, start: Date, fmt: Fmt) -> RecurrenceText {
        let unit: String
        switch r.frequency {
        case .daily: unit = "day"
        case .weekly: unit = "week"
        case .monthly: unit = "month"
        case .yearly: unit = "year"
        }
        var lead = r.interval == 1 ? "Every \(unit)" : "Every \(r.interval) \(unit)s"
        var rest: [String] = []
        if r.frequency == .weekly {
            let days = r.weekdays.isEmpty ? [fmt.math.calendar.component(.weekday, from: start)] : r.weekdays
            let sorted = days.sorted { (a, b) in
                let fw = fmt.math.calendar.firstWeekday
                return (a - fw + 7) % 7 < (b - fw + 7) % 7
            }
            if r.interval == 1 && Set(sorted) == Set([2, 3, 4, 5, 6]) {
                lead = "Every weekday"
            } else {
                rest.append("on " + sorted.map { Fmt.weekdayShort[$0 - 1] }.joined(separator: ", "))
            }
        } else if r.frequency == .monthly {
            rest.append("on day \(fmt.math.day(start))")
        }
        if let u = r.until {
            rest.append("until \(fmt.monthDay(u))")
        }
        return RecurrenceText(lead: lead, rest: rest.joined(separator: " "))
    }
}

public enum TimeParser {
    /// "9", "930", "0930", "9:30", "9.30", "9h30", "9:30 pm", "24" (end of day) -> minutes since midnight, 0...1440.
    /// Minutes take two digits ("9:5" is refused), as in the mockup's `parseTime`.
    public static func parse(_ raw: String) -> Int? {
        let s = raw.trimmingCharacters(in: .whitespaces).lowercased()
        guard let m = s.wholeMatch(of: /(\d{1,2})(?:[:.h]?(\d{2}))?\s*(am|pm)?/), var h = Int(m.1) else { return nil }
        let mi = m.2.flatMap { Int($0) } ?? 0
        if let ap = m.3 {
            guard (1...12).contains(h) else { return nil }
            h = h % 12 + (ap == "pm" ? 12 : 0)
        }
        guard mi <= 59, h * 60 + mi <= 1440 else { return nil }
        return h * 60 + mi
    }
}

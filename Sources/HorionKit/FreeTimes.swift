import Foundation

/// The free times of some days as text for a mail: "Mon 5 Jan: 09:00–11:00, 14:00–17:00", one line for each day.
public enum FreeTimes {
    /// Working hours, in minutes since midnight. A shorter gap than `shortest` is not worth a meeting.
    public static let hours = 9 * 60..<18 * 60, shortest = 30

    /// This event takes its time: Busy, and I said yes or maybe (events I organise count as yes until I say no). An event without a length takes none.
    public static func blocks(_ e: CalendarEvent) -> Bool {
        e.availability == .busy && e.end > e.start && e.status != .declined && (e.myReply == .confirmed || e.myReply == .tentative)
    }

    /// The free times of one day from `now` on; today starts at the next quarter of an hour.
    static func gaps(on day: Date, busy: [CalendarEvent], now: Date, math: CalendarMath) -> [Range<Int>] {
        let day = math.startOfDay(day), next = math.addDays(day, 1)
        guard next > now else { return [] }
        /// The minute of `d`, the next one when it has seconds.
        func minuteAfter(_ d: Date) -> Int { math.minutesSinceMidnight(d) + (math.calendar.component(.second, from: d) > 0 ? 1 : 0) }
        var from = hours.lowerBound, out: [Range<Int>] = []
        if now > day { from = max(from, (minuteAfter(now) + 14) / 15 * 15) }
        func free(until end: Int) { if end - from >= shortest { out.append(from..<end) } }
        for e in busy.filter({ blocks($0) && $0.start < next && $0.end > day }).sorted(by: { $0.start < $1.start }) {
            free(until: min(hours.upperBound, e.start <= day ? 0 : math.minutesSinceMidnight(e.start)))
            from = max(from, e.end >= next ? 1440 : minuteAfter(e.end))
        }
        free(until: hours.upperBound)
        return out
    }

    /// One line for each day that has free time. The weekend counts only when no other day has any.
    public static func lines(_ days: [Date], events: [CalendarEvent], now: Date, fmt: Fmt) -> [String] {
        let math = fmt.math
        func lines(_ days: [Date]) -> [String] {
            days.compactMap { d in
                let g = gaps(on: d, busy: events, now: now, math: math)
                guard !g.isEmpty else { return nil }
                let times = g.map { "\(fmt.time(minutes: $0.lowerBound))\u{2013}\(fmt.time(minutes: $0.upperBound))" }
                return "\(fmt.weekdayShort(d)) \(math.day(d)) \(fmt.monthShort(d)): " + times.joined(separator: ", ")
            }
        }
        let work = lines(days.filter { !math.isWeekend($0) })
        return work.isEmpty ? lines(days.filter(math.isWeekend)) : work
    }
}

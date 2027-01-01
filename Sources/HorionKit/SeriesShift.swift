import Foundation

/// "All events" and "This and following" after one occurrence was moved: the series' first event and its rule, for every kind of
/// calendar. A weekly event that goes from Tuesday to Monday repeats on Mondays from then on; its other weekdays stay.
public struct SeriesShift: Sendable {
    let old: CalendarEvent
    public let new: CalendarEvent
    /// Where the rule put the occurrence. It was on another day before when only that one was moved.
    public let place: Date
    public let math: CalendarMath

    public init(old: CalendarEvent, new: CalendarEvent, place: Date? = nil, math: CalendarMath) {
        self.old = old; self.new = new; self.place = place ?? old.start; self.math = math
    }

    /// The rule has no day that could move alone ("the first weekday of the month").
    public struct CannotMove: LocalizedError {
        public var errorDescription: String? { "Horion cannot move the day of this repeat rule. Move only this event, or pick another rule" }
    }

    /// The first event's new times and the series' new lines. `first`: the first event; nil: this and following, the series goes on
    /// from the moved one. `last`: when the first event ends; its length stays unless the edit changed the length. `allDay`,
    /// `zone`: the series is all-day, else its time zone, which its weekdays go by. `rules`: its RRULE, EXDATE and RDATE lines; none: only the times are asked for. `skip`: events that the new rule adds at the beginning and the series never had.
    public func moved(first: Date?, last: Date? = nil, allDay: Bool, zone: TimeZone, rules: [String]) throws -> (start: Date, end: Date, rules: [String], skip: [Date]) {
        // only words were edited: the times of the opened event can be its own
        if let first, let last, (old.start, old.end, old.isAllDay) == (new.start, new.end, new.isAllDay) { return (first, last, rules, []) }
        let own = CalendarMath(timeZone: zone)
        // Days are compared as days, without a time zone: midnight in UTC.
        func day(_ d: Date, _ isAllDay: Bool) -> Date { Civil.math.keepingDay(d, from: isAllDay ? math : own) }
        let from = day(first ?? place, allDay), to = day(new.start, new.isAllDay)
        var lines = rules, start = from, skip: [Date] = []
        /// Where an event of the old rule is now.
        var moved = { (d: Date) in d }
        let sameDay = Civil.math.daysBetween(day(old.start, old.isAllDay), to) == 0
        if !sameDay {
            let place = day(place, allDay)
            start = Civil.math.addDays(from, Civil.math.daysBetween(place, to))
            let at = rules.indices.filter { rules[$0].hasPrefix("RRULE:") }
            if at.count > 1 { throw CannotMove() }
            if let i = at.first {
                guard let r = RulePattern(rules[i], first: from)?.moved(from: place, to: to, zone: zone, minutes: allDay ? nil : own.minutesSinceMidnight(first ?? self.place)) else { throw CannotMove() }
                lines[i] = r.line; start = r.first; skip = r.skip; moved = r.moved
            }
        }
        // by the wall clock: seconds would put it an hour off, or on another day, when the clocks changed in between
        let minutes = own.minutesSinceMidnight(new.start), later = minutes - own.minutesSinceMidnight(first == nil ? self.place : old.start)
        func time(_ day: Date, like d: Date?) -> Date {
            if new.isAllDay { return math.keepingDay(day, from: Civil.math) }
            guard let d, !allDay, !old.isAllDay else { return own.date(on: own.keepingDay(day, from: Civil.math), minutes: minutes) }
            return own.shift(d, days: Civil.math.daysBetween(self.day(d, own), day), minutes: later)
        }
        // the skipped dates go along, or those events would come back
        if lines != rules || later != 0 || new.isAllDay != allDay {
            for i in lines.indices where lines[i].hasPrefix("EXDATE") {
                let dates = RRule.dates([lines[i]], "EXDATE", zone: allDay ? math.timeZone : zone)
                lines[i] = exdate(dates.map { time(moved(day($0, allDay)), like: $0) })
            }
        }
        // an all-day rule ends with a day, one with times at a time
        if allDay, !new.isAllDay {
            for i in lines.indices where lines[i].hasPrefix("RRULE:") {
                guard let u = RRule.parts(lines[i]).first(where: { $0.key == "UNTIL" })?.value, u.count == 8, let end = RRule.until(u) else { continue }
                lines[i] = lines[i].replacingOccurrences(of: "UNTIL=" + u, with: "UNTIL=" + RRule.stamp(time(end, like: nil)))
            }
        }
        // the end of the rule goes along when a new time would put one event more, or one less, before it
        if !allDay, later != 0 || new.isAllDay {
            for i in lines.indices where lines[i].hasPrefix("RRULE:") {
                guard let u = RRule.parts(lines[i]).first(where: { $0.key == "UNTIL" })?.value, u.count > 8, let end = RRule.until(u) else { continue }
                let was = own.date(on: end, minutes: own.minutesSinceMidnight(first ?? place)), now = time(self.day(end, own), like: was)
                guard !own.isSameDay(was, now) || (was <= end) != (now <= end) else { continue }
                let by = own.daysBetween(was, now) * 1440 + own.minutesSinceMidnight(now) - own.minutesSinceMidnight(was)
                lines[i] = lines[i].replacingOccurrences(of: "UNTIL=" + u, with: "UNTIL=" + RRule.stamp(own.shift(end, days: 0, minutes: by)))
            }
        }
        if first == nil && sameDay { return (new.start, new.end, lines, []) }
        let s = time(start, like: first), extra = skip.map { time($0, like: nil) }
        // the length of the opened event can be its own, too
        var span = (new.start, new.end)
        if let first, let last, allDay == new.isAllDay, old.isAllDay == new.isAllDay, sameLength { span = (first, last) }
        let end = new.isAllDay ? math.addDays(s, math.daysBetween(span.0, span.1))
            : own.shift(s, days: own.daysBetween(span.0, span.1), minutes: own.minutesSinceMidnight(span.1) - own.minutesSinceMidnight(span.0))     // 22:00 to 6:00 is that in every night
        return (s, end, lines, extra)
    }
    /// The edit kept the length, in hours or by the wall clock: the two differ in a night when the clocks change.
    private var sameLength: Bool {
        func clock(_ e: CalendarEvent) -> Int { math.daysBetween(e.start, e.end) * 1440 + math.minutesSinceMidnight(e.end) - math.minutesSinceMidnight(e.start) }
        return clock(old) == clock(new) || !new.isAllDay && old.end.timeIntervalSince(old.start) == new.end.timeIntervalSince(new.start)
    }
    private func day(_ d: Date, _ m: CalendarMath) -> Date { Civil.math.keepingDay(d, from: m) }

    /// The line that leaves these events out of the series.
    public func exdate(_ dates: [Date]) -> String {
        new.isAllDay ? "EXDATE;VALUE=DATE:" + dates.map { RFC3339.dayString($0, zone: math.timeZone).replacingOccurrences(of: "-", with: "") }.joined(separator: ",")
            : "EXDATE:" + dates.map(RRule.stamp).joined(separator: ",")
    }

    /// How many places of the rule lie before `place`, from `first` on (a COUNT is that much less for the series that goes on).
    public func count(first: Date, allDay: Bool, zone: TimeZone, rule: String) -> Int {
        let own = allDay ? math : CalendarMath(timeZone: zone), from = Civil.math.keepingDay(first, from: own)
        return RulePattern(rule, first: from)?.count(before: Civil.math.keepingDay(place, from: own)) ?? 0
    }
}

/// Days without a time zone, as midnights in UTC. The week starts on Monday, as in a rule that does not say it.
private enum Civil {
    static let math = CalendarMath(timeZone: TimeZone(identifier: "UTC")!)
}

/// The days of one RRULE line. All dates are `Civil`.
private struct RulePattern {
    /// A day of the period: a weekday of the week, a day of the month (`n`), or the n-th weekday of the month. Negative: from the end.
    struct Slot: Equatable { var n = 0; var weekday: Int? }
    /// How the line names its days.
    enum Style { case none, weekdays, monthDays, position }

    var parts: [(key: String, value: String)]
    let frequency: Recurrence.Frequency, first: Date
    var slots: [Slot], style = Style.none
    var math = Civil.math

    subscript(_ key: String) -> String? { parts.first { $0.key == key }?.value }
    private var interval: Int { max(1, self["INTERVAL"].flatMap(Int.init) ?? 1) }

    init?(_ line: String, first: Date) {
        parts = RRule.parts(line)
        guard let f = parts.first(where: { $0.key == "FREQ" }).flatMap({ Recurrence.Frequency(rawValue: $0.value.lowercased()) }) else { return nil }
        frequency = f; self.first = first; slots = []
        let by = Set(parts.map(\.key)).subtracting(["FREQ", "INTERVAL", "COUNT", "UNTIL", "WKST"])
        if let w = self["WKST"].flatMap({ RRule.days.firstIndex(of: $0) }) { math.calendar.firstWeekday = w + 1 }
        let weekdays = (self["BYDAY"] ?? "").split(separator: ",").compactMap { d in
            RRule.days.firstIndex(of: String(d.suffix(2))).map { Slot(n: Int(d.dropLast(2)) ?? 0, weekday: $0 + 1) }
        }
        switch f {
        case .daily:
            guard by.isEmpty else { return nil }
        case .weekly:
            guard by.isSubset(of: ["BYDAY"]) else { return nil }
            slots = weekdays; style = by.isEmpty ? .none : .weekdays
            if by.isEmpty { slots = [Slot(weekday: math.calendar.component(.weekday, from: first))] }
        case .monthly, .yearly:
            switch by.subtracting(f == .yearly ? ["BYMONTH"] : []) {
            case []: slots = [Slot(n: math.day(first))]
            case ["BYMONTHDAY"]: slots = self["BYMONTHDAY"]!.split(separator: ",").compactMap { Int($0) }.map { Slot(n: $0) }; style = .monthDays
            case ["BYDAY"]: slots = weekdays; style = .weekdays
            case ["BYDAY", "BYSETPOS"]:
                guard weekdays.count == 1, weekdays[0].n == 0, let n = self["BYSETPOS"].flatMap(Int.init) else { return nil }
                slots = [Slot(n: n, weekday: weekdays[0].weekday)]; style = .position
            default: return nil
            }
            // "every Tuesday of the month", or a day that every month of the year has
            guard !slots.isEmpty, slots.allSatisfy({ $0.n != 0 }), f == .monthly || style == .none || by.contains("BYMONTH"),
                  self["BYMONTH"].map({ Int($0) != nil }) ?? true else { return nil }
        }
    }

    /// The slot's day in the period `k` periods after the first event's; nil when that month has no such day.
    private func date(_ s: Slot, _ k: Int) -> Date? {
        switch frequency {
        case .daily: return math.addDays(first, k * interval)
        case .weekly:
            let week = math.addDays(math.startOfWeek(first), 7 * k * interval)
            return math.addDays(week, (s.weekday! - math.calendar.firstWeekday + 7) % 7)
        case .monthly, .yearly: return day(s, in: month(k))
        }
    }
    private func month(_ k: Int) -> Date {
        guard frequency == .yearly else { return math.addMonths(math.startOfMonth(first), k * interval) }
        return math.date(year: math.year(first) + k * interval, month: self["BYMONTH"].flatMap(Int.init) ?? math.month(first), day: 1)
    }
    private func length(_ month: Date) -> Int { math.daysBetween(month, math.addMonths(month, 1)) }
    private func day(_ s: Slot, in month: Date) -> Date? {
        let all = length(month)
        var d = s.n > 0 ? s.n : all + s.n + 1
        if let w = s.weekday {
            let one = (w - math.calendar.component(.weekday, from: month) + 7) % 7 + 1      // the first such weekday
            let last = one + (all - one) / 7 * 7
            d = s.n > 0 ? one + 7 * (s.n - 1) : last + 7 * (s.n + 1)
        }
        return (1...all).contains(d) ? math.addDays(month, d - 1) : nil
    }
    /// The slot that `d` is in, counted from the same end as `s`. A fifth weekday is the last one: not every month has five.
    private func slot(of d: Date, like s: Slot) -> Slot {
        let n = math.day(d), back = length(math.startOfMonth(d)) - n
        guard s.weekday != nil else { return Slot(n: s.n > 0 ? n : -back - 1) }
        let w = math.calendar.component(.weekday, from: d), ahead = (n - 1) / 7 + 1, behind = -(back / 7) - 1
        return Slot(n: s.n > 0 ? (ahead == 5 ? -1 : ahead) : (behind == -5 ? 1 : behind), weekday: w)
    }

    /// The slot's first day in the series.
    private func start(_ s: Slot) -> Int? { (0..<60).first { k in date(s, k).map { $0 >= first } ?? false } }

    func count(before end: Date) -> Int {
        let all = frequency == .daily ? [Slot()] : slots
        return (0..<10_000).prefix { period($0) < end }.reduce(0) { n, k in n + all.compactMap { date($0, k) }.filter { $0 >= first && $0 < end }.count }
    }
    /// The first day of a period.
    private func period(_ k: Int) -> Date {
        switch frequency {
        case .daily: math.addDays(first, k * interval)
        case .weekly: math.addDays(math.startOfWeek(first), 7 * k * interval)
        case .monthly, .yearly: month(k)
        }
    }

    /// The line after the occurrence at `from` went to `to`, and the series' first day then. Nil: no rule says that. `minutes`: when
    /// its events start, nil for all-day ones.
    func moved(from: Date, to: Date, zone: TimeZone, minutes: Int?) -> (line: String, first: Date, skip: [Date], moved: (Date) -> Date)? {
        var from = from, out = self
        let weekday = { (d: Date) in math.calendar.component(.weekday, from: d) }
        // the calendar's first event may be off its rule: then the nearest day of the rule moved, when the rule has only one
        if frequency == .weekly, slots.count == 1 { from = math.addDays(from, (slots[0].weekday! - weekday(from) + 10) % 7 - 3) }
        let days = math.daysBetween(from, to)
        if frequency == .daily {
            out.moveEnd(days: days, zone: zone)
            return (out.line, math.addDays(first, days), [], { math.addDays($0, days) })
        }
        let weekly = frequency == .weekly
        let months = (math.year(to) - math.year(from)) * 12 + math.month(to) - math.month(from)
        guard let i = slots.firstIndex(where: { s in weekly ? s.weekday == weekday(from) : day(s, in: math.startOfMonth(from)) == from })
                ?? (slots.count == 1 ? 0 : nil), let k = start(slots[i]), let was = date(slots[i], k) else { return nil }
        let target = weekly ? Slot(weekday: weekday(to)) : slot(of: to, like: slots[i])
        let kept = slots.indices.filter { $0 != i }.map { slots[$0] }
        if !kept.isEmpty {
            // The other days keep their weeks or months, and two events cannot be on one day: no rule says that. With every second week
            // the moved day cannot go to a week without the event either.
            if kept.contains(target) || (weekly ? abs(days) >= 7 || interval > 1 && math.startOfWeek(from) != math.startOfWeek(to) : months != 0) { return nil }
        }
        /// Where an event of the old rule is now.
        let place = { [self] (d: Date) -> Date in
            if weekly { return weekday(d) == slots[i].weekday ? math.addDays(d, days) : d }
            let m = math.startOfMonth(d)
            return day(slots[i], in: m) == d ? day(target, in: math.addMonths(m, months)) ?? d : d
        }
        guard let begins = weekly ? place(was) : (k..<k + 60).lazy.compactMap({ day(target, in: math.addMonths(month($0), months)) }).first else { return nil }
        out.slots[i] = target
        out.write(month: math.month(to))
        var extra: [Date] = []
        if weekly && kept.isEmpty { out.moveEnd(days: days, zone: zone) } else { extra = out.moveEnd(of: self, place: place, zone: zone, minutes: minutes) }
        let begin = min(begins, kept.compactMap { s in start(s).flatMap { date(s, $0) } }.min() ?? begins)
        guard !kept.isEmpty, let new = RulePattern(out.line, first: begin) else { return (out.line, begin, [], place) }
        // what the new rule makes in the first periods and the series never had
        let events = (0..<4).flatMap { k in slots.compactMap { date($0, k) } }.filter { $0 >= first }.map(place)
        let skip = (0..<4).flatMap { k in new.slots.compactMap { new.date($0, k) } }.filter { $0 >= begin && $0 < period(2) && !events.contains($0) && !extra.contains($0) } + extra
        if let n = self["COUNT"].flatMap(Int.init) { out.set("COUNT", "\(n + skip.count)") }      // a skipped event counts too
        return (out.line, begin, skip, place)
    }

    // MARK: The line

    var line: String { "RRULE:" + parts.map { "\($0.key)=\($0.value)" }.joined(separator: ";") }

    private mutating func set(_ key: String, _ value: String) { if let i = parts.firstIndex(where: { $0.key == key }) { parts[i].value = value } }

    private mutating func write(month: Int) {
        let sorted = slots.sorted { a, b in (a.weekday.map { ($0 + 5) % 7 } ?? a.n) < (b.weekday.map { ($0 + 5) % 7 } ?? b.n) }
        let name = { (s: Slot) in RRule.days[(s.weekday ?? 1) - 1] }
        switch style {
        case .none: break
        case .weekdays: set("BYDAY", sorted.map { ($0.n == 0 ? "" : "\($0.n)") + name($0) }.joined(separator: ","))
        case .monthDays: set("BYMONTHDAY", sorted.map { "\($0.n)" }.joined(separator: ","))
        case .position: set("BYDAY", name(slots[0])); set("BYSETPOS", "\(slots[0].n)")
        }
        set("BYMONTH", "\(month)")
    }

    /// The end of the rule and the day it is on in the series' time zone.
    private func until(_ zone: TimeZone) -> (date: Date, day: Date)? {
        guard let u = self["UNTIL"], let d = RRule.until(u) else { return nil }
        return (d, u.count > 8 ? math.keepingDay(d, from: CalendarMath(timeZone: zone)) : d)
    }

    /// The end goes with the last event.
    private mutating func moveEnd(days: Int, zone: TimeZone) {
        guard let end = until(zone), let u = self["UNTIL"] else { return }
        let to = CalendarMath(timeZone: u.count > 8 ? zone : TimeZone(identifier: "UTC")!).addDays(end.date, days)
        set("UNTIL", u.count > 8 ? RRule.stamp(to) : String(RRule.stamp(to).prefix(8)))
    }
    /// The end goes to the last event of the rule `old`, where `place` puts it now. Stays when that changes no event. Returns the
    /// events before the new end that the series did not have.
    private mutating func moveEnd(of old: RulePattern, place: (Date) -> Date, zone: TimeZone, minutes: Int?) -> [Date] {
        guard let end = until(zone), let u = self["UNTIL"] else { return [] }
        // a series that was cut ends on the day of the next event, a second before it
        let cut = u.count > 8 && minutes.map { CalendarMath(timeZone: zone).date(on: end.date, minutes: $0) > end.date } ?? false
        let last = cut ? math.addDays(end.day, -1) : end.day
        guard let k = (0..<10_000).prefix(while: { old.period($0) <= last }).last else { return [] }
        let days = (max(0, k - 8)...k + 8).flatMap { k in old.slots.compactMap { old.date($0, k) } }.filter { $0 >= old.first }
        let next = days.filter { $0 > last }.map(place)
        guard let to = days.filter({ $0 <= last }).map(place).max(), to > last || next.contains(where: { $0 <= last }) else { return [] }
        moveEnd(days: math.daysBetween(last, to), zone: zone)
        return next.filter { $0 < to }
    }
}

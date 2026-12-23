import EventKit
import HorionKit

/// Repeat rules of macOS calendars, read and written.
extension EventKitStore {
    nonisolated static func convert(_ r: EKRecurrenceRule) -> Recurrence {
        let f: Recurrence.Frequency
        switch r.frequency { case .daily: f = .daily; case .weekly: f = .weekly; case .monthly: f = .monthly; case .yearly: f = .yearly; @unknown default: f = .weekly }
        var x = Recurrence(frequency: f, interval: r.interval, weekdays: (r.daysOfTheWeek ?? []).map { $0.dayOfTheWeek.rawValue }, until: r.recurrenceEnd?.endDate)
        // what the fields cannot hold (a count, "first Monday", days of the month ...): kept as text, so the rule is read-only
        var parts: [String] = []
        if let n = r.recurrenceEnd?.occurrenceCount, n > 0 { parts.append("COUNT=\(n)") }
        for (k, v) in [("BYMONTHDAY", r.daysOfTheMonth), ("BYMONTH", r.monthsOfTheYear), ("BYWEEKNO", r.weeksOfTheYear),
                       ("BYYEARDAY", r.daysOfTheYear), ("BYSETPOS", r.setPositions)] {
            if let v, !v.isEmpty { parts.append(k + "=" + v.map { "\($0)" }.joined(separator: ",")) }
        }
        if let d = r.daysOfTheWeek, d.contains(where: { $0.weekNumber != 0 }) || (!d.isEmpty && (f != .weekly || !parts.isEmpty)) {
            let names = ["SU", "MO", "TU", "WE", "TH", "FR", "SA"]
            parts.append("BYDAY=" + d.map { ($0.weekNumber == 0 ? "" : "\($0.weekNumber)") + names[$0.dayOfTheWeek.rawValue - 1] }.joined(separator: ","))
        }
        if !parts.isEmpty, r.interval > 1 { parts.append("INTERVAL=\(r.interval)") }
        if !parts.isEmpty, let u = x.until { parts.append("UNTIL=" + RRule.stamp(u)) }
        if !parts.isEmpty { x.original = ["RRULE:" + (["FREQ=" + f.rawValue.uppercased()] + parts).joined(separator: ";")] }
        return x
    }

    /// Back to EventKit (the Repeat menu): weekly rules name their days, an end is a date.
    nonisolated static func rule(_ r: Recurrence) -> EKRecurrenceRule {
        let f: EKRecurrenceFrequency = switch r.frequency { case .daily: .daily; case .weekly: .weekly; case .monthly: .monthly; case .yearly: .yearly }
        let days = r.frequency == .weekly ? r.weekdays.compactMap { EKWeekday(rawValue: $0).map { EKRecurrenceDayOfWeek($0) } } : []
        return EKRecurrenceRule(recurrenceWith: f, interval: r.interval, daysOfTheWeek: days.isEmpty ? nil : days, daysOfTheMonth: nil,
                                monthsOfTheYear: nil, weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: nil,
                                end: r.until.map { EKRecurrenceEnd(end: $0) })
    }

    /// A rule from its line, also one that the fields of `Recurrence` cannot hold.
    nonisolated static func rule(line: String) -> EKRecurrenceRule {
        guard let r = RRule.parse(line) else { return rule(Recurrence(frequency: .weekly)) }
        let kv = Dictionary(RRule.parts(line).map { ($0.key, $0.value) }, uniquingKeysWith: { $1 }), simple = rule(r)
        func numbers(_ key: String) -> [NSNumber]? { kv[key]?.split(separator: ",").compactMap { Int($0).map { NSNumber(value: $0) } } }
        let days = kv["BYDAY"]?.split(separator: ",").compactMap { d in
            RRule.days.firstIndex(of: String(d.suffix(2))).flatMap { EKWeekday(rawValue: $0 + 1) }.map { EKRecurrenceDayOfWeek($0, weekNumber: Int(d.dropLast(2)) ?? 0) }
        }
        return EKRecurrenceRule(recurrenceWith: simple.frequency, interval: r.interval, daysOfTheWeek: days, daysOfTheMonth: numbers("BYMONTHDAY"), monthsOfTheYear: numbers("BYMONTH"),
                                weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: numbers("BYSETPOS"),
                                end: kv["COUNT"].flatMap(Int.init).map { EKRecurrenceEnd(occurrenceCount: $0) } ?? simple.recurrenceEnd)
    }
}

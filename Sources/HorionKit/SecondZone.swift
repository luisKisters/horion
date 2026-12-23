import Foundation

/// The second time zone beside the hours.
public struct SecondZone: Hashable, Sendable {
    public let zone: TimeZone
    public init?(_ id: String?) {
        guard let id, let z = TimeZone(identifier: id) else { return nil }
        zone = z
    }

    /// The minute of its day when the clock of `math` shows `minutes` on `day`. Asked for each time: on the day of a clock change the
    /// difference is another one after the change.
    public func minutes(on day: Date, at minutes: Int, math: CalendarMath) -> Int {
        self.minutes(at: math.date(on: day, minutes: minutes))
    }
    public func minutes(at d: Date) -> Int { CalendarMath(timeZone: zone).minutesSinceMidnight(d) }

    /// "CET", "EST", "JST" or, for a zone without a known short name, "GMT+8".
    public static func shortName(_ zone: TimeZone, at d: Date) -> String {
        let style: NSTimeZone.NameStyle = zone.isDaylightSavingTime(for: d) ? .shortDaylightSaving : .shortStandard
        // each region's English knows the names of its own zones
        let names = ["en_US", "en_GB", "en_AU", "en_IN"].lazy.compactMap { zone.localizedName(for: style, locale: Locale(identifier: $0)) }
        return names.first { !$0.hasPrefix("GMT+") && !$0.hasPrefix("GMT-") } ?? zone.localizedName(for: style, locale: Locale(identifier: "en_US")) ?? ""
    }
}

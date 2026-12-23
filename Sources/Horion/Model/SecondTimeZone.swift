import Foundation
import HorionKit

/// A second time zone beside the hours of the week and day view (HORION-97): off until one is chosen, in Settings or in the command menu.
extension AppModel {
    var secondZone: SecondZone? { SecondZone(settings.secondTimeZone) }

    /// The room the second hours take, left of the first.
    var secondGutterWidth: CGFloat { secondZone == nil ? 0 : use24h ? 44 : 60 }
    var gutterWidth: CGFloat { Theme.gutterWidth + secondGutterWidth }

    /// The day whose hours the gutter shows: today, else the first on screen. It matters in a week with a clock change.
    var gutterDay: Date { isCurrentPeriodToday ? math.startOfDay(now) : visibleDays.first ?? math.startOfDay(now) }

    /// The command menu's zones. Without a word: Off and the chosen one when there is one, and some large cities.
    func zoneRows(_ q: String) -> [PaletteRow] {
        let day = math.startOfDay(now), on = settings.secondTimeZone
        let cities = ["America/Los_Angeles", "America/New_York", "UTC", "Europe/London", "Europe/Berlin", "Asia/Dubai", "Asia/Kolkata", "Asia/Singapore", "Asia/Tokyo", "Australia/Sydney"]
        let list = q.isEmpty ? ([on].compactMap { $0 } + cities.filter { $0 != on }).compactMap { TimeZoneList.entry($0, at: day) }
            : Array(TimeZoneList.filter(ZoneListCache.list(at: day) + [TimeZoneList.entry("UTC", at: day)].compactMap { $0 }, q).prefix(20))
        let off = PaletteRow(kind: .zone(nil), title: "Off", section: "Second time zone", icon: .x)
        return (on != nil && "off".hasPrefix(q.lowercased()) ? [off] : []) + list.map {
            PaletteRow(kind: .zone($0.id), title: $0.city, section: "Second time zone", icon: .clock, sub: "\($0.offset)  \($0.name)", shown: $0.id == on)
        }
    }
}

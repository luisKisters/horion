import Foundation
import HorionKit

struct PaletteKey: Hashable { var cal: String; var fill: String?; var dark: Bool; var owner: String? }

/// The colours an event is drawn in.
extension AppModel {
    func hexColor(of event: CalendarEvent) -> String { event.colorHex ?? calendarColorHex(of: event) }

    func calendarInfo(_ id: String) -> CalendarInfo? { store.calendar(id) }

    func calendarColorHex(of event: CalendarEvent) -> String {
        calendarInfo(event.calendarID)?.colorHex ?? teammateColor(event.ownerEmail)
    }

    static let teammatePalette = ["#C58AF9", "#5EC0C9", "#F28B82", "#8AB4F8", "#F6AE4C", "#7BD88F", "#E78FD0", "#A3B1C2", "#D9B26F", "#87C7A2", "#C9A0DC"]
    func teammateColor(_ email: String?) -> String {
        guard let email, let i = store.teammates.firstIndex(where: { $0.email == email }) else { return "#8A8A8A" }
        return Self.teammatePalette[i % Self.teammatePalette.count]
    }

    /// Palette lookups are cached per (calendar, override colors, appearance): the grid asks for hundreds per frame.
    func style(for e: CalendarEvent, dark: Bool, now: Date, selected: Bool, overlapping: Bool) -> EventStyle {
        let key = PaletteKey(cal: e.calendarID, fill: e.colorHex, dark: dark, owner: e.ownerEmail)
        let pal = palettes[key] ?? {
            let new = Palettes.palette(barHex: calendarColorHex(of: e), fillHex: e.colorHex, dark: dark)
            palettes[key] = new
            return new
        }()
        // A short item (15 min or less) is past once it has started (mockup `isPast`).
        let short = !e.isAllDay && e.end.timeIntervalSince(e.start) <= Double(OverlapV5.shortLimit) * 60
        var s = EventStyle(palette: pal, past: short ? e.start < now : e.end <= now, selected: selected, overlapping: overlapping)
        s.reply = EventReply(e)
        s.isShort = short
        s.unsent = !edits.unsent.isEmpty && edits.unsent[e.id] != nil
        return s
    }
}

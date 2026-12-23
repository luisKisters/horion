import Foundation
import HorionKit

/// A day and time in the title of a new event (HORION-2): `TitleReading` reads them, the panel offers them in one line, and the event
/// changes only when the line is taken (`KeyState.offer`).
extension AppModel {
    /// What the title of the new event offers while it is being typed (HORION-2). The event itself changes only when it is taken.
    var titleOffer: TitleReading? {
        guard isDraftOpen, panelMenus.stop == .title, let title = draft?.title, let r = TitleReading.read(title, now: now, math: math) else { return nil }
        return r.when == panelState.droppedOffer ? nil : r
    }

    /// The new event as the offer would make it.
    func offered(_ r: TitleReading, _ e: CalendarEvent) -> CalendarEvent { r.applied(to: e, length: settings.defaultDurationMinutes, math: math) }

    /// Return, or a click on the line: the event moves there, the words leave the title, and the title keeps the keyboard.
    func takeTitleOffer() {
        guard let r = titleOffer else { return }
        updateSelected { e in let old = e; e = offered(r, old); followDefaults(from: old, to: &e) }
        guard let e = draft else { return }
        followDraft(to: e.start)
        if viewMode != .month { keepVisible(e) }        // and to the hour
    }
}

extension PanelText {
    /// "Tue 5 Nov, 13:00–14:00", "Tue 5 Nov, all day", "Mon 5 Oct, 09:00–10:00, every week"
    static func offer(_ e: CalendarEvent, repeats: Bool, _ fmt: Fmt) -> String {
        let days = fmt.math.daysBetween(e.start, e.end)
        let day = e.isAllDay && days > 1 ? "\(day(e.start, fmt)) \u{2013} \(day(fmt.math.addDays(e.start, days - 1), fmt))" : day(e.start, fmt)
        let rule = repeats ? e.recurrence.map { $0.frequency == .daily ? ", every day" : ", every week" } ?? "" : ""
        return "\(day), \(e.isAllDay ? "all day" : fmt.timeRange(e.start, e.end))\(rule)"
    }
}

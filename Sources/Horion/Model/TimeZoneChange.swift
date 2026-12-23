import Foundation
import HorionKit

/// The Mac moved to another time zone: Horion follows without a restart (HORION-77).
extension AppModel {
    /// The calendar maths of this Mac (the demo: its own), with the first day of the week from Settings when one is chosen.
    static func math(_ s: AppSettings, demo: Bool) -> CalendarMath {
        var m = demo ? DemoDataV4.math : CalendarMath.system
        if let d = s.firstWeekday { m.calendar.firstWeekday = d }
        return m
    }

    func timeZoneChanged() {
        NSTimeZone.resetSystemTimeZone()      // Foundation keeps the old one otherwise
        localeChanged()
    }

    /// The model's own dates that mean a day, not a moment, and the all-day events it holds: the same day in the new zone.
    func keepDays(from old: CalendarMath, in m: CalendarMath) {
        func same(_ e: CalendarEvent) -> CalendarEvent { m.keepingDay(e, from: old) }
        anchor = m.keepingDay(anchor, from: old)
        if let p = chromeState.searchReturn { chromeState.searchReturn?.anchor = m.keepingDay(p.anchor, from: old) }      // Esc in the search goes back there
        miniMonth = m.keepingDay(miniMonth, from: old)
        if let c = gridCursor { gridCursor?.day = m.keepingDay(c.day, from: old) }
        panelMenus.pickDay = panelMenus.pickDay.map { m.keepingDay($0, from: old) }
        panelMenus.pickMonth = panelMenus.pickMonth.map { m.keepingDay($0, from: old) }
        services.google.zone = m.timeZone
        draft = draft.map(same)
        panelState.unsent = panelState.unsent.mapValues { $0.keepingDay(m, from: old) }
        if let r = recurringEdit { recurringEdit?.base = same(r.base); recurringEdit?.edited = same(r.edited); recurringEdit?.old = r.old.map(same) }
        if let c = panelState.copied { panelState.copied?.event = same(c.event) }
        undoStack.map(same)
    }
}

extension UnsentEdit {
    func keepingDay(_ m: CalendarMath, from old: CalendarMath) -> UnsentEdit { UnsentEdit(base: m.keepingDay(base, from: old), edited: m.keepingDay(edited, from: old)) }
}

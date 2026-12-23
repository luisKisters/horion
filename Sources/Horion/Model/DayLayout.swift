import Foundation
import HorionKit

/// One day of the grid, laid out (`AppModel.dayLayout`).
struct DayLayout: Equatable {
    let day: Date
    /// In paint order; `dayIndex` is 0.
    let timed: [PlacedEvent]
    let allDay: [CalendarEvent]
    let generation: Int
    static func == (a: DayLayout, b: DayLayout) -> Bool { a.day == b.day && a.generation == b.generation }
}

/// The days laid out so far, with what each was made from.
@MainActor
final class DayLayouts {
    fileprivate var days: [Date: (events: [CalendarEvent], width: Double, layout: DayLayout)] = [:]
    fileprivate var count = 0
}

extension AppModel {
    /// The events a view draws in `range`, by start: no hidden calendars, no declined events unless Settings shows them, and held
    /// edits as the editor holds them. The draft is not in it.
    func shownEvents(in range: DateInterval) -> [CalendarEvent] {
        var list = index.events(in: range)
        let held = panelState.unsent.values.map(\.edited) + [recurringEdit?.edited, pendingEdit?.event].compactMap { $0 }
        for e in held {
            if let i = list.firstIndex(where: { $0.id == e.id }) { list[i] = e } else if index.event(id: e.id) != nil { list.append(e) }
        }
        if !held.isEmpty { list.sort { $0.start != $1.start ? $0.start < $1.start : $0.id < $1.id } }
        let showDeclined = settings.showDeclined
        return list.filter { $0.touches(range) && !hiddenCalendars.contains($0.calendarID) && (showDeclined || $0.status != .declined) }
    }

    /// One day laid out for the column width on screen. The same `generation` means the same content, so a day's view can compare
    /// it instead of the events. The draft is not in it.
    func dayLayout(_ day: Date) -> DayLayout {
        let d = math.startOfDay(day), width = gridGeometry.blockWidth
        let events = shownEvents(in: DateInterval(start: d, end: math.addDays(d, 1)))
        if let c = dayLayouts.days[d], c.width == width, c.events == events { return c.layout }
        let r = RangeLayoutBuilder.build(events: events, days: [d], math: math, columnWidth: width)
        dayLayouts.count += 1
        let l = DayLayout(day: d, timed: r.timed.first ?? [], allDay: events.filter { r.allDayEvents[$0.id] != nil }, generation: dayLayouts.count)
        if dayLayouts.days.count > 200 { dayLayouts.days = [:] }
        dayLayouts.days[d] = (events, width, l)
        return l
    }
}

import AppKit
import HorionKit

/// Month view: what is under the pointer, and dragging an event to another day. A drag uses the week's `press` and `dragPreview`, so
/// Esc, undo, ⌥ to copy and the questions about repeating events and guests are the same ones (`gridMouseUp`).
extension AppModel {
    /// The first day of the week under `p` (points from the top left of the month), the point inside its row, and the day.
    func monthPlace(at p: CGPoint) -> (week: Date, point: CGPoint, day: Date) {
        let f = gridState.monthFrame, size = MonthLayout.rowSize(in: f.size)
        let p = CGPoint(x: min(f.width - 1, max(0, p.x)), y: min(f.height - 1, max(0, p.y)))
        let row = stripColumn(atX: p.y, width: size.height), week = stripStart(row)
        return (week, CGPoint(x: p.x, y: p.y - (Double(row) - gridScroll.x) * size.height), math.addDays(week, MonthLayout.column(atX: p.x, width: size.width)))
    }

    func monthItem(at p: CGPoint) -> MonthItem? {
        let at = monthPlace(at: p)
        return monthLayout(at.week, size: MonthLayout.rowSize(in: gridState.monthFrame.size)).item(at: at.point)
    }

    /// False: there is no event at `p`.
    func monthDragBegan(_ p: CGPoint) -> Bool {
        let day = monthPlace(at: p).day
        guard overlay == nil, let e = monthItem(at: p)?.event else { return false }
        guard e.id != draftEventID, isWritable(e) else { return true }
        gridState.dayList = nil
        if selectedEventID != e.id { select(eventID: e.id) }
        // Another event with guests was left unsaved: it asks first.
        guard overlay == nil else { return true }
        opened = e
        press = GridPress(hit: .event(id: e.id, day: day, startMinute: 0, endMinute: 0, edge: nil), origin: p, grabMinutes: 0, dragging: true, clickCount: 1)
        return true
    }

    func monthDragged(_ p: CGPoint, option: Bool? = nil) {
        let option = option ?? NSEvent.optionHeld
        guard let pr = press, case .event(let id, let from, _, _, _) = pr.hit, let e = event(id: id) else { return }
        gridState.pointer.dragPoint = p
        // Held at the top or bottom edge, once it was moved towards it: the weeks go by.
        let pointer = gridState.pointer, zone = 24.0, bottom = gridState.monthFrame.height - zone
        pointer.edge = p.y < min(zone, pr.origin.y - 8) ? -1 : p.y > max(bottom, pr.origin.y + 8) ? 1 : 0
        if pointer.edge != 0 && !pointer.edgeClock { pointer.edgeClock = true; after(0.35) { [weak self] in self?.edgeTick() } }
        let preview = DragPreview(kind: .move, eventID: id, day: monthPlace(at: p).day, startMinute: 0, endMinute: 0, copies: option, allDay: e.isAllDay, grabbed: from)
        if dragPreview != preview { dragPreview = preview }
        (option ? NSCursor.dragCopy : .arrow).set()
    }

    /// The dragged event as it would be saved: another day, the same time.
    var monthHeld: CalendarEvent? {
        guard viewMode == .month, let p = dragPreview, let from = p.grabbed, var e = p.eventID.flatMap({ event(id: $0) }) else { return nil }
        if e.isAllDay { e = dropped(e, p) } else {
            let length = e.end.timeIntervalSince(e.start)
            e.start = math.shift(e.start, days: math.daysBetween(from, p.day), minutes: 0)
            e.end = e.start.addingTimeInterval(length)
        }
        if p.copies { e.id = StripAllDay.copyID }
        return e
    }
}

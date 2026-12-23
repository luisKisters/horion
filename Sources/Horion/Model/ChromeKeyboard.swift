import Foundation
import HorionKit

extension CalendarStore {
    /// Only a store that can read other people's calendars offers Meet with. EventKit only knows the events of your own
    /// calendars that someone attends, which would draw ghost copies of your own events instead of their availability.
    var canOverlayTeammates: Bool { isDemo }
}

// MARK: Keyboard selection (Tab, arrows, Return, Option-arrows)

extension AppModel {
    static let meetWithUnavailable = "Meet with needs a calendar account that shares availability"

    /// The events Tab and the arrows walk: what the grid shows from a week before the period to a week after it.
    private func walkableEvents(padDays: Int) -> [CalendarEvent] {
        let q = periodRange
        let range = DateInterval(start: math.addDays(q.start, -padDays), end: math.addDays(q.end, padDays))
        return store.events(in: range).filter {
            !hiddenCalendars.contains($0.calendarID) && (settings.showDeclined || $0.status != .declined) && $0.id != draftEventID
                && ($0.end > range.start && $0.start < range.end)
        }
    }

    /// The days of the period: the month in month view (not the neighbours' days it shows), otherwise the visible days.
    private var periodRange: DateInterval {
        if viewMode == .month { return DateInterval(start: math.startOfMonth(visibleStart), end: math.addMonths(math.startOfMonth(visibleStart), 1)) }
        return DateInterval(start: visibleStart, end: math.addDays(visibleDays.last ?? visibleStart, 1))
    }

    /// Tab / Shift-Tab: from the open event, else from the cursor, else from now (from the first day on screen when today is not).
    func selectByTab(_ direction: Int) {
        let from = visibleCursor.map { math.date(on: $0.day, minutes: $0.start) } ?? (chromeShowsToday ? now : periodRange.start)
        guard let e = KeyboardSelection.tab(from: selectedEventID, at: from, in: walkableEvents(padDays: 14), direction: direction, math: math) else { return }
        keyboardSelect(e)
    }

    /// Arrow keys with an event open: the neighbouring event, also in the next period.
    func walkSelection(dx: Int, dy: Int) {
        guard let e = selectedEvent, let n = KeyboardSelection.neighbour(of: e, in: walkableEvents(padDays: 7), dx: dx, dy: dy, math: math) else { return }
        keyboardSelect(n)
    }

    /// Option-arrows: move the selected event by a day or 15 minutes, with undo and the same toast as a drag.
    @discardableResult
    func nudgeSelected(dx: Int, dy: Int) -> Bool {
        guard let old = selectedEvent else { return false }
        guard isWritable(old) else { showToast("This calendar is read-only"); return true }
        guard let moved = KeyboardSelection.nudged(old, days: dx, minutes: dy * GridGeometry.snap, math: math) else { return true }
        flushPendingEdit()
        if isDraftOpen { updateSelected { $0.start = moved.start; $0.end = moved.end } }
        else if !holdUnsent(before: old, after: moved) { commitMove(moved, old: old) }
        panelMenus.pickTick += 1      // a time field that has the keyboard shows the new time
        if let e = selectedEvent { keepVisible(e) }
        return true
    }

    /// Return: the selected event's title takes the keyboard with its text selected.
    @discardableResult
    func editSelectedTitle() -> Bool {
        guard let e = selectedEvent else { return false }
        if isWritable(e) { requestTitleFocus() }
        return true
    }

    private func keyboardSelect(_ e: CalendarEvent) {
        select(eventID: e.id)
        keepVisible(e)
    }

    /// The grid follows the keyboard: the event's day, and only as much scrolling as it takes to show it.
    func keepVisible(_ e: CalendarEvent) {
        showDay(e.start)
        guard viewMode != .month, !e.isAllDay, let p = flatTimed.first(where: { $0.event.id == e.id }) else { return }
        showMinutes(p.startMinute, p.endMinute)
    }

    /// Brings a day into view.
    func showDay(_ d: Date) {
        let shown = viewMode == .month ? math.isSameMonth(d, visibleStart) : visibleDays.contains { math.isSameDay($0, d) }
        if !shown { go(to: d) }
    }

    private func showMinutes(_ from: Int, _ to: Int) {
        guard gridViewport.height > 0 else { return }
        let pph = gridHourHeight
        let top = GridGeometry.pad + Double(from) / 60 * pph - 6, bottom = GridGeometry.pad + Double(to) / 60 * pph + 6
        let y = Double(gridScrollY), h = Double(gridViewport.height)
        let target: Double
        if top < y { target = top } else if bottom > y + h { target = bottom - h } else { return }
        gridState.scrollTarget = max(0, target)
        gridState.scrollTick += 1
    }
}

// MARK: The grid cursor

extension AppModel {
    /// The cursor while its day is on screen; paging away and back does not lose it.
    var visibleCursor: GridCursor? {
        gridCursor.flatMap { c in visibleDays.contains { math.isSameDay($0, c.day) } ? c : nil }
    }

    /// The event Return opens: the one the slot starts in, else the first that starts in it. A grown cursor is a new event.
    var cursorEvent: CalendarEvent? {
        guard viewMode != .month, let c = visibleCursor, !c.isGrown, let d = visibleDays.firstIndex(where: { math.isSameDay($0, c.day) }),
              layout.timed.indices.contains(d) else { return nil }
        let on = layout.timed[d].filter { $0.startMinute < c.end && max($0.endMinute, $0.startMinute + 1) > c.start }
        return (on.filter { $0.startMinute <= c.start }.max { $0.startMinute < $1.startMinute } ?? on.min { $0.startMinute < $1.startMinute })?.event
    }

    /// A click on empty grid.
    func placeCursor(day: Date, minute: Int) { gridCursor = .at(day: math.startOfDay(day), minute: minute) }

    /// The first arrow or Return: at now, or at the first whole slot on screen when today is not.
    func showCursor() {
        let first = gridViewport.height > 0 ? Int(((Double(gridScrollY) - GridGeometry.pad) / gridHourHeight * 60 / 30).rounded(.up)) * 30 : 9 * 60
        moveTo(chromeShowsToday ? .at(day: math.startOfDay(now), minute: math.minutesSinceMidnight(now))
                                : .at(day: periodRange.start, minute: max(0, first)))
    }

    /// ←→ a day, ↑↓ half an hour (in month view a week).
    func moveCursor(dx: Int, dy: Int) {
        guard let c = visibleCursor else { return }
        moveTo(viewMode == .month ? c.moved(dx: dx + 7 * dy, dy: 0, math: math) : c.moved(dx: dx, dy: dy, math: math))
    }

    func growCursor(_ d: Int) {
        guard let c = visibleCursor, viewMode != .month else { return }
        moveTo(c.grown(d))
    }

    private func moveTo(_ c: GridCursor) {
        gridCursor = c
        showDay(c.day)
        if viewMode != .month { showMinutes(c.isGrown ? c.end - GridCursor.slot : c.start, c.end) }
    }

    /// Return on an empty slot: a new event there, as long as the cursor when it was grown. In month view an all-day one, as a double-click.
    func createAtCursor() {
        guard let c = visibleCursor else { return }
        if viewMode == .month { createAllDay(on: c.day); return }
        let end = c.isGrown ? c.end : min(1440, c.start + settings.defaultDurationMinutes)
        createEvent(start: math.date(on: c.day, minutes: c.start), end: math.date(on: c.day, minutes: end))
    }
}

import Foundation
import HorionKit

/// One day of the grid, laid out on its own. `generation` stays the same while nothing in the day changed.
struct DayLayout: Equatable {
    var day: Date
    var timed: [PlacedEvent] = []
    var allDay: [CalendarEvent] = []
    var mates: [PlacedEvent] = []
    var generation = 0
    static func == (a: DayLayout, b: DayLayout) -> Bool { a.day == b.day && a.generation == b.generation }
}

/// The days laid out so far. A reload lays a day out again when it is next asked for, and keeps its generation when it comes out the same.
@MainActor
final class GridDayCache {
    private var days: [Date: DayLayout] = [:]
    private var before: [Date: DayLayout] = [:]
    private var key = -1
    private var generation = 0

    func day(_ d: Date, key k: Int, build: () -> DayLayout) -> DayLayout {
        if k != key { key = k; before.merge(days) { _, new in new }; days.removeAll(keepingCapacity: true) }
        if let hit = days[d] { return hit }
        var l = build()
        if let old = before.removeValue(forKey: d), old.timed == l.timed, old.allDay == l.allDay, old.mates == l.mates {
            l.generation = old.generation
        } else {
            generation += 1; l.generation = generation
        }
        if days.count > 200 { days.removeAll() }
        if before.count > 200 { before.removeAll() }
        days[d] = l
        return l
    }
}

/// The all-day events around the view, by column of the strip.
struct StripAllDay {
    /// The copy that ⌥ drags along beside its event.
    static let copyID = "copy"
    var first = 0
    var layout: AllDayLayout = .empty
    var events: [String: CalendarEvent] = [:]
}

extension AppModel {
    /// Columns drawn on each side of the view, ready before they are needed. Wide columns need fewer: each is a picture in memory.
    var stripMargin: Int { min(4, (dayCount + 1) / 2) }

    /// The columns that have a view.
    var stripColumns: Range<Int> { (gridScroll.lead - stripMargin)..<(gridScroll.lead + dayCount + stripMargin) }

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

    func teammateEvents(in range: DateInterval) -> [CalendarEvent] {
        shownTeammates.flatMap { t in store.teammateEvents(t.email, in: range).map { var e = $0; e.ownerEmail = t.email; return e } }
    }

    /// The day with everything on it, the draft too.
    func dayLayout(_ day: Date) -> DayLayout {
        let day = math.startOfDay(day)
        return gridDays.day(day, key: dayGeneration) {
            let range = DateInterval(start: day, end: math.addDays(day, 1))
            var shown = shownEvents(in: range)
            if let d = draft { shown.append(d) }
            let l = RangeLayoutBuilder.build(events: shown, days: [day], math: math, columnWidth: gridGeometry.blockWidth)
            var out = DayLayout(day: day, timed: l.timed[0], allDay: shown.filter { l.allDayEvents[$0.id] != nil })
            let mates = teammateEvents(in: range)
            if !mates.isEmpty { out.mates = RangeLayoutBuilder.build(events: mates, days: [day], math: math, columnWidth: gridGeometry.blockWidth).timed[0] }
            return out
        }
    }

    /// The columns a period needs when it opens at `column`: with its margins, and all the way from where the strip stands now, so a
    /// step with J passes days that are ready.
    private func stripSpan(from column: Int) -> Range<Int> {
        let near = abs(column - gridScroll.lead) <= StripMotion.farthest ? gridScroll.lead : column
        return (min(column, near) - stripMargin)..<(max(column, near) + dayCount + stripMargin)
    }

    func stripRange(from column: Int) -> DateInterval {
        let s = stripSpan(from: column)
        return DateInterval(start: strip.day(at: s.lowerBound), end: strip.day(at: s.upperBound))
    }

    /// The period on screen, put together from its days. While the strip moves the all-day events keep their lanes and the lane only
    /// grows; at rest they move up into free lanes.
    func periodLayout(_ days: [Date], keepingLanes: Bool) -> RangeLayout {
        let timed = days.enumerated().map { i, d in dayLayout(d).timed.map { var p = $0; p.dayIndex = i; p.id = "\(p.event.id)|\(i)"; return p } }
        let first = strip.index(of: days[0]), span = stripSpan(from: first)
        let kept = keepingLanes ? stripAllDay.layout : allDayLayout(first..<(first + days.count)).layout
        stripAllDay = allDayLayout(span, lanes: kept.lanes)
        var ad = stripAllDay.layout.slice(first - span.lowerBound, count: days.count)
        if keepingLanes { ad.laneCount = max(ad.laneCount, layout.allDay.laneCount) }
        return RangeLayout(days: days, timed: timed, allDay: ad, allDayEvents: stripAllDay.events, pointsPerHour: gridHourHeight)
    }

    /// The all-day events over some columns, one lane each. `drag`: what is dragged over the lane is in it where it would land.
    func allDayLayout(_ columns: Range<Int>, lanes: [String: Int] = [:], drag: DragPreview? = nil) -> StripAllDay {
        var events: [String: CalendarEvent] = [:], items: [AllDayItem] = []
        for i in columns { for e in dayLayout(strip.day(at: i)).allDay where events[e.id] == nil { events[e.id] = e; items.append(allDayItem(e, from: columns.lowerBound)) } }
        if let p = drag, let id = p.eventID, let e = event(id: id) {
            if !p.copies && p.kind == .move { items.removeAll { $0.id == id } }
            if p.allDay {
                var moved = dropped(e, p)
                if p.copies { moved.id = StripAllDay.copyID }
                items.append(allDayItem(moved, from: columns.lowerBound)); events[moved.id] = moved
            }
        }
        return StripAllDay(first: columns.lowerBound, layout: AllDayPacker.pack(items, dayCount: columns.count, lanes: lanes), events: events)
    }

    private func allDayItem(_ e: CalendarEvent, from zero: Int) -> AllDayItem {
        let last = e.isAllDay ? max(e.start, math.addDays(e.end, -1)) : (e.end > e.start ? e.end.addingTimeInterval(-1) : e.end)
        let first = strip.index(of: e.start)
        // An end on a hidden weekend stops at the Friday before it.
        return AllDayItem(id: e.id, firstDay: first - zero, lastDay: max(first, strip.index(of: last) - (strip.isHidden(last) ? 1 : 0)) - zero)
    }

    // MARK: Moving the strip

    /// The end of `reload()`: the strip goes where the period is. A sync in the middle of a swipe does not take it out of the fingers.
    func syncStrip(jump: Bool) {
        guard viewMode != .month else { return }
        let column = strip.index(of: visibleStart)
        if jump { gridScroll.go(to: column, animated: false); return }
        if gridScroll.follows && gridScroll.moving && column == gridScroll.lead { return }
        if column != gridScroll.target || !gridScroll.moving && gridScroll.x != Double(column) { gridScroll.go(to: column, animated: true) }
    }

    /// Every frame of a scroll. The period follows the fingers a whole day at a time, without a reload.
    func stripMoved() {
        if gridScroll.moving {
            if gridState.dayList != nil { gridState.dayList = nil }
            if press == nil {      // the event under a resting pointer slides away
                if gridState.pointer.hoveredEventID != nil { gridState.pointer.hoveredEventID = nil }
                if gridState.pointer.minute != nil { gridState.pointer.minute = nil }
            }
        }
        if gridScroll.follows {
            let start = strip.day(at: gridScroll.lead)
            if start != visibleStart { showPeriod(from: start) }
        }
        if !gridScroll.moving && layout.allDay.laneCount > 0 {
            let packed = periodLayout(visibleDays, keepingLanes: false).allDay
            if packed != layout.allDay { layout.allDay = packed }
        }
        if press?.dragging == true, let p = gridState.pointer.dragPoint { gridMouseDragged(p) }
    }

    /// The period starts on `start` now, because the strip got there: what `reload()` does, without laying out again what is known.
    func showPeriod(from start: Date) {
        lead(from: start)
        visibleStart = start
        visibleDays = strip.days(from: gridScroll.lead, count: dayCount)
        index.show(stripRange(from: gridScroll.lead))
        layout = periodLayout(visibleDays, keepingLanes: true)
        flatTimed = layout.timed.flatMap { $0 }
        // Half of the work of a new day is the mini month: it follows in a frame of its own (its band glides there anyway).
        guard !gridState.pointer.miniWaits else { return }
        gridState.pointer.miniWaits = true
        after(0.08) { [weak self] in self?.gridState.pointer.miniWaits = false; self?.showInMiniMonth() }
    }

    /// The mini month turns to the month in the title and marks the days on screen.
    func showInMiniMonth() {
        let shown = visibleStart...max(visibleStart, visibleDays.last ?? visibleStart)
        guard shown != miniBand else { return }
        miniBand = shown
        let month = math.startOfMonth(periodMonth)
        if month != miniMonth { miniMonth = month }
    }

    /// Scrolls just far enough to show the day of `d`.
    func reveal(_ d: Date) {
        guard viewMode != .month else { go(to: d); return }
        showWeekend(of: d)
        let i = strip.index(of: d), first = strip.index(of: visibleStart), n = visibleDays.count
        guard i < first || i >= first + n else { return }
        settleDraft()
        lead(from: strip.day(at: i < first ? i : i - n + 1))
        gridScroll.steer()
        reload(moved: true)
    }

    /// An event on a hidden Saturday or Sunday is opened: the weekend comes back, or the event would not be on the grid.
    func showWeekend(of d: Date) {
        if strip.isHidden(d) { settings.hideWeekends = false; showToast("Weekends are shown again") }
    }

    /// The period starts on this very day (a week too).
    func lead(from day: Date) {
        anchor = day
        leftAligned = viewMode == .week
    }

    func stripDay(atX x: Double, width: Double) -> Date { strip.day(at: stripColumn(atX: x, width: width)) }

    /// The column under `x` (points from the first day column's left edge) at this moment.
    func stripColumn(atX x: Double, width: Double) -> Int { Int((x / width + gridScroll.x).rounded(.down)) }
}

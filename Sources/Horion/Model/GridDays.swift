import Foundation
import HorionKit

/// A piece of the calendar, laid out on its own. `generation` stays the same while nothing in it changed.
protocol KeptLayout {
    var generation: Int { get set }
    func shows(theSameAs other: Self) -> Bool
}

/// One day of the grid.
struct DayLayout: KeptLayout, Equatable {
    var day: Date
    var timed: [PlacedEvent] = []
    var allDay: [CalendarEvent] = []
    var mates: [PlacedEvent] = []
    var generation = 0
    static func == (a: DayLayout, b: DayLayout) -> Bool { a.day == b.day && a.generation == b.generation }
    func shows(theSameAs o: DayLayout) -> Bool { timed == o.timed && allDay == o.allDay && mates == o.mates }
}

/// The days (or weeks) laid out so far. A reload lays one out again when it is next asked for; it keeps its generation when it comes
/// out the same.
@MainActor
final class KeptLayouts<Layout: KeptLayout> {
    private var kept: [Date: Layout] = [:]
    private var before: [Date: Layout] = [:]
    private var key = -1
    private var generation = 0

    func layout(_ d: Date, key k: Int, build: () -> Layout) -> Layout {
        if k != key { key = k; before.merge(kept) { _, new in new }; kept.removeAll(keepingCapacity: true) }
        if let hit = kept[d] { return hit }
        var l = build()
        if let old = before.removeValue(forKey: d), old.shows(theSameAs: l) { l.generation = old.generation } else { generation += 1; l.generation = generation }
        if kept.count > 200 { kept.removeAll() }
        if before.count > 200 { before.removeAll() }
        kept[d] = l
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
    // In week and day view a column of the strip is a day, in month view it is a week: one row.

    /// Columns on screen.
    var stripCount: Int { viewMode == .month ? MonthLayout.rows : dayCount }

    /// Columns drawn on each side of the view, ready before they are needed. Wide columns need fewer: each is a picture in memory.
    var stripMargin: Int { viewMode == .month ? 1 : min(4, (dayCount + 1) / 2) }

    /// The columns that have a view.
    var stripColumns: Range<Int> { (gridScroll.lead - stripMargin)..<(gridScroll.lead + stripCount + stripMargin) }

    /// The first day of a column.
    func stripStart(_ column: Int) -> Date { strip.day(at: viewMode == .month ? column * 7 : column) }
    func stripColumn(of d: Date) -> Int { viewMode == .month ? strip.index(of: math.startOfWeek(d)) / 7 : strip.index(of: d) }

    /// The events a view draws in `range`, by start: no hidden calendars, no declined events unless Settings shows them, and held
    /// edits as the editor holds them. The draft is not in it.
    func shownEvents(in range: DateInterval) -> [CalendarEvent] {
        var list = index.events(in: range)
        let held = edits.unsent.values.map(\.edited) + [edits.recurringEdit?.edited, edits.pendingEdit?.event].compactMap { $0 }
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
        return gridDays.layout(day, key: dayGeneration) {
            let range = DateInterval(start: day, end: math.addDays(day, 1))
            var shown = shownEvents(in: range)
            if let d = draft, d.touches(range) { shown.append(d) }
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
        return (min(column, near) - stripMargin)..<(max(column, near) + stripCount + stripMargin)
    }

    func stripRange(from column: Int) -> DateInterval {
        let s = stripSpan(from: column)
        return DateInterval(start: stripStart(s.lowerBound), end: stripStart(s.upperBound))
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
            if !p.copies && p.kind != .create { items.removeAll { $0.id == id } }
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
        let column = stripColumn(of: visibleDays[0])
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
            let start = stripStart(gridScroll.lead)
            if start != visibleDays[0] { showPeriod(from: start) }
        }
        if !gridScroll.moving && layout.allDay.laneCount > 0 {
            let packed = periodLayout(visibleDays, keepingLanes: false).allDay
            if packed != layout.allDay { layout.allDay = packed }
        }
        if press?.dragging == true, let p = gridState.pointer.dragPoint { viewMode == .month ? monthDragged(p) : gridMouseDragged(p) }
    }

    /// The period starts on `start` now, because the strip got there: what `reload()` does, without laying out again what is known.
    func showPeriod(from start: Date) {
        lead(from: start)
        if viewMode == .month { showMonth(from: start) } else {
            visibleStart = start
            visibleDays = strip.days(from: gridScroll.lead, count: dayCount)
        }
        index.show(stripRange(from: gridScroll.lead))
        if viewMode != .month {
            layout = periodLayout(visibleDays, keepingLanes: true)
            flatTimed = layout.timed.flatMap { $0 }
        }
        followSoon()
    }

    /// The mini month costs a third of a jump and half of a new day: it follows in a frame of its own (its band glides there anyway).
    func followSoon() {
        guard !gridState.pointer.followWaits else { return }
        gridState.pointer.followWaits = true
        after(0.08) { [weak self] in self?.gridState.pointer.followWaits = false; self?.follow() }
    }

    /// What follows the period on screen: the mini month, and the events far away are let go.
    func follow() {
        showInMiniMonth()
        index.dropFar()
    }

    /// Month view with `top` as its first row. The month in the title is the one of the Thursday in the third row: with the first of a
    /// month in the top row, that month.
    func showMonth(from top: Date) {
        visibleDays = math.days(from: top, count: MonthLayout.rows * 7)
        let month = math.startOfMonth(math.addDays(top, 14 + (5 - math.calendar.firstWeekday + 7) % 7))
        if month != visibleStart { visibleStart = month }
    }

    /// The mini month turns to the month in the title and marks the days on screen.
    func showInMiniMonth() {
        let shown = visibleStart...max(visibleStart, visibleDays.last ?? visibleStart)
        guard shown != miniBand else { return }
        miniBand = shown
        let month = math.startOfMonth(periodMonth)
        if month != miniMonth { miniMonth = month }
    }

    /// Scrolls just far enough to show the day of `d`. A new event that goes along is not settled.
    func reveal(_ d: Date, settling: Bool = true) {
        showWeekend(of: d)
        let i = stripColumn(of: d), first = stripColumn(of: visibleDays[0]), n = stripCount
        guard i < first || i >= first + n else { return }
        if settling { settleDraft() }
        lead(from: stripStart(i < first ? i : i - n + 1))
        gridScroll.steer()
        reload(moved: true)
    }

    /// An event on a hidden Saturday or Sunday is opened: the weekend comes back, or the event would not be on the grid.
    func showWeekend(of d: Date) {
        if strip.isHidden(d) { settings.hideWeekends = false; showToast("Weekends are shown again") }
    }

    /// The period starts on this very day (a week and a month too).
    func lead(from day: Date) {
        anchor = day
        leftAligned = viewMode == .week || viewMode == .month
    }

    func stripDay(atX x: Double, width: Double) -> Date { strip.day(at: stripColumn(atX: x, width: width)) }

    /// The column under `x` (points from the first day column's left edge) at this moment.
    func stripColumn(atX x: Double, width: Double) -> Int { Int((x / width + gridScroll.x).rounded(.down)) }
}

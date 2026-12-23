import AppKit
import HorionKit

/// Geometry of the time grid content (x = 0 at the first day column's left edge, y = 0 at the top of the canvas, 00:00 is `pad` below it).
struct GridGeometry: Equatable {
    var dayWidth: Double
    var hourHeight: Double
    var dayCount: Int

    /// Space above 00:00 and below 24:00.
    static let pad = 10.0
    static let snap = 15

    var totalHeight: Double { hourHeight * 24 + Self.pad * 2 }
    func yPos(_ m: Int) -> Double { yPos(Double(m)) }
    func yPos(_ m: Double) -> Double { Self.pad + m / 60 * hourHeight }
    /// Minute of day at `y`, unrounded and clamped to the day.
    func minute(atY y: Double) -> Double { min(1440, max(0, (y - Self.pad) / hourHeight * 60)) }
    func snapped(_ m: Double) -> Int { min(1440, max(0, Int((m / Double(Self.snap)).rounded()) * Self.snap)) }

    /// The gaps around a block (mockup-v11 `PK().gap`, gap slider 2): 2 pt from the left, 4 pt narrower than its share, 2 pt below.
    static let gapLeft = 2.0, gapRight = 4.0, gapBelow = 2.0
    /// Every block is at least this tall (`Math.max(..., 16)`).
    static let minBlock = 16.0
    /// Empty strip kept on the right of every day column so there is always room to press and drag out a new event
    /// next to existing ones: 10% of the column, between 10 and 20 pt.
    static func createStrip(_ inner: Double) -> Double { min(20, max(10, inner * 0.1)) }
    /// The part of a day column blocks are laid out in (points): inside its divider and create strip.
    var blockWidth: Double { dayWidth - 1 - Self.createStrip(dayWidth - 1) }

    /// A block inside its day column (mockup-v11 `evBlock`): `left` and `width` are fractions of the column inside its 1 pt day
    /// divider, `indent` points of cascade. `top: s/60·H + 1`, `height: max(span/60·H - 2, 16)`, `left: calc(left + 2px + px)`,
    /// `width: calc(width - 4px - px)`.
    func rect(day: Int, start: Int, end: Int, left: Double = 0, width: Double = 1, indent: Double = 0) -> CGRect {
        let inner = dayWidth - 1 - Self.createStrip(dayWidth - 1)
        let y0 = yPos(start), h = max(yPos(end) - y0 - Self.gapBelow, Self.minBlock)
        return CGRect(x: Double(day) * dayWidth + 1 + Self.gapLeft + left * inner + indent, y: y0 + 1,
                      width: max(4, width * inner - Self.gapRight - indent), height: h)
    }

    func rect(for p: PlacedEvent) -> CGRect {
        rect(day: p.dayIndex, start: p.startMinute, end: max(p.endMinute, p.placement.drawEndMinute ?? 0), left: p.placement.left,
             width: p.placement.width, indent: p.placement.indent)
    }
}

enum GridHit: Equatable {
    enum Edge { case top, bottom }
    case event(id: String, day: Date, startMinute: Int, endMinute: Int, edge: Edge?)
    case empty(day: Date, minute: Double)
}

struct GridPress {
    var hit: GridHit
    var origin: CGPoint
    var grabMinutes: Double
    var dragging = false
    var clickCount: Int
    /// This press dismissed a selection or draft, so it cannot be the second click of a double-click.
    var dismissed = false
    /// Taken in the all-day lane: `.top` is then its first day, `.bottom` its last.
    var lane = false
}

extension NSEvent {
    /// ⌥ on the keyboard now, or when the mouse event that is handled was made.
    @MainActor static var optionHeld: Bool { modifierFlags.union(NSApp?.currentEvent?.modifierFlags ?? []).contains(.option) }
}

extension AppModel {
    struct DragPreview: Equatable {
        enum Kind { case create, move, resize }
        var kind: Kind
        var eventID: String?
        var day: Date
        var startMinute: Int
        var endMinute: Int
        /// ⌥ is down while moving: the event stays and a copy goes to the new place.
        var copies = false
        /// Over the all-day lane: the event becomes (or stays) an all-day event there. `grabbed` is the day it was taken by.
        var allDay = false
        var grabbed: Date?
        /// The end of an all-day event that is being pulled.
        var edge: GridHit.Edge?
    }

    func hitTest(_ p: CGPoint) -> GridHit? {
        let g = gridGeometry
        guard p.x >= 0, p.y >= 0, g.dayWidth > 0 else { return nil }
        guard p.x < g.dayWidth * Double(g.dayCount) else { return nil }
        let column = stripColumn(atX: p.x, width: g.dayWidth), day = strip.day(at: column)
        let local = CGPoint(x: p.x - (Double(column) - gridScroll.x) * g.dayWidth, y: p.y)
        // Paint order is ascending, so the topmost block is the last one that contains the point.
        let order = dayLayout(day).timed.sorted { paintRank($0) < paintRank($1) }
        for pe in order.reversed() {
            let r = gridGeometry.rect(for: pe)
            guard r.contains(local) else { continue }
            var edge: GridHit.Edge?
            if pe.event.id != draftEventID, isWritable(pe.event) {
                if p.y > r.maxY - 5 && !pe.continuesToNext { edge = .bottom } else if p.y < r.minY + 5 && !pe.continuesFromPrevious { edge = .top }
            }
            return .event(id: pe.event.id, day: day, startMinute: pe.startMinute, endMinute: pe.endMinute, edge: edge)
        }
        return .empty(day: day, minute: g.minute(atY: p.y))
    }

    /// The selected event and the draft paint above everything else.
    func paintRank(_ p: PlacedEvent) -> Int { p.event.id == selectedEventID || p.event.id == draftEventID ? 100_000 : p.placement.z }

    /// A press on empty grid closes the day list, the open event or the search, and settles the draft (kept when it has a title, dropped when not).
    @discardableResult
    func gridDismiss() -> Bool {
        let had = column != .agenda || draftEventID != nil || visibleDayList != nil
        gridState.dayList = nil
        deselect()
        draftEventID = nil
        return had
    }

    // The grid gesture calls these three functions.

    func gridMouseDown(_ p: CGPoint, clickCount: Int = 1) {
        // The first click of a double-click may have opened the column and moved the days: the second one means the same event.
        if clickCount == 2, let id = lastClick?.id, id == selectedEventID { lastClick = nil; requestTitleFocus(); return }
        guard let hit = hitTest(p) else { return }
        if case .event = hit { gridState.dayList = nil }
        let now = ProcessInfo.processInfo.systemUptime
        switch hit {
        case .event(let id, _, let s, _, _):
            if id == draftEventID { select(eventID: id, focusTitle: true); return }      // the block under construction hands the keyboard back to its field
            press = GridPress(hit: hit, origin: p, grabMinutes: gridGeometry.minute(atY: p.y) - Double(s), clickCount: clickCount)
        case .empty:
            if draftEventID != nil && now - gridState.draftMadeAt < 0.5 { requestTitleFocus(); return }
            press = GridPress(hit: hit, origin: p, grabMinutes: 0, clickCount: clickCount, dismissed: gridDismiss())
        }
    }

    func gridMouseDragged(_ p: CGPoint, option: Bool? = nil) {
        let option = option ?? NSEvent.optionHeld
        guard var pr = press else { return }
        if !pr.dragging {
            guard hypot(p.x - pr.origin.x, p.y - pr.origin.y) >= 4 else { return }
            if case .event(let id, _, _, _, _) = pr.hit, let e = event(id: id), isWritable(e) {
                if selectedEventID != id { select(eventID: id) }
                // Another event with guests was left unsaved: it asks first, and nothing moves behind the question.
                guard overlay == nil else { endDrag(); return }
                opened = e
            }
            pr.dragging = true
            press = pr
        }
        let g = gridGeometry
        gridState.pointer.dragPoint = p
        let day = strip.day(at: max(gridScroll.lead, min(gridScroll.lead + g.dayCount - 1, stripColumn(atX: p.x, width: g.dayWidth))))
        let m = g.minute(atY: p.y)
        let cur = g.snapped(m)
        let snap = GridGeometry.snap
        switch pr.hit {
        case .empty(let d0, let m0):
            // Anchored at the slot that was pressed; dragging upwards works too.
            let t0 = min(1440 - snap, Int(m0) / snap * snap)
            let (a, b) = cur < t0 ? (cur, t0 + snap) : (t0, max(t0 + snap, cur))
            dragPreview = DragPreview(kind: .create, eventID: nil, day: d0, startMinute: a, endMinute: b)
            gridState.pointer.minute = cur < t0 ? a : b
        case .event(let id, let d, let s, let e, let edge):
            guard let ev = event(id: id), isWritable(ev) else { return }
            if edge == nil || pr.lane { scrollAtEdge(p, from: pr.origin) }
            if pr.lane, let edge {
                dragPreview = DragPreview(kind: .resize, eventID: id, day: day, startMinute: 0, endMinute: 0, allDay: true, grabbed: d, edge: edge)
                gridState.pointer.minute = nil
                return
            }
            switch edge {
            case .bottom?:
                dragPreview = DragPreview(kind: .resize, eventID: id, day: d, startMinute: s, endMinute: min(1440, max(s + snap, cur)))
                gridState.pointer.minute = dragPreview?.endMinute
            case .top?:
                dragPreview = DragPreview(kind: .resize, eventID: id, day: d, startMinute: max(0, min(e - snap, cur)), endMinute: e)
                gridState.pointer.minute = dragPreview?.startMinute
            case nil where p.y < Double(gridScrollY) || RangeLayoutBuilder.isMultiDay(ev, math: math):
                // Over the all-day lane. A timed event of 24 h or more lives there and stays there.
                dragPreview = DragPreview(kind: .move, eventID: id, day: day, startMinute: s, endMinute: e, copies: option, allDay: true, grabbed: d)
                gridState.pointer.minute = nil
            case nil where ev.isAllDay:
                // Out of the all-day lane into the grid: it gets a time, and the length it had before it was made all-day.
                let start = min(1440 - snap, cur)
                dragPreview = DragPreview(kind: .move, eventID: id, day: day, startMinute: start, endMinute: min(1440, start + timedMinutes(id)), copies: option)
                gridState.pointer.minute = start
            case nil:
                // The preview shows the whole event from the grabbed segment on (an overnight event keeps its full length).
                let full = max(e - s, Int(ev.end.timeIntervalSince(ev.start) / 60))
                let into = max(0, Int(math.date(on: d, minutes: s).timeIntervalSince(ev.start) / 60))
                let segment = min(e - s, 1440)
                let start = max(0, min(1440 - segment, Int(((m - pr.grabMinutes) / Double(snap)).rounded()) * snap))
                let end = min(1440, max(start + segment, start - into + full))
                dragPreview = DragPreview(kind: .move, eventID: id, day: day, startMinute: start, endMinute: end, copies: option)
                (option ? NSCursor.dragCopy : .arrow).set()
                gridState.pointer.minute = start
            }
        }
    }

    func gridMouseUp(_ p: CGPoint, option: Bool? = nil) {
        let option = option ?? NSEvent.optionHeld
        guard let pr = press else { return }
        let preview = dragPreview
        endDrag()      // before anything is saved: a save lays the days out again
        let now = ProcessInfo.processInfo.systemUptime
        if !pr.dragging {
            switch pr.hit {
            case .event(let id, let d, let s, _, _):
                let double = pr.clickCount >= 2 || (lastClick.map { now - $0.time < 0.42 && $0.id == id } ?? false)
                select(eventID: id, focusTitle: double)
                lastClick = double ? nil : (now, d, s, id)
                case .empty(let d, let m):
                // A click puts the cursor there; the second click of a double-click creates an event at the half hour under the pointer.
                let twice = !pr.dismissed && (pr.clickCount >= 2 || (lastClick.map { now - $0.time < 0.42 && $0.id == nil && $0.day == d && abs(Double($0.minute) - m) < 10 } ?? false))
                lastClick = twice ? nil : (now, d, Int(m), nil)
                placeCursor(day: d, minute: Int(m))
                guard twice else { return }
                let dur = settings.defaultDurationMinutes
                let s = max(0, min(1440 - dur, Int(m) / 30 * 30))
                let start = math.date(on: d, minutes: s)
                createEvent(start: start, end: start.addingTimeInterval(Double(dur) * 60))
                gridState.draftMadeAt = now
            }
            return
        }
        guard let prev = preview else { return }
        switch prev.kind {
        case .create:
            createEvent(start: math.date(on: prev.day, minutes: prev.startMinute), end: math.date(on: prev.day, minutes: prev.endMinute))
        case .move, .resize:
            guard let id = prev.eventID, let old = event(id: id) else { return }
            let e = released(old, prev, pr.hit)
            if e.isAllDay && !old.isAllDay { edits.timedBefore[e.id] = DateInterval(start: old.start, end: old.end) }
            if prev.kind == .move && option { makeCopy(of: e, at: e.start, verb: "Copied"); return }
            if e.start != old.start || e.end != old.end || e.isAllDay != old.isAllDay {
                // an event with guests (Google): the new time waits with the editor's other unsent changes
                if holdUnsent(before: old, after: e) { return }
                commitMove(e, old: old)
            }
        }
    }

    /// The dragged event as it would be saved if it were let go now, in week and month. The panel shows it.
    var heldEvent: CalendarEvent? {
        guard let p = dragPreview, p.kind != .create, let hit = press?.hit, let old = p.eventID.flatMap({ event(id: $0) }) else { return nil }
        return released(old, p, hit)
    }

    private func released(_ old: CalendarEvent, _ p: DragPreview, _ hit: GridHit) -> CalendarEvent {
        guard case .event(_, let day, let start, let end, _) = hit else { return old }
        if p.allDay || p.kind == .move && old.isAllDay { return dropped(old, p) }
        var e = old
        if p.kind == .move {
            // Move by the drag delta, measured from the segment that was grabbed: a multi-day event dragged by its
            // second-day segment must keep its own start instead of snapping the start to the new position.
            e.start = math.shift(old.start, days: math.daysBetween(day, p.day), minutes: p.startMinute - start)
            e.end = e.start.addingTimeInterval(old.end.timeIntervalSince(old.start))
        } else if p.startMinute != start {
            e.start = math.date(on: p.day, minutes: p.startMinute)
        } else if p.endMinute != end {
            e.end = math.date(on: p.day, minutes: p.endMinute)
        }
        return e
    }

    func endDrag() {
        press = nil
        if dragPreview != nil { dragPreview = nil }
        gridState.pointer.minute = nil
        gridState.pointer.dragPoint = nil
        gridState.pointer.edge = 0
    }

    /// An event of the all-day lane is picked up, or one of its ends is taken (`edge`). `p` is in grid coordinates (above the grid: negative from its top edge).
    func laneDragBegan(id: String, at p: CGPoint, edge: GridHit.Edge? = nil) {
        guard let e = event(id: id), isWritable(e), id != draftEventID else { return }
        gridState.dayList = nil
        let day = strip.day(at: stripColumn(atX: p.x, width: gridGeometry.dayWidth))
        press = GridPress(hit: .event(id: id, day: day, startMinute: 0, endMinute: 0, edge: edge), origin: p, grabMinutes: 0, clickCount: 1, lane: true)
    }

    /// The event as it is when it is dropped into the all-day lane, or out of it into the grid.
    func dropped(_ old: CalendarEvent, _ p: DragPreview) -> CalendarEvent {
        var e = old
        if p.allDay, let edge = p.edge {
            // Not on another day: also an end that lies on a hidden weekend stays.
            guard p.day != p.grabbed else { return old }
            (e.start, e.end) = AllDaySpan.pulled(start: old.start, end: old.end, isAllDay: old.isAllDay, atEnd: edge == .bottom, to: p.day, math: math)
        } else if !p.allDay {
            e.isAllDay = false
            e.start = math.date(on: p.day, minutes: p.startMinute)
            // The preview ends at midnight, the event has its full length.
            e.end = old.isAllDay ? e.start.addingTimeInterval(Double(timedMinutes(old.id)) * 60) : math.date(on: p.day, minutes: p.endMinute)
        } else if old.isAllDay || RangeLayoutBuilder.isMultiDay(old, math: math) {
            let days = math.daysBetween(p.grabbed ?? p.day, p.day)
            e.start = math.addDays(old.start, days); e.end = math.addDays(old.end, days)
        } else {
            e.isAllDay = true
            e.start = math.startOfDay(p.day); e.end = math.addDays(e.start, 1)
        }
        return e
    }

    /// How long an all-day event is when it gets a time: as long as it was before it was made all-day.
    private func timedMinutes(_ id: String) -> Int {
        edits.timedBefore[id].map { max(GridGeometry.snap, Int($0.duration / 60)) } ?? settings.defaultDurationMinutes
    }

    static let edgeZone = 32.0

    /// An event held near the left or right edge scrolls the strip a day at a time, once it was moved towards that edge.
    private func scrollAtEdge(_ p: CGPoint, from start: CGPoint) {
        let pointer = gridState.pointer
        let right = gridGeometry.dayWidth * Double(gridGeometry.dayCount) - Self.edgeZone
        pointer.edge = p.x < min(Self.edgeZone, start.x - 8) ? -1 : p.x > max(right, start.x + 8) ? 1 : 0
        if pointer.edge != 0 && !pointer.edgeClock { pointer.edgeClock = true; after(0.35) { [weak self] in self?.edgeTick() } }
    }

    func edgeTick() {
        guard press?.dragging == true, gridState.pointer.edge != 0 else { gridState.pointer.edgeClock = false; return }
        gridScroll.nudge(by: gridState.pointer.edge)
        after(0.35) { [weak self] in self?.edgeTick() }
    }

    /// A day as it is drawn: while something is dragged on it, it is laid out again with the preview in place of the event.
    /// The ghost carries the times it will be saved with, so it lays out exactly as the saved event will (short or not, replies).
    func gridDay(_ day: Date) -> (events: [PlacedEvent], ghost: PlacedEvent?) {
        let all = dayLayout(day).timed
        guard let pv = dragPreview else { return (all, nil) }
        let source = pv.kind == .create ? nil : pv.eventID, moving = pv.copies ? nil : source
        let here = pv.day == day && !pv.allDay
        guard here || all.contains(where: { $0.event.id == moving }) else { return (all, nil) }
        var list = all.filter { $0.event.id != moving }
        let ghostID = "\(source ?? "")|preview"
        if here {
            var e = source.flatMap { event(id: $0) } ?? CalendarEvent(id: "", calendarID: "", title: "", start: day, end: day)
            // A new block, a resized one or one from the all-day lane: its length is the preview's.
            if pv.kind != .move || e.isAllDay { e = dropped(e, pv) }
            list.append(PlacedEvent(id: ghostID, event: e, dayIndex: 0, startMinute: pv.startMinute, endMinute: pv.endMinute,
                                    placement: Placement(id: "", column: 0, columns: 1)))
        }
        let packed = RangeLayoutBuilder.packDay(list, width: gridGeometry.blockWidth)
        return (packed.filter { $0.id != ghostID }, packed.first { $0.id == ghostID })
    }

    /// Month view: a double-click on a day cell creates an all-day event there.
    func createAllDay(on day: Date) {
        let d = math.startOfDay(day)
        createEvent(start: d, end: math.addDays(d, 1), allDay: true)
        gridState.draftMadeAt = ProcessInfo.processInfo.systemUptime
    }

    /// Week and day view: a drag across the all-day lane (or the day header) makes one all-day event over the days from `anchor`
    /// to `day` (either direction). `begin` makes the draft; later calls stretch that draft as the pointer moves.
    func dragAllDay(anchor: Date, to day: Date, begin: Bool) {
        let start = math.startOfDay(min(anchor, day))
        let end = math.addDays(math.startOfDay(max(anchor, day)), 1)
        if begin || draft == nil || draft?.isAllDay != true || draftEventID != selectedEventID {
            gridState.dayList = nil
            // nil: a draft with guests asks first, and this drag must not stretch that one
            guard overlay == nil, createEvent(start: start, end: end, allDay: true) != nil else { return }
            gridState.draftMadeAt = ProcessInfo.processInfo.systemUptime
        } else if overlay == nil, draft?.start != start || draft?.end != end {
            updateSelected { $0.start = start; $0.end = end }
        }
    }
}

extension GridHit {
    var day: Date {
        switch self { case .event(_, let d, _, _, _): d; case .empty(let d, _): d }
    }
}

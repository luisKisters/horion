import SwiftUI
import AppKit
import HorionKit

/// The events of one week, by day.
struct MonthWeek: KeptLayout {
    /// All-day events and events of 24 h or more: they run as bars across their days.
    var bars: [[CalendarEvent]] = []
    var timed: [[CalendarEvent]] = []
    var generation = 0
    func shows(theSameAs o: MonthWeek) -> Bool { bars == o.bars && timed == o.timed }
}

extension AppModel {
    /// The week that starts on `start`, with the event being created.
    func monthWeek(_ start: Date) -> MonthWeek { gridWeeks.layout(start, key: dayGeneration) { buildMonthWeek(start) } }

    /// `held`: an event that is dragged, in place of the event `moving`.
    private func buildMonthWeek(_ start: Date, held: CalendarEvent? = nil, moving: String? = nil) -> MonthWeek {
        let days = math.days(from: start, count: 8)
        let events = (shownEvents(in: DateInterval(start: days[0], end: days[7])).filter { $0.id != moving } + [draft, held].compactMap { $0 }).sorted { $0.start < $1.start }
        let cells = (0..<7).map { i in events.filter { $0.touches(DateInterval(start: days[i], end: days[i + 1])) } }
        let math = math
        func isBar(_ e: CalendarEvent) -> Bool { e.isAllDay || RangeLayoutBuilder.isMultiDay(e, math: math) }
        return MonthWeek(bars: cells.map { $0.filter(isBar) }, timed: cells.map { $0.filter { !isBar($0) } })
    }

    /// Where everything sits in the row of that week. While an event is dragged, the rows it leaves and enters show it where it would land.
    func monthLayout(_ start: Date, size: CGSize) -> MonthLayout {
        var week = monthWeek(start), drag: DragPreview?
        let held = monthHeld
        if let held, let p = dragPreview {
            let moving = p.copies ? nil : p.eventID
            if held.touches(DateInterval(start: start, end: math.addDays(start, 7))) || (week.bars + week.timed).contains(where: { $0.contains { $0.id == moving } }) {
                week = buildMonthWeek(start, held: held, moving: moving)
                drag = p
            }
        }
        return MonthLayout(size: size, days: math.days(from: start, count: 7), week: week, drag: drag, math: math, fmt: fmt)
    }

    func openMonthItem(_ it: MonthItem, focusTitle: Bool = false) {
        switch it.kind {
        case .number: setMode(.day, day: it.day)
        case .more: openDayList(it.day)
        case .bar, .timed: if let e = it.event { select(eventID: e.id, focusTitle: focusTitle) }
        }
    }
}

/// One drawable, clickable thing in the month grid.
struct MonthItem {
    enum Kind { case number, bar, timed, more }
    var kind: Kind
    var rect: CGRect
    var day: Date
    var event: CalendarEvent?
    var text = ""
    var openLeft = false
    var openRight = false
}

/// Layout of one week row, shared by drawing and hit testing.
struct MonthLayout {
    /// Weeks on screen.
    static let rows = 6
    /// The least height of a line with its gap. Lines are up to 2 higher where that fills the day.
    static let line: CGFloat = 20
    static let top: CGFloat = 30
    static let gap: CGFloat = 2
    /// Number, dot, title and "+n more" all start here, inside an item. Items sit 4 in from the day's edge.
    static let inset: CGFloat = 7
    /// Narrower days show an event's title without its time.
    static let timeFrom: CGFloat = 120
    var size: CGSize
    var items: [MonthItem] = []
    /// What is dragged, when this week shows it or lost it.
    let drag: AppModel.DragPreview?
    func item(at p: CGPoint) -> MonthItem? { items.last { $0.rect.contains(p) } }
    static func column(atX x: CGFloat, width: CGFloat) -> Int { max(0, min(6, Int(x / width * 7))) }
    static func rowSize(in month: CGSize) -> CGSize { CGSize(width: max(1, month.width), height: max(1, month.height / CGFloat(rows))) }
    var cellWidth: CGFloat { size.width / 7 }

    @MainActor
    init(size: CGSize, days: [Date], week: MonthWeek, drag: AppModel.DragPreview? = nil, math: CalendarMath, fmt: Fmt) {
        self.size = size
        self.drag = drag
        let held = drag.flatMap { $0.copies ? StripAllDay.copyID : $0.eventID }
        let cw = size.width / 7
        // The last line needs no gap below it, only 4 to the next week.
        let space = size.height - Self.top - 4 + Self.gap, fit = max(1, Int(space / Self.line))
        let line = min(Self.line + 2, max(Self.line, (space / CGFloat(fit)).rounded(.down)))
        var events: [String: CalendarEvent] = [:], span: [String: (Int, Int)] = [:], order: [String] = []
        for c in 0..<7 {
            for e in week.bars[c] {
                if events[e.id] == nil { events[e.id] = e; order.append(e.id); span[e.id] = (c, c) } else { span[e.id]!.1 = c }
            }
        }
        let bars = order.map { AllDayItem(id: $0, firstDay: span[$0]!.0, lastDay: span[$0]!.1) }
        func arrange(lanes: [String: Int]) -> (mine: [[AllDayPlacement]], used: [Int], room: [Int]) {
            let placed = AllDayPacker.pack(bars, dayCount: 7, lanes: lanes).placements
            let mine = (0..<7).map { c in placed.filter { $0.firstDay <= c && $0.lastDay >= c } }
            let used = mine.map { $0.map { $0.lane + 1 }.max() ?? 0 }
            return (mine, used, Self.rooms(fit: fit, used: used, timed: week.timed.map(\.count), bars: placed))
        }
        var (mine, used, room) = arrange(lanes: [:])
        // What is dragged stays in sight, also where other bars fill the day.
        if let held, mine.joined().contains(where: { $0.id == held && !Self.fits($0, room) }) { (mine, used, room) = arrange(lanes: [held: 0]) }
        func rect(_ c: Int, _ row: Int, days n: Int = 1) -> CGRect {
            CGRect(x: CGFloat(c) * cw + 4, y: Self.top + CGFloat(row) * line, width: CGFloat(n) * cw - 8, height: line - Self.gap)
        }
        for (c, day) in days.enumerated() {
            // The first of a month carries its name, in full where there is room.
            var num = "\(math.day(day))"
            if num == "1" {
                num = "\(fmt.monthLong(day)) 1"
                if TextCache.line(num, .monthNumToday).width + 2 * Self.inset + 16 > cw { num = "\(fmt.monthShort(day)) 1" }
            }
            let nw = TextCache.line(num, .monthNumToday).width + 2 * Self.inset
            items.append(MonthItem(kind: .number, rect: CGRect(x: CGFloat(c) * cw + 4, y: 6, width: max(21, nw), height: 21), day: day, text: num))
            var hidden = mine[c].filter { !Self.fits($0, room) }.count
            for b in mine[c] where b.firstDay == c && Self.fits(b, room) {
                guard let e = events[b.id] else { continue }
                items.append(MonthItem(kind: .bar, rect: rect(c, b.lane, days: b.span), day: day, event: e,
                                       openLeft: e.start < days[0], openRight: e.end > math.addDays(days[6], 1)))
            }
            var row = used[c]
            var timed = week.timed[c]
            // The same for an event with a time, unless bars fill the day: then only the day's fill shows where it goes.
            if let i = timed.firstIndex(where: { $0.id == held }), case let free = room[c] - row, free > 0, i >= free { timed.insert(timed.remove(at: i), at: free - 1) }
            for e in timed {
                if row >= room[c] { hidden += 1; continue }
                items.append(MonthItem(kind: .timed, rect: rect(c, row), day: day, event: e))
                row += 1
            }
            if hidden > 0 { items.append(MonthItem(kind: .more, rect: rect(c, room[c]), day: day, text: "+\(hidden) more")) }
        }
    }

    /// A bar shows only where every day it crosses has room for its lane.
    static func fits(_ b: AllDayPlacement, _ room: [Int]) -> Bool {
        b.lane < (b.firstDay...b.lastDay).map { room[$0] }.min()!
    }

    /// Rows each day of a week gives to bars and events before its "n more" row (`fit` rows fit in a cell). A day that hides
    /// anything, including a bar that does not fit on a neighbouring day, keeps its last row for "n more".
    static func rooms(fit: Int, used: [Int], timed: [Int], bars: [AllDayPlacement]) -> [Int] {
        var room = (0..<used.count).map { used[$0] + timed[$0] > fit ? fit - 1 : fit }
        while true {
            var changed = false
            for b in bars where !fits(b, room) {
                for c in b.firstDay...b.lastDay where room[c] == fit { room[c] = fit - 1; changed = true }
            }
            if !changed { return room }
        }
    }
}

/// Month view: the weekdays, then six weeks of an endless column of weeks (`GridScroll`, one step is one week). Day numbers open the
/// day; a double-click on a day creates an all-day event; an event can be dragged to another day.
struct MonthView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    /// Where the drag that is under way began.
    @State private var dragStart: CGPoint?
    /// It began on free space, a number or "+n more": then it is a click that slipped.
    @State private var slipped = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    Text(Fmt.weekdayShort[(model.math.calendar.firstWeekday - 1 + i) % 7]).font(.textMedium).tracking(TypeTrack.label).foregroundStyle(Theme.fg2)
                        .padding(.leading, 4 + MonthLayout.inset).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(height: Dim.dayHeaderHeight)
            GeometryReader { geo in
                let size = MonthLayout.rowSize(in: geo.size)
                StripCells(length: size.height, axis: .vertical) { MonthRow(week: $0, size: size, dark: scheme == .dark) }
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                    .clipped()
                    .contentShape(Rectangle())
                    .gesture(drag.exclusively(before: SpatialTapGesture(count: 1).onEnded { tap($0.location, double: Self.isDouble) }))
                    // One for the whole month: on each week it would be a view more to update in every jump.
                    .overlay(RightClickMenu { p in model.monthItem(at: p)?.event.map(model.clickMenu) ?? model.emptyMenu(at: model.monthPlace(at: p).day, allDay: true) })
                    .background(StripScrollInput())
                    .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { model.gridState.monthFrame = $0 }
            }
        }
        .overlay { GridDayListHost() }
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 4).onChanged { v in
            if dragStart != v.startLocation { dragStart = v.startLocation; slipped = !model.monthDragBegan(v.startLocation) }
            model.monthDragged(v.location)
        }.onEnded { v in
            dragStart = nil
            NSCursor.arrow.set()
            if !slipped { model.gridMouseUp(v.location) } else if hypot(v.translation.width, v.translation.height) < 12 { tap(v.startLocation, double: Self.isDouble) }
        }
    }

    private static var isDouble: Bool { (NSApp.currentEvent?.clickCount ?? 1) >= 2 }

    private func tap(_ p: CGPoint, double: Bool) {
        // The first click opened an event, and the days may have moved for it since (`fitRoom`).
        if double, model.selectedEvent != nil { return model.requestTitleFocus() }
        if let it = model.monthItem(at: p) {
            model.openMonthItem(it, focusTitle: double)
            return
        }
        let day = model.monthPlace(at: p).day
        // A click puts the cursor on the day; the second click of a double-click makes an all-day event.
        if double && model.column == .agenda { model.createAllDay(on: day) } else { model.gridDismiss(); model.placeCursor(day: day, minute: 0) }
    }
}

private struct MonthRow: View {
    @Environment(AppModel.self) private var model
    let week: Int
    let size: CGSize
    let dark: Bool
    @State private var hover: Int?

    var body: some View {
        let math = model.math, start = model.stripStart(week)
        let lay = model.monthLayout(start, size: size)
        let preview = model.searchPreviewID
        MonthPicture(lay: lay, generation: model.monthWeek(start).generation, start: start, styles: lay.items.map(style),
                     hover: lay.drag != nil ? nil : hover ?? preview.flatMap { id in lay.items.firstIndex { $0.event?.id == id } }, dark: dark, today: math.startOfDay(model.now),
                     math: math, fmt: model.fmt).equatable()
            .frame(width: size.width, height: size.height)
            .monthElements(lay.items, fmt: model.fmt, selected: model.selectedEventID, draft: model.draft?.id) { model.openMonthItem($0) }
            .overlay(alignment: .topLeading) { MonthCursorView(week: start, cell: CGSize(width: lay.cellWidth, height: size.height)) }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                var over: Int?
                if case .active(let p) = phase { over = lay.items.lastIndex { $0.rect.contains(p) } }
                if hover != over { hover = over }
            }
            // The week under a resting pointer slides away, and a drag changes what is there.
            .onChange(of: model.gridScroll.moving || model.press?.dragging == true) { _, moves in if moves { hover = nil } }
    }

    private func style(_ it: MonthItem) -> EventStyle? {
        guard let e = it.event else { return nil }
        var s = model.style(for: e, dark: dark, now: model.now, selected: e.id == model.selectedEventID || e.id == StripAllDay.copyID, overlapping: false)
        s.isDark = dark
        s.draft = e.id == model.draftEventID
        return s
    }
}

/// The picture of a week. Drawn again only when something in it changed.
private struct MonthPicture: View, @MainActor Equatable {
    let lay: MonthLayout
    let generation: Int
    let start: Date
    let styles: [EventStyle?]
    let hover: Int?
    let dark: Bool
    let today: Date
    let math: CalendarMath
    let fmt: Fmt

    static func == (a: Self, b: Self) -> Bool {
        a.start == b.start && a.generation == b.generation && a.lay.size == b.lay.size && a.lay.drag == b.lay.drag && a.hover == b.hover && a.dark == b.dark && a.today == b.today
            && a.fmt.use24h == b.fmt.use24h && a.styles == b.styles
    }

    var body: some View {
        Canvas { ctx, size in
            DayTile.picturesDrawn += 1
            ctx.withCGContext { cg in
                if let day = lay.drag?.day, case let c = math.daysBetween(start, day), 0..<7 ~= c {
                    cg.setFillColor(EventPainter.Ink.of(dark).hover); cg.fill(CGRect(x: CGFloat(c) * lay.cellWidth, y: 0, width: lay.cellWidth, height: size.height))
                }
                lines(cg, size)
                MonthPainter.draw(cg, items: lay.items, styles: styles, dark: dark, math: math, today: today, hover: hover, fmt: fmt)
            }
        }
    }

    /// A hairline above the week. The line where a month begins is stronger: over the first and the days after it, down its left
    /// side, and on under the last days of the month before.
    private func lines(_ cg: CGContext, _ size: CGSize) {
        let ink = EventPainter.Ink.of(dark), cw = lay.cellWidth
        cg.setFillColor(ink.hair); cg.fill(CGRect(x: 0, y: 0, width: size.width, height: 1))
        cg.setFillColor(ink.monthLine)
        // The column of a first of a month in this week, and in the week above.
        let first = { (d: Date) in math.days(from: d, count: 7).firstIndex { math.day($0) == 1 } }
        if let c = first(math.addDays(start, -7)) { cg.fill(CGRect(x: 0, y: 0, width: CGFloat(c) * cw + 1, height: 1)) }
        if let c = first(start) {
            cg.fill(CGRect(x: CGFloat(c) * cw, y: 0, width: size.width, height: 1))
            if c > 0 { cg.fill(CGRect(x: (CGFloat(c) * cw).rounded(), y: 0, width: 1, height: size.height)) }
        }
    }
}

enum MonthPainter {
    @MainActor
    static func draw(_ cg: CGContext, items: [MonthItem], styles: [EventStyle?], dark: Bool, math: CalendarMath, today: Date, hover: Int?, fmt: Fmt) {
        let ink = EventPainter.Ink.of(dark)
        for (i, it) in items.enumerated() {
            let r = it.rect
            let hovered = hover == i
            switch it.kind {
            case .number:
                let isToday = math.isSameDay(it.day, today), strong = isToday || math.day(it.day) == 1
                if isToday || hovered { cg.addPath(EventPainter.roundedPath(r, Radius.small)); cg.setFillColor(isToday ? ink.act : ink.hover); cg.fillPath() }
                let kind: TextCache.Kind = strong ? .monthNumToday : .monthNum
                let w = TextCache.line(it.text, kind).width
                EventPainter.text(cg, it.text, kind, x: r.minX + (isToday ? (r.width - w) / 2 : MonthLayout.inset), top: r.minY, box: r.height,
                                  color: isToday ? ink.onAct : it.day < today && !strong ? ink.fg2 : ink.fg)
            case .bar:
                guard let e = it.event, var s = styles[i] else { continue }
                let shape = EventPainter.chipPath(r, Radius.event, squareLeft: it.openLeft, squareRight: it.openRight)
                if s.draft {
                    cg.addPath(shape); cg.setFillColor(ink.actWash); cg.fillPath()
                    dashed(cg, r, ink)
                } else {
                    s.hovered = hovered
                    let c = s.colors
                    cg.addPath(shape); cg.setFillColor((hovered ? c.fill : c.stripe ?? c.fill).cg); cg.fillPath()
                    if let o = c.outline { cg.addPath(EventPainter.chipPath(r.insetBy(dx: 0.5, dy: 0.5), Radius.event - 0.5, squareLeft: it.openLeft, squareRight: it.openRight)); cg.setStrokeColor(o.cg); cg.setLineWidth(1); cg.strokePath() }
                }
                let color: CGColor = s.draft ? ink.fg : s.colors.title.cg
                EventPainter.truncated(cg, e.title.isEmpty ? (s.draft ? "New event" : "(No title)") : e.title, .title, x: r.minX + MonthLayout.inset, top: r.minY, box: r.height, color: color, maxWidth: r.width - 13, strike: s.reply == .declined)
            case .timed:
                guard let e = it.event, let s = styles[i] else { continue }
                let shape = EventPainter.roundedPath(r, Radius.event)
                if s.draft { cg.addPath(shape); cg.setFillColor(ink.actWash); cg.fillPath(); dashed(cg, r, ink) }
                else if s.selected { cg.addPath(shape); cg.setFillColor(s.palette.solid.cg); cg.fillPath() }
                else if hovered { cg.addPath(shape); cg.setFillColor(ink.hover); cg.fillPath() }
                let onSolid = s.selected && !s.draft ? s.palette.onSolid.cg : nil
                let dot = onSolid ?? s.palette.mark.cg
                cg.setFillColor(s.past && onSolid == nil ? (dot.copy(alpha: 0.5) ?? dot) : dot)
                cg.fillEllipse(in: CGRect(x: r.minX + MonthLayout.inset, y: r.midY - 3, width: 6, height: 6))
                let time = TextCache.time(fmt, minutes: math.minutesSinceMidnight(e.start))
                let timed = r.width + 8 >= MonthLayout.timeFrom, tw = timed ? TextCache.line(time, .time).width + 6 : 0
                if timed { EventPainter.text(cg, time, .time, x: r.maxX - tw, top: r.minY, box: r.height, color: onSolid ?? ink.fg3) }
                let tx = r.minX + MonthLayout.inset + 6 + 6
                let declined = s.reply == .declined
                EventPainter.truncated(cg, e.title.isEmpty ? (s.draft ? "New event" : "(No title)") : e.title, .monthTitle, x: tx, top: r.minY, box: r.height,
                                       color: onSolid ?? (declined || s.past ? ink.fg3 : ink.fg), maxWidth: max(1, r.maxX - 6 - tw - tx), strike: declined)
            case .more:
                if hovered { cg.addPath(EventPainter.roundedPath(r, Radius.small)); cg.setFillColor(ink.hover); cg.fillPath() }
                EventPainter.text(cg, it.text, .more, x: r.minX + MonthLayout.inset, top: r.minY, box: r.height, color: hovered ? ink.fg : ink.fg3)
            }
        }
    }

    private static func dashed(_ cg: CGContext, _ r: CGRect, _ ink: EventPainter.Ink) {
        cg.saveGState()
        cg.addPath(EventPainter.roundedPath(r.insetBy(dx: 0.75, dy: 0.75), Radius.event - 0.75))
        cg.setStrokeColor(ink.ring); cg.setLineWidth(1.5); cg.setLineDash(phase: 0, lengths: [4.5, 3]); cg.strokePath()
        cg.restoreGState()
    }
}

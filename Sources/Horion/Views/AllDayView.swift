import SwiftUI
import AppKit
import HorionKit

/// All-day section (mockup-v11 `allDayLane`): 22 pt chips in 24 pt lanes, 3 pt above the first lane. Collapsed it shows two lanes and, per day,
/// "+N more" in the third; the gutter's expand button (or "+N more") shows every lane, scrolling past 4.5 lanes, and collapse goes back.
/// mockup-v19: a week with no all-day events keeps one empty row, chips end before the grid's create strip, and a single click
/// on empty space (a gap or the strip) starts an all-day event on that day. Free space has no hover state.
struct AllDayView: View {
    /// Chip height and lane pitch (22 + 2 pt gap).
    static let chip: CGFloat = 22
    static let row: CGFloat = 24
    static let topPad: CGFloat = 3
    static let bottomPad: CGFloat = 6
    /// Lanes before "+N more": two lanes and the "+N more" row.
    static let shownLanes = 2
    static let maxRows = shownLanes + 1
    /// The "all day" label: line 20, 4 pt from the lane's top, 8 pt before the first day column.
    static let labelLine: CGFloat = 20
    static let labelTop: CGFloat = 4
    static let labelInset: CGFloat = 8
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var hoverToggle = false
    @State private var scroll = ScrollPosition(y: 0)
    /// The day a drag-create started on, while it runs.
    @State private var dragAnchor: Date?
    /// The drag that runs picked up an event of the lane.
    @State private var carrying = false
    /// Top of the lane's content in the window (above the lane when it is scrolled).
    @State private var contentTop: CGFloat = 0

    /// Height of `rows` grid rows (the content, without scrolling).
    static func contentHeight(rows: Int) -> CGFloat { rows == 0 ? 0 : topPad + CGFloat(rows) * row - 2 + bottomPad }
    /// The expanded section: min(lanes, 4.5) lanes and the padding; taller content scrolls.
    static func expandedHeight(lanes: Int) -> CGFloat { min(CGFloat(lanes), 4.5) * row + topPad - 2 + bottomPad }

    var body: some View {
        let all = model.layout.allDay
        let expanded = model.gridState.allDayExpanded && all.laneCount > Self.shownLanes
        let fold = model.allDayFold
        let rows = max(1, fold.map { $0 + 1 } ?? all.laneCount)
        let height = expanded ? Self.expandedHeight(lanes: all.laneCount) : Self.contentHeight(rows: rows)
        let dark = scheme == .dark
        HStack(spacing: 0) {
            VStack(alignment: .trailing, spacing: 2) {
                // `.ad .g .lbl`: 11 / 400 text 3, line 20, right-aligned 8 pt before the first day, 4 pt from the top.
                Text("all day").font(.small).tracking(TypeTrack.small).foregroundStyle(Theme.fg3)
                    .frame(height: Self.labelLine).padding(.trailing, Self.labelInset)
                if expanded || fold != nil {
                    Button { model.toggleAllDayExpanded() } label: {
                        AllDayToggleIcon(expand: !expanded).stroke(hoverToggle ? Theme.fg : Theme.fg2,
                                                                     style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                            .frame(width: Dim.iconGlyphSmall, height: Dim.iconGlyphSmall)
                            .frame(width: Dim.iconButtonSmall, height: Dim.iconButtonSmall)
                            .background(RoundedRectangle(cornerRadius: Radius.small).fill(hoverToggle ? Theme.hover : .clear))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { hoverToggle = $0 }
                    .named(expanded ? "Collapse all-day section" : "Expand all-day section")
                    .padding(.trailing, Self.labelInset - 4)
                }
            }
            .padding(.top, Self.labelTop)
            .frame(width: model.gutterWidth, alignment: .trailing)
            .frame(maxHeight: .infinity, alignment: .top)
            GeometryReader { geo in
                let dw = max(1, geo.size.width / CGFloat(model.dayCount))
                let content = LaneContent(dayWidth: dw, height: max(Self.contentHeight(rows: expanded ? all.laneCount : rows), geo.size.height), fold: fold,
                                          rows: rows, dark: dark)
                    .contentShape(Rectangle())
                    .overlay(RightClickMenu { p in (chip(at: p, dw)?.event).map(model.clickMenu) ?? model.emptyMenu(at: model.stripDay(atX: p.x, width: dw), allDay: true) })
                    .onContinuousHover { phase in
                        var over: Int?
                        if case .active(let p) = phase { over = more(at: p, dw) }
                        if model.press == nil {
                            var pulls = false
                            if case .active(let p) = phase { pulls = chip(at: p, dw)?.edge != nil }
                            (pulls ? NSCursor.resizeLeftRight : .arrow).set()
                        }
                        if over != model.gridState.pointer.hoveredAllDayMore { model.gridState.pointer.hoveredAllDayMore = over }
                    }
                    .gesture(drag(dw).exclusively(before: SpatialTapGesture(count: 1).onEnded { tap($0.location, dw) }))
                    .onGeometryChange(for: CGFloat.self, of: { $0.frame(in: .global).minY }) { contentTop = $0 }
                // Always the same view: a drag that is under way must not lose it when the lane folds.
                ScrollView(.vertical, showsIndicators: expanded) { content }.scrollPosition($scroll).scrollDisabled(!expanded)
                .onChange(of: expanded) { _, _ in scroll = ScrollPosition(y: 0) }
                .onChange(of: model.gridState.allDayScrollTick) { _, _ in scroll = ScrollPosition(y: model.gridState.allDayScrollTarget) }
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { model.gridState.allDayFrame = $0 }
            }
        }
        .frame(height: height)
        .clipped()
        .animation(Motion.base, value: height)
    }

    // MARK: Pointer

    /// The event at `p`, and its end when the pointer is on one that can be pulled.
    private func chip(at p: CGPoint, _ dw: CGFloat) -> (event: CalendarEvent, edge: GridHit.Edge?)? {
        let s = model.stripAllDay, fold = model.allDayFold ?? .max
        let local = CGPoint(x: p.x - (Double(s.first) - model.gridScroll.x) * dw, y: p.y)
        guard let p = s.layout.placements.last(where: { $0.lane < fold && Self.chipRect($0, dw).contains(local) }), let e = s.events[p.id] else { return nil }
        let r = Self.chipRect(p, dw), zone = min(6, r.width / 4)
        guard e.id != model.draftEventID, model.isWritable(e) else { return (e, nil) }
        return (e, local.x > r.maxX - zone && !p.clippedRight ? .bottom : local.x < r.minX + zone && !p.clippedLeft ? .top : nil)
    }

    /// The column whose "+N more" is at `p`.
    private func more(at p: CGPoint, _ dw: CGFloat) -> Int? {
        guard let fold = model.allDayFold else { return nil }
        let s = model.stripAllDay, i = model.stripColumn(atX: p.x, width: dw), hidden = s.layout.collapsed(maxLanes: fold).hiddenPerDay
        guard hidden.indices.contains(i - s.first), hidden[i - s.first] > 0 else { return nil }
        return Self.moreRect(0, fold, dw).contains(CGPoint(x: p.x - (Double(i) - model.gridScroll.x) * dw, y: p.y)) ? i : nil
    }

    private func tap(_ p: CGPoint, _ dw: CGFloat) {
        if let e = chip(at: p, dw)?.event { model.select(eventID: e.id, focusTitle: NSApp.currentEvent?.clickCount == 2) }
        else if more(at: p, dw) != nil { model.toggleAllDayExpanded() }
        else { model.createAllDay(on: model.stripDay(atX: p.x, width: dw)) }
    }

    /// From an event: it moves to another day, or down into the grid where it gets a time; from one of its ends: it gets longer or shorter. From a free spot: a new event over the days crossed.
    private func drag(_ dw: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .global).onChanged { v in
            let left = model.gridState.allDayFrame.minX
            let up = model.gridScrollY - model.gridViewport.minY
            func grid(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x - left, y: p.y + up) }
            if dragAnchor == nil {
                let s = CGPoint(x: v.startLocation.x - left, y: v.startLocation.y - contentTop)
                guard more(at: s, dw) == nil else { return }
                dragAnchor = model.stripDay(atX: s.x, width: dw)
                if let c = chip(at: s, dw) { carrying = true; model.laneDragBegan(id: c.event.id, at: grid(v.startLocation), edge: c.edge) }
                else { model.dragAllDay(anchor: dragAnchor!, to: dragAnchor!, begin: true) }
            }
            if carrying { model.gridMouseDragged(grid(v.location)) }
            else { model.dragAllDay(anchor: dragAnchor!, to: model.stripDay(atX: v.location.x - left, width: dw), begin: false) }
        }.onEnded { v in
            if carrying { model.gridMouseUp(v.location) }
            carrying = false; dragAnchor = nil
        }
    }

    /// `.ad .more`: the day's slot in the third row.
    static func moreRect(_ d: Int, _ fold: Int, _ dw: CGFloat) -> CGRect {
        CGRect(x: CGFloat(d) * dw + left, y: topPad + CGFloat(fold) * row, width: dw - left - 4, height: chip)
    }

    /// The left edge of a chip in its first day, the same as a block's in the grid.
    static let left: CGFloat = 1 + GridGeometry.gapLeft
    /// Left and right where the blocks below it are: it stops before the create strip of its last day (mockup-v19 round 2).
    static func chipRect(_ p: AllDayPlacement, _ dw: CGFloat) -> CGRect {
        let strip = CGFloat(GridGeometry.createStrip(Double(dw - 1)))
        return CGRect(x: CGFloat(p.firstDay) * dw + left, y: topPad + CGFloat(p.lane) * row, width: max(4, CGFloat(p.span) * dw - 1 - strip - GridGeometry.gapRight), height: chip)
    }
}

/// What moves with the strip: the ground of each day with its "+N more", and the events over it.
private struct LaneContent: View {
    @Environment(AppModel.self) private var model
    let dayWidth: CGFloat
    let height: CGFloat
    let fold: Int?
    let rows: Int
    let dark: Bool

    var body: some View {
        let rest = model.stripAllDay
        let held = model.dragPreview.flatMap { $0.kind != .create && ($0.allDay || $0.kind == .move) ? $0.copies ? StripAllDay.copyID : $0.eventID : nil }
        let s = held == nil ? rest : model.allDayLayout(rest.first..<(rest.first + rest.layout.dayCount), lanes: rest.layout.lanes, drag: model.dragPreview)
        let hidden = fold.map { s.layout.collapsed(maxLanes: $0).hiddenPerDay } ?? []
        let hovered = model.gridState.pointer.hoveredAllDayMore
        let base = model.gridScroll.base
        ZStack(alignment: .topLeading) {
            StripCells(length: dayWidth) { i in
                LaneGround(column: i, width: dayWidth, height: height, more: hidden.indices.contains(i - s.first) ? hidden[i - s.first] : 0, fold: fold ?? 0,
                           hot: hovered == i, dark: dark)
            }
            ZStack(alignment: .topLeading) {
                ForEach(s.layout.placements.filter { $0.lane < fold ?? .max || $0.id == held }, id: \.id) { p in
                    if let e = s.events[p.id] { chip(p, e, first: s.first, base: base, held: p.id == held) }
                }
            }
            .modifier(StripShift(length: dayWidth))
        }
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .topLeading)
        .clipped()
    }

    @ViewBuilder
    private func chip(_ p: AllDayPlacement, _ e: CalendarEvent, first: Int, base: Int, held: Bool) -> some View {
        let r = AllDayView.chipRect(p, dayWidth)
        let lane = held ? min(p.lane, rows - 1) : p.lane
        AllDayChip(title: e.title, style: style(e, held: held), size: r.size, column: first + p.firstDay, dayWidth: dayWidth, days: p.span,
                   openLeft: p.clippedLeft, openRight: p.clippedRight)
            .eventElement(e, fmt: model.fmt, selected: model.selectedEventID, draft: model.draft?.id) { model.select(eventID: $0) }
            .opacity(held ? 0.92 : 1)
            .offset(x: CGFloat(first - base) * dayWidth + r.minX, y: AllDayView.topPad + CGFloat(lane) * AllDayView.row)
            .animation(Motion.base, value: lane)
    }

    private func style(_ e: CalendarEvent, held: Bool) -> EventStyle {
        var s = model.style(for: e, dark: dark, now: model.now, selected: held || e.id == model.selectedEventID, overlapping: false)
        s.isDark = dark
        s.draft = e.id == model.draftEventID
        return s
    }
}

private struct LaneGround: View {
    @Environment(AppModel.self) private var model
    let column: Int
    let width: CGFloat
    let height: CGFloat
    let more: Int
    let fold: Int
    let hot: Bool
    let dark: Bool
    var body: some View {
        let day = model.strip.day(at: column)
        let first = model.math.day(day) == 1
        Canvas { ctx, size in
            let ink = EventPainter.Ink.of(dark)
            ctx.withCGContext { cg in
                DayTile.ground(cg, size: size, today: model.isTinted(day), firstOfMonth: first, ink: ink)
                guard more > 0 else { return }
                let r = AllDayView.moreRect(0, fold, width)
                if hot { cg.addPath(EventPainter.roundedPath(r, Radius.small)); cg.setFillColor(ink.hover); cg.fillPath() }
                EventPainter.text(cg, "+\(more) more", .more, x: r.minX + EventPainter.textInset(width: r.width), top: r.minY, box: r.height, color: hot ? ink.fg : ink.fg3)
            }
        }
        .frame(width: width, height: height)
    }
}

/// One all-day event on the strip. The title of an event over several days stays in view while its first days scroll out.
private struct AllDayChip: View {
    @Environment(AppModel.self) private var model
    let title: String
    let style: EventStyle
    let size: CGSize
    let column: Int
    let dayWidth: CGFloat
    let days: Int
    let openLeft: Bool
    let openRight: Bool

    var body: some View {
        let out = days > 1 ? max(0, (model.gridScroll.x - Double(column)) * dayWidth) : 0
        Picture(title: title, style: style, size: size, scrolledOut: min(out, size.width), openLeft: openLeft, openRight: openRight).equatable()
    }

    private struct Picture: View, @MainActor Equatable {
        let title: String
        let style: EventStyle
        let size: CGSize
        let scrolledOut: CGFloat
        let openLeft: Bool
        let openRight: Bool
        var body: some View {
            Canvas { ctx, _ in
                ctx.withCGContext { cg in
                    AllDayPainter.chip(cg, title: title, rect: CGRect(origin: .zero, size: size),
                                       style: style, openLeft: openLeft, openRight: openRight, scrolledOut: scrolledOut)
                }
            }
            .frame(width: size.width, height: size.height)
        }
    }
}

/// The mockup's `expand` (two chevrons apart) and `collapse` (two chevrons together) glyphs, 16 unit box.
struct AllDayToggleIcon: Shape {
    var expand: Bool
    func path(in r: CGRect) -> Path {
        var p = Path()
        let k = r.width / 16
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * k, y: r.minY + y * k) }
        if expand {
            p.move(to: pt(5, 6)); p.addLine(to: pt(8, 3)); p.addLine(to: pt(11, 6))
            p.move(to: pt(5, 10)); p.addLine(to: pt(8, 13)); p.addLine(to: pt(11, 10))
        } else {
            p.move(to: pt(5, 3)); p.addLine(to: pt(8, 6)); p.addLine(to: pt(11, 3))
            p.move(to: pt(5, 13)); p.addLine(to: pt(8, 10)); p.addLine(to: pt(11, 13))
        }
        return p
    }
}

enum AllDayPainter {
    /// An all-day chip: the colours of a block in one line of 22 pt, title 12 / 500; square ends where it continues past the visible range.
    /// `scrolledOut`: that much of it is left of the view, so the title starts after it.
    @MainActor
    static func chip(_ cg: CGContext, title raw: String, rect r: CGRect, style: EventStyle, openLeft: Bool, openRight: Bool, scrolledOut: CGFloat = 0) {
        let ink = EventPainter.Ink.of(style.isDark)
        let path = { (inset: CGFloat) in EventPainter.chipPath(r.insetBy(dx: inset, dy: inset), Radius.event - inset, squareLeft: openLeft, squareRight: openRight) }
        let c = style.colors
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.addPath(path(0)); cg.setFillColor(style.draft ? ink.actWash : c.fill.cg); cg.fillPath()
        if style.draft {
            cg.saveGState()
            cg.addPath(path(0.75)); cg.setStrokeColor(ink.ring); cg.setLineWidth(1.5); cg.setLineDash(phase: 0, lengths: [4.5, 3]); cg.strokePath()
            cg.restoreGState()
        }
        cg.addPath(path(0)); cg.clip()
        if !style.draft {
            if let h = c.stripe { EventPainter.stripes(cg, r, color: h.cg) }
            if let o = c.outline { cg.addPath(path(0.5)); cg.setStrokeColor(o.cg); cg.setLineWidth(1); cg.strokePath() }
        }
        let title = raw.isEmpty ? (style.draft ? "New event" : "(No title)") : raw
        let color: CGColor = style.draft ? ink.fg : c.title.cg
        let inset = EventPainter.textInset(width: r.width), x = r.minX + max(inset, scrolledOut > 0 ? scrolledOut + inset : 0)
        guard x < r.maxX - inset - 8 || scrolledOut == 0 else { return }
        EventPainter.truncated(cg, title, .title, x: x, top: r.minY + (r.height - TypeSize.textLine) / 2, box: TypeSize.textLine, color: color, maxWidth: max(1, r.maxX - inset - x), strike: c.strike && !style.draft)
    }
}

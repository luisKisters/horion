import SwiftUI
import HorionKit

/// The cells of the strip that are on screen or about to be, side by side (days) or one below the other (weeks), moved as one. A
/// scroll only moves the finished pictures: `StripShift` alone reads the offset, and a cell keeps its picture until it is far away.
struct StripCells<Cell: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.displayScale) private var scale
    /// Width of a day, or height of a week.
    let length: CGFloat
    var axis = Axis.horizontal
    @ViewBuilder let cell: (Int) -> Cell

    var body: some View {
        let columns = model.stripColumns, base = model.gridScroll.base
        ZStack(alignment: .topLeading) {
            // The view of the day that leaves on one side is used again for the day that comes in on the other.
            ForEach(columns.map { (slot: $0 - columns.count * Int((Double($0) / Double(columns.count)).rounded(.down)), column: $0) }, id: \.slot) { _, i in
                cell(i).offset(axis.offset((CGFloat(i - base) * length * scale).rounded() / scale))
            }
        }
        .modifier(StripShift(length: length, axis: axis))
    }
}

extension Axis {
    func offset(_ v: CGFloat) -> CGSize { self == .horizontal ? CGSize(width: v, height: 0) : CGSize(width: 0, height: v) }
}

/// Moves its content with the strip. Nothing else may read `GridScroll.x` in a body (but the title of a long all-day event).
struct StripShift: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.displayScale) private var scale
    let length: CGFloat
    var axis = Axis.horizontal
    func body(content: Content) -> some View {
        // On whole pixels: the text stays sharp and the pictures are only moved, not drawn again.
        content.offset(axis.offset((CGFloat(Double(model.gridScroll.base) - model.gridScroll.x) * length * scale).rounded() / scale))
            // Far away: the new days fade in.
            .id(model.gridScroll.epoch)
            .transition(.opacity)
            .animation(Motion.base, value: model.gridScroll.epoch)
    }
}

/// One day of the time grid: today's tint, the line at the start of a month, the events, what is dragged over it and the now line.
struct DayTile: View {
    @Environment(AppModel.self) private var model
    let column: Int
    let dayWidth: Double
    let hourHeight: Double
    let dark: Bool

    var body: some View {
        let math = model.math, day = model.strip.day(at: column)
        let g = GridGeometry(dayWidth: dayWidth, hourHeight: hourHeight, dayCount: 1)
        let laid = model.dayLayout(day), drawn = model.gridDay(day)
        let today = math.isSameDay(day, model.now), loaded = model.index.isLoaded(day)
        ZStack(alignment: .topLeading) {
            DayPicture(events: drawn.events, generation: model.dragPreview == nil ? laid.generation : -1, styles: drawn.events.map(style), g: g, dark: dark,
                       fmt: model.fmt, today: model.isTinted(day), firstOfMonth: math.day(day) == 1).equatable()
                // A day that is still being read comes in softly.
                .opacity(loaded ? 1 : 0).animation(Motion.fast, value: loaded)
                .eventElements(drawn.events.map { ($0.id, $0.event, g.rect(for: $0)) }, fmt: model.fmt, selected: model.selectedEventID, draft: model.draft?.id) { model.select(eventID: $0) }
            if !laid.mates.isEmpty { TeammateLayer(mates: laid.mates, g: g) }
            if let ghost = drawn.ghost { GhostPicture(ghost: ghost, style: ghostStyle(ghost), g: g, fmt: model.fmt) }
            if today { NowLine(g: g, dark: dark) }
            if let c = model.gridCursor, c.day == day, model.press?.dragging != true { CursorOutline(cursor: c, g: g) }
        }
        .frame(width: CGFloat(dayWidth), height: CGFloat(g.totalHeight), alignment: .topLeading)
    }

    private func style(_ p: PlacedEvent) -> EventStyle {
        let e = p.event
        var s = model.style(for: e, dark: dark, now: model.now, selected: e.id == model.selectedEventID, overlapping: p.placement.over)
        s.isDark = dark
        s.hovered = e.id == (model.gridState.pointer.hoveredEventID ?? model.searchPreviewID)
        s.draft = e.id == model.draftEventID
        return s
    }

    private func ghostStyle(_ p: PlacedEvent) -> EventStyle {
        guard model.dragPreview?.kind != .create else {
            var s = EventStyle(palette: Palettes.palette(barHex: InkRGB.neutralHex, fillHex: nil, dark: dark), past: false, selected: false, overlapping: false)
            s.draft = true; s.isDark = dark
            return s
        }
        var s = style(p)
        s.selected = true; s.over = false
        return s
    }

    /// Counted for `--perf`: a scroll may draw only the days that come in.
    static var picturesDrawn = 0

    /// What lies under a day in the header, the all-day lane and the grid.
    static func ground(_ cg: CGContext, size: CGSize, today: Bool, firstOfMonth: Bool, ink: EventPainter.Ink) {
        if today { cg.setFillColor(ink.todayTint); cg.fill(CGRect(origin: .zero, size: size)) }
        if firstOfMonth { cg.setFillColor(ink.monthLine); cg.fill(CGRect(x: 0, y: 0, width: 1, height: size.height)) }
    }
}

/// The picture of a day. Drawn again only when something in it changed. CoreGraphics and cached CoreText lines: a week has 300 and more
/// events, and a SwiftUI view for each costs about 0.6 ms. Hit testing is the model's (`AppModel.hitTest`).
private struct DayPicture: View, @MainActor Equatable {
    let events: [PlacedEvent]
    /// -1 while something is dragged: then the events themselves are compared.
    let generation: Int
    let styles: [EventStyle]
    let g: GridGeometry
    let dark: Bool
    let fmt: Fmt
    let today: Bool
    let firstOfMonth: Bool

    static func == (a: Self, b: Self) -> Bool {
        a.g == b.g && a.dark == b.dark && a.today == b.today && a.firstOfMonth == b.firstOfMonth && a.fmt.use24h == b.fmt.use24h
            && a.styles == b.styles && (a.generation == b.generation && a.generation >= 0 || a.events == b.events)
    }

    var body: some View {
        Canvas { ctx, size in
            DayTile.picturesDrawn += 1
            ctx.withCGContext { cg in
                DayTile.ground(cg, size: size, today: today, firstOfMonth: firstOfMonth, ink: .of(dark))
                // The events are in paint order; the selected one and the draft go on top.
                for top in [false, true] {
                    for (p, s) in zip(events, styles) where (s.selected || s.draft) == top {
                        EventPainter.draw(cg, event: p, rect: g.rect(for: p), style: s, fmt: fmt)
                    }
                }
            }
        }
    }
}

/// The block being created, moved or resized.
private struct GhostPicture: View {
    let ghost: PlacedEvent
    let style: EventStyle
    let g: GridGeometry
    let fmt: Fmt
    var body: some View {
        Canvas { ctx, _ in
            ctx.withCGContext { cg in
                if !style.draft { cg.setAlpha(0.92) }
                EventPainter.draw(cg, event: ghost, rect: g.rect(for: ghost), style: style, fmt: fmt)
            }
        }
    }
}

/// The time now, across today only: 2 pt and an 8 pt dot at its left end. The time itself is in the hour gutter.
private struct NowLine: View {
    @Environment(AppModel.self) private var model
    @Environment(\.displayScale) private var scale
    let g: GridGeometry
    let dark: Bool
    var body: some View {
        let y = g.yPos(model.math.minutesSinceMidnight(model.now))
        Canvas { ctx, size in
            let ink = EventPainter.Ink.of(dark)
            ctx.withCGContext { cg in
                cg.setFillColor(ink.live)
                cg.fill(CGRect(x: 0, y: 3, width: size.width, height: 2))
                cg.fillEllipse(in: CGRect(x: 0, y: 0, width: 8, height: 8))
            }
        }
        .frame(height: 8)
        // On whole pixels: between two of them the red turns grey.
        .offset(y: ((y - 4) * scale).rounded() / scale)
    }
}

/// The grid cursor (`AppModel.gridCursor`): a quiet outline around its time. Its start is in the gutter (`GridCursorPill`).
private struct CursorOutline: View {
    let cursor: GridCursor
    let g: GridGeometry
    var body: some View {
        let y = g.yPos(cursor.start), h = g.yPos(cursor.end) - y
        RoundedRectangle(cornerRadius: Radius.row).strokeBorder(Theme.fg.opacity(0.6), lineWidth: GridCursorPill.line)
            .frame(width: max(8, g.dayWidth - 3), height: max(12, h - 1))
            .offset(x: 2, y: y + 1)
    }
}

private struct TeammateLayer: View {
    @Environment(AppModel.self) private var model
    let mates: [PlacedEvent]
    let g: GridGeometry
    var body: some View {
        AbsoluteLayout(size: CGSize(width: g.dayWidth, height: g.totalHeight)) {
            ForEach(mates) { p in
                // `.mate`: 46 percent of the column, 2 pt from its right edge.
                let w = (g.dayWidth - 1) * 0.46, y = g.yPos(p.startMinute)
                let r = CGRect(x: g.dayWidth - 2 - w, y: y, width: w, height: max(4, g.yPos(p.endMinute) - y - 1))
                TeammateCell(size: r.size, hue: Theme.calendarMark(model.teammateColor(p.event.ownerEmail))).equatable().placed(r)
            }
        }
    }
}

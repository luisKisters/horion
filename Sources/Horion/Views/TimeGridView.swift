import SwiftUI
import AppKit
import HorionKit

/// Week, day and every number of days: the dates, the all-day lane and the time grid stand on one strip of days (`GridScroll`).
/// Two fingers sideways anywhere on it move all three together.
struct WeekView: View {
    var body: some View {
        VStack(spacing: 0) {
            DayHeaderView()
            AllDayView()
            TimeGridView()
        }
        .background(StripScrollInput())
    }
}

/// Week and day view body: the scrolling 24 hour canvas. "Fit, then yours": the period's first to last event fills the viewport
/// when it opens, the hour gutter zooms (see `AppModel.gutterZoomBegan`), and a double-click on the gutter fits again.
struct TimeGridView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var scroll = ScrollPosition(y: 0)

    var body: some View {
        let n = model.dayCount
        let gutter = model.gutterWidth
        VStack(spacing: 0) {
            GeometryReader { geo in
                let dw = max(1, (geo.size.width - gutter) / CGFloat(n))
                let g = GridGeometry(dayWidth: Double(dw), hourHeight: model.gridHourHeight, dayCount: n)
                let dark = scheme == .dark
                ScrollView(.vertical, showsIndicators: false) {
                    ZStack(alignment: .topLeading) {
                        HourLines(g: g, dark: dark).offset(x: gutter)
                        StripCells(length: dw) { DayTile(column: $0, dayWidth: Double(dw), hourHeight: g.hourHeight, dark: dark) }
                            .frame(width: geo.size.width - gutter, height: CGFloat(g.totalHeight), alignment: .topLeading)
                            .clipped()
                            .allowsHitTesting(false)
                            .offset(x: gutter)
                        GridGestureLayer(g: g).offset(x: gutter)
                        HourGutter(g: g, dark: dark).frame(width: gutter, height: CGFloat(g.totalHeight))
                        GridCursorPill(g: g)
                    }
                    .frame(width: geo.size.width, height: CGFloat(g.totalHeight), alignment: .topLeading)
                }
                .scrollPosition($scroll)
                .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.y }) { _, y in model.gridScrollY = y }
                .overlay(alignment: .leading) { GutterZoomHandle().frame(width: gutter) }
                .overlay { GridEmptyState() }
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { model.gridViewport = $0 }
                .onAppear {
                    model.gridGeometry = g
                    model.setGridViewport(height: Double(geo.size.height))
                    scroll = ScrollPosition(y: model.gridState.scrollTarget)
                }
                .onChange(of: g) { _, v in model.gridGeometry = v }
                .onChange(of: geo.size.height) { _, h in model.setGridViewport(height: Double(h)) }
            }
        }
        .overlay { GridDayListHost() }
        .onChange(of: model.gridState.scrollTick) { _, _ in scroll = ScrollPosition(y: model.gridState.scrollTarget) }
        .onChange(of: model.scrollToHourTick) { _, _ in model.scrollGridToSelectionOrFit() }
        .onChange(of: model.settings.hourHeight) { _, _ in
            // Set from elsewhere (Settings, a snapshot state): cascade for the new height and open on the fit again.
            if model.gridState.zoom == nil && model.layout.pointsPerHour != model.gridHourHeight { model.reload(); model.scrollGridToSelectionOrFit() }
        }
    }
}

/// The hour lines. They look the same wherever the strip stands, so they never move.
private struct HourLines: View {
    let g: GridGeometry
    let dark: Bool
    var body: some View {
        Canvas { ctx, size in
            let ink = EventPainter.Ink.of(dark)
            ctx.withCGContext { cg in
                cg.setFillColor(ink.hourLine)
                for h in 0...24 { cg.fill(CGRect(x: 0, y: g.yPos(h * 60), width: size.width, height: 1)) }
            }
        }
        .frame(width: CGFloat(g.dayWidth) * CGFloat(g.dayCount), height: CGFloat(g.totalHeight))
        .allowsHitTesting(false)
    }
}

/// Hour labels (11 / 400 fg2, 8 pt from the gutter's right edge, centred on their line; none at 00:00), the live time pill and the
/// hover pill. A label that would collide with the one above it is skipped; a label within 20 minutes of now gives way to the now pill
/// (mockup `timeGrid`), and all labels fade back while the hover pill shows. The now pill gives way to a pill that would cover it.
private struct HourGutter: View {
    @Environment(AppModel.self) private var model
    let g: GridGeometry
    let dark: Bool

    var body: some View {
        let fmt = model.fmt
        let nowMinute: Int? = model.isCurrentPeriodToday ? model.math.minutesSinceMidnight(model.now) : nil
        let hover = model.gridState.pointer.minute
        // Drag to create: the anchored end gets a pill too, so both ends of the new event read off the gutter.
        let anchor: Int? = model.dragPreview.flatMap { d in
            guard d.kind == .create, let h = hover else { return nil }
            let a = h == d.startMinute ? d.endMinute : d.startMinute
            return abs(g.yPos(a) - g.yPos(h)) >= 16 ? a : nil
        }
        let day = model.gutterDay, second = model.secondZone
        // the pills say the time on the day the pointer or the drag is on
        let pointed = hover.flatMap { _ in second.flatMap { _ in model.dragPreview?.day ?? model.gridState.pointer.day } } ?? day
        GutterPicture(g: g, dark: dark, fmt: fmt, nowMinute: nowMinute, hover: hover, anchor: anchor, second: second, nowThere: nowMinute.flatMap { _ in second?.minutes(at: model.now) }, day: day, pointed: pointed).equatable()
    }
}

/// Drawn again when one of its values changes, not on every day a scroll crosses.
private struct GutterPicture: View, @MainActor Equatable {
    let g: GridGeometry
    let dark: Bool
    let fmt: Fmt
    let nowMinute: Int?
    let hover: Int?
    let anchor: Int?
    let second: SecondZone?
    /// The time now in the second zone.
    let nowThere: Int?
    let day: Date
    let pointed: Date

    static func == (a: Self, b: Self) -> Bool {
        a.g == b.g && a.dark == b.dark && a.fmt.use24h == b.fmt.use24h && a.nowMinute == b.nowMinute && a.hover == b.hover && a.anchor == b.anchor
            && a.second == b.second && (a.second == nil || a.nowThere == b.nowThere && a.day == b.day && a.pointed == b.pointed && a.fmt.math.timeZone == b.fmt.math.timeZone)
    }

    var body: some View {
        let nowY = nowMinute.map { g.yPos($0) }, nowText = nowMinute.map { fmt.gutter(minutes: $0) } ?? ""
        Canvas { ctx, size in
            let ink = EventPainter.Ink.of(dark)
            let right = size.width, secondRight = right - Theme.gutterWidth
            ctx.withCGContext { cg in
                let secondText = { (m: Int, day: Date) in second.map { fmt.secondGutter(minutes: $0.minutes(on: day, at: m, math: fmt.math)) } }
                cg.saveGState()
                if hover != nil { cg.setAlpha(0.25) }
                var lastY = -99.0
                for h in 1..<24 {
                    let y = g.yPos(h * 60)
                    if y - lastY < 20 { continue }
                    lastY = y
                    if let nm = nowMinute, abs(h * 60 - nm) <= 20 { continue }
                    let s = TextCache.gutter(fmt, minutes: h * 60)
                    let w = TextCache.line(s, .hour).width
                    EventPainter.text(cg, s, .hour, x: right - 8 - w, top: y - 7, box: 14, color: ink.hourLabel)
                    if let s = secondText(h * 60, day) { EventPainter.text(cg, s, .hour, x: secondRight - TextCache.line(s, .hour).width, top: y - 7, box: 14, color: ink.fg3) }
                }
                cg.restoreGState()
                if let ny = nowY, ![anchor, hover].contains(where: { $0.map { abs(g.yPos($0) - ny) < 17 } ?? false }) {
                    pill(cg, nowText, .hourBold, y: ny, right: right - 4, fill: ink.live, color: ink.onLive)
                    if let s = nowThere.map({ fmt.secondGutter(minutes: $0) }) { EventPainter.text(cg, s, .hourBold, x: secondRight - TextCache.line(s, .hourBold).width, top: ny - 8, box: 16, color: ink.fg) }
                }
                for m in [anchor, hover].compactMap({ $0 }) {
                    pill(cg, TextCache.gutter(fmt, minutes: m), .hour, y: g.yPos(m), right: right - 4, fill: ink.bg3, color: ink.fg)
                    if let s = secondText(m, pointed) { pill(cg, s, .hour, y: g.yPos(m), right: secondRight + 5, fill: ink.bg3, color: ink.fg) }
                }
            }
        }
        .allowsHitTesting(false)
    }

    @MainActor
    /// `.gut .now`: 16 pt tall, 5 pt either side, radius 4, centred on the line.
    private func pill(_ cg: CGContext, _ s: String, _ kind: TextCache.Kind, y: Double, right: Double, fill: CGColor, color: CGColor) {
        let w = TextCache.line(s, kind).width + 10
        let r = CGRect(x: right - w, y: y - 8, width: w, height: 16)
        cg.addPath(EventPainter.roundedPath(r, Radius.mark)); cg.setFillColor(fill); cg.fillPath()
        EventPainter.text(cg, s, kind, x: r.minX + 5, top: r.minY, box: 16, color: color)
    }
}

/// Single gesture surface for the whole grid. The gesture only forwards points to the model.
private struct GridGestureLayer: View {
    @Environment(AppModel.self) private var model
    let g: GridGeometry
    @State private var down = false

    var body: some View {
        Color.clear
            .frame(width: CGFloat(g.dayWidth) * CGFloat(g.dayCount), height: CGFloat(g.totalHeight))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { v in
                    if !down {
                        down = true
                        model.gridGeometry = g
                        model.gridMouseDown(v.startLocation, clickCount: NSApp.currentEvent?.clickCount ?? 1)
                    }
                    model.gridMouseDragged(v.location)
                }
                .onEnded { v in
                    down = false
                    model.gridMouseUp(v.location)
                })
            .overlay(RightClickMenu { model.gridMenu(at: $0) })
            .onContinuousHover { phase in
                let pointer = model.gridState.pointer
                switch phase {
                case .active(let p):
                    guard model.press == nil else { return }
                    switch model.hitTest(p) {
                    case .event(let id, _, _, _, let edge)?:
                        if edge != nil { NSCursor.resizeUpDown.set() } else { NSCursor.arrow.set() }
                        if pointer.hoveredEventID != id { pointer.hoveredEventID = id }
                        if pointer.minute != nil { pointer.minute = nil }
                    case .empty(let d, let m)?:
                        NSCursor.arrow.set()
                        if pointer.hoveredEventID != nil { pointer.hoveredEventID = nil }
                        let snap: Int? = model.draftEventID == nil ? g.snapped(m) : nil
                        if pointer.day != d { pointer.day = d }
                        if pointer.minute != snap { pointer.minute = snap }
                    case nil: break
                    }
                case .ended:
                    NSCursor.arrow.set()
                    if model.press == nil { pointer.minute = nil }
                    pointer.hoveredEventID = nil
                }
            }
    }
}

/// The hour gutter is the zoom handle: drag down for taller hours, up for shorter; double-click fits the period again.
private struct GutterZoomHandle: View {
    @Environment(AppModel.self) private var model
    @State private var down = false

    var body: some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { v in
                    if !down {
                        down = true
                        if (NSApp.currentEvent?.clickCount ?? 1) >= 2 { model.fitHourScale(); return }
                        model.gutterZoomBegan(y: Double(v.startLocation.y))
                    }
                    model.gutterZoomChanged(y: Double(v.location.y))
                }
                .onEnded { _ in
                    down = false
                    model.gutterZoomEnded()
                })
            .onContinuousHover { phase in
                if case .active = phase { NSCursor.resizeUpDown.set() } else { NSCursor.arrow.set() }
            }
            .help("Drag to change the hour height. Double-click to fit the week again.")
    }
}

/// An empty period says so, and says how to fill it.
private struct GridEmptyState: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if !model.services.google.accounts.contains(where: \.gotNothing) && !model.gridScroll.moving && model.layout.timedCount == 0 && model.layout.allDay.placements.isEmpty && model.dragPreview == nil {
            GeometryReader { geo in
                VStack(spacing: 6) {
                    Text(model.dayCount == 1 ? "Nothing on this day" : model.viewMode == .week ? "Nothing this week" : "Nothing on these days").font(.title15).tracking(TypeTrack.title).foregroundStyle(Theme.fg)
                    HStack(spacing: 5) {
                        Text("Drag on the grid, or press")
                        Keycap(text: "C")
                        Text("for a new event.")
                    }
                    .font(.text).foregroundStyle(Theme.fg3)
                }
                .padding(.leading, model.gutterWidth)
                .frame(width: geo.size.width)
                .offset(y: geo.size.height * 0.3)
            }
            .allowsHitTesting(false)
        }
    }
}

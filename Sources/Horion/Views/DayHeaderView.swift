import SwiftUI
import AppKit
import HorionKit

/// Inline day header ("Tue 3"), one Canvas (mockup-v11 `.dh`): 32 pt, the weekday in line with the titles under it, 6 pt before the date.
/// Weekdays are 12 / 500 fg3 (400 in Paper), dates 12 / 500 fg1 (fg2 before today); today's weekday is fg1 and its date sits on
/// an fg1 pill (bg text, 600, 18 pt high, at least 20 wide). Hover only brightens the text. A click starts an all-day event on that
/// day (mockup-v19 round 3).
struct DayHeaderView: View {
    static let height: CGFloat = Dim.dayHeaderHeight
    /// The weekday starts where the titles of the events under it start.
    static func textInset(column w: CGFloat) -> CGFloat {
        AllDayView.left + EventPainter.textInset(width: w - AllDayView.left - GridGeometry.gapRight - CGFloat(GridGeometry.createStrip(Double(w - 1))))
    }
    static let gap: CGFloat = 6
    /// Today's date pill: 18 high, the numeral plus 5 either side, at least 20 wide, centred in the header.
    static func todayPill(x: CGFloat, numeralWidth: CGFloat, height: CGFloat) -> CGRect {
        let w = max(20, numeralWidth + 10)
        return CGRect(x: x, y: (height - 18) / 2, width: w, height: 18)
    }
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var hover: Int?
    @State private var dragAnchor: Date?

    var body: some View {
        let dark = scheme == .dark
        GeometryReader { geo in
            let dw = max(1, geo.size.width / CGFloat(model.dayCount))
            StripCells(length: dw) { [hover] in DayHeaderCell(column: $0, width: dw, dark: dark, hot: hover == $0) }
                .frame(width: geo.size.width, height: Self.height, alignment: .topLeading)
                .clipped()
                .contentShape(Rectangle())
                .overlay(RightClickMenu { p in model.emptyMenu(at: model.stripDay(atX: p.x, width: dw), allDay: true) })
                .onContinuousHover { phase in
                    var over: Int?
                    if case .active(let p) = phase { over = model.stripColumn(atX: p.x, width: dw) }
                    if hover != over { hover = over }
                }
                .onChange(of: model.gridScroll.moving) { _, moving in if moving { hover = nil } }
                .gesture(DragGesture(minimumDistance: 4).onChanged { v in
                    // Dragging across the dates makes one all-day event over those days, like a drag in the all-day lane.
                    let anchor = dragAnchor ?? model.stripDay(atX: v.startLocation.x, width: dw)
                    model.dragAllDay(anchor: anchor, to: model.stripDay(atX: v.location.x, width: dw), begin: dragAnchor == nil)
                    dragAnchor = anchor
                }.onEnded { _ in dragAnchor = nil }
                .exclusively(before: SpatialTapGesture(count: 1).onEnded { v in
                    model.createAllDay(on: model.stripDay(atX: v.location.x, width: dw))
                }))
                .help(hover.map { "New all-day event on \(model.fmt.inspectorDate(model.strip.day(at: $0)))" } ?? "")
        }
        .padding(.leading, model.gutterWidth)
        .overlay(alignment: .leading) { if let z = model.secondZone { ZoneNames(second: z) } }
        .frame(height: Self.height)
    }
}

/// The short names of the two time zones, each over its hours.
private struct ZoneNames: View {
    @Environment(AppModel.self) private var model
    let second: SecondZone
    var body: some View {
        let noon = model.math.date(on: model.gutterDay, minutes: 720)
        HStack(spacing: 0) {
            Text(SecondZone.shortName(second.zone, at: noon)).foregroundStyle(Theme.fg3).frame(width: model.secondGutterWidth, alignment: .trailing)
            Text(SecondZone.shortName(model.math.timeZone, at: noon)).foregroundStyle(Theme.fg2).frame(width: Theme.gutterWidth - 8, alignment: .trailing)
        }
        .font(.small).lineLimit(1).minimumScaleFactor(0.8)
    }
}

/// One date of the header. The first of a month carries the month: "Thu Oct 1".
private struct DayHeaderCell: View {
    @Environment(AppModel.self) private var model
    let column: Int
    let width: CGFloat
    let dark: Bool
    let hot: Bool

    var body: some View {
        let d = model.strip.day(at: column), math = model.math, fmt = model.fmt
        let today = math.isSameDay(d, model.now), past = !today && d < model.now, first = math.day(d) == 1
        Canvas { ctx, size in
            let ink = EventPainter.Ink.of(dark)
            ctx.withCGContext { cg in
                // The today column's tint and the line at the start of a month run through from the header to the last hour.
                DayTile.ground(cg, size: size, today: model.isTinted(d), firstOfMonth: first, ink: ink)
                let x = DayHeaderView.textInset(column: size.width)
                let weekday = fmt.weekdayShort(d)
                var nx = x
                // A narrow column has no room for weekday, month and date: the first then reads "Oct 1".
                if !first || x + TextCache.line("\(weekday) \(fmt.monthShort(d)) 1", .headerNumToday).width + 2 * DayHeaderView.gap < size.width {
                    nx += EventPainter.text(cg, weekday, .header, x: x, top: 0, box: size.height, color: today || hot ? ink.fg : ink.fg2) + DayHeaderView.gap
                }
                let num = "\(math.day(d))"
                if first {
                    nx += EventPainter.text(cg, fmt.monthShort(d), .headerNumToday, x: nx, top: 0, box: size.height, color: ink.fg) + (today ? DayHeaderView.gap : 4)
                }
                if today {
                    let nw = TextCache.line(num, .headerNumToday).width
                    let pill = DayHeaderView.todayPill(x: nx, numeralWidth: nw, height: size.height)
                    cg.addPath(EventPainter.roundedPath(pill, Radius.small)); cg.setFillColor(ink.act); cg.fillPath()
                    EventPainter.text(cg, num, .headerNumToday, x: pill.minX + (pill.width - nw) / 2, top: pill.minY, box: pill.height, color: ink.onAct)
                } else {
                    EventPainter.text(cg, num, first ? .headerNumToday : .headerNum, x: nx, top: 0, box: size.height, color: past && !hot ? ink.fg2 : ink.fg)
                }
            }
        }
        .frame(width: width, height: DayHeaderView.height)
    }
}

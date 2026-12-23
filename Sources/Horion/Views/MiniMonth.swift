import SwiftUI
import HorionKit

/// The small month at the foot of the column: the title with ‹ ›, the weekday letters and always six rows of days, so nothing
/// above it moves when the month changes. The days on screen in the calendar lie on one band; today is the filled day. With week
/// numbers on, a column of ISO week numbers opens that week.
struct MiniMonth: View {
    @Environment(AppModel.self) private var model
    /// The cell under the pointer: after another month came in, it stands for another day.
    @State private var hover: Int?
    @State private var hoverWeek: Date?
    /// Day cell height and the gap between the rows.
    static let cell: CGFloat = 24
    static let rowGap: CGFloat = 2
    /// Today's and the hovered day's fill: narrower than the day's seventh of the width.
    static let mark: CGFloat = 28
    static let pitch: CGFloat = cell + rowGap
    static let titleRow: CGFloat = Dim.row
    static let weekdayRow: CGFloat = 18
    /// The week-number column.
    static let weekColumn: CGFloat = 20

    static let height: CGFloat = titleRow + weekdayRow + 6 * pitch
    static let width: CGFloat = PanelMetrics.width - 2 * ColumnDim.pad

    var body: some View {
        let math = model.math
        let month = model.miniMonth
        let grid = math.monthGrid(for: month)
        let weeks = model.settings.showWeekNumbers
        let lead = weeks ? Self.weekColumn : 0
        let first = math.calendar.firstWeekday
        let hoverDay = hover.map { grid[$0 / 7][$0 % 7] }
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                Button { model.miniMonth = math.startOfMonth(model.visibleStart) } label: {
                    (Text(verbatim: model.fmt.monthLong(month)).font(.textMedium).tracking(TypeTrack.text).foregroundColor(Theme.fg)
                     + Text(verbatim: " " + String(math.year(month))).font(.textTab).tracking(TypeTrack.text).foregroundColor(Theme.fg3))
                        .padding(.leading, Space.s).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Back to the visible \(model.viewMode.title.lowercased())")
                ChromeIconButton(icon: .left, small: true, rail: true, help: "Previous month") { model.stepMiniMonth(-1) }
                ChromeIconButton(icon: .right, small: true, rail: true, help: "Next month") { model.stepMiniMonth(1) }
            }
            .frame(height: Self.titleRow)

            HStack(spacing: 0) {
                if weeks { Color.clear.frame(width: Self.weekColumn) }
                ForEach(0..<7, id: \.self) { i in
                    Text(String(Fmt.weekdayShort[(first - 1 + i) % 7].prefix(1)))
                        .font(.small).tracking(TypeTrack.small).foregroundStyle(Theme.fg3).frame(maxWidth: .infinity)
                }
            }
            .frame(height: Self.weekdayRow)

            HStack(spacing: 0) {
                if weeks {
                    VStack(spacing: Self.rowGap) {
                        ForEach(grid.indices, id: \.self) { r in
                            let week = grid[r][0]
                            MiniWeekNumber(week: week, number: model.isoWeek(week), hovered: hoverWeek == week,
                                           action: { model.openWeek(week) },
                                           onHover: { hoverWeek = $0 ? week : (hoverWeek == week ? nil : hoverWeek) })
                                .equatable()
                        }
                    }
                    .padding(.top, Self.rowGap)
                }
                Color.clear.contentShape(Rectangle())
                    .onContinuousHover { phase in
                        var over: Int?
                        if case .active(let p) = phase { over = cell(at: p, leading: lead) }
                        if hover != over { hover = over }
                    }
                    .gesture(SpatialTapGesture().onEnded { v in let c = cell(at: v.location, leading: lead); model.go(to: grid[c / 7][c % 7]) })
                    .help(hoverDay.map { model.chromeDay($0, long: true) } ?? "")
                    // Built only when VoiceOver or a check asks: 42 real buttons cost more than the jump to another month.
                    .accessibilityElement(children: .contain).accessibilityChildren {
                        VStack(spacing: Self.rowGap) {
                            ForEach(grid, id: \.self) { week in
                                HStack(spacing: 0) {
                                    ForEach(week, id: \.self) { d in
                                        Button(String(math.day(d))) { model.go(to: d) }.accessibilityHint(model.chromeDay(d, long: true))
                                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    }
                                }
                            }
                        }
                    }
            }
            .frame(height: 6 * Self.pitch)
            .background(alignment: .topLeading) { MiniMonthMarks(grid: grid, hover: hover, leading: lead) }
            .overlay { MiniMonthInk(month: month, hover: hoverDay, leading: lead) }
        }
        // A fixed size keeps the rest of the window from re-measuring the mini month on every navigation.
        .frame(width: Self.width, height: Self.height)
    }

    /// The day under a point of the days' surface: row by row from 0.
    private func cell(at p: CGPoint, leading: CGFloat) -> Int {
        max(0, min(5, Int(p.y / Self.pitch))) * 7 + max(0, min(6, Int(p.x / (Self.width - leading) * 7)))
    }
}

extension AppModel {
    /// The days on screen; in month view the title says it already.
    var miniMonthBand: ClosedRange<Date>? { viewMode == .month ? nil : miniBand }
}

/// What lies under the numerals: the band of the days on screen, rounded at its ends, today's mark and the hover. The marks and the
/// numerals are the only parts that read the band.
private struct MiniMonthMarks: View {
    @Environment(AppModel.self) private var model
    let grid: [[Date]]
    let hover: Int?
    let leading: CGFloat

    var body: some View {
        let band = model.miniMonthBand, w = (MiniMonth.width - leading) / 7
        let days = grid.flatMap { $0 }, today = days.firstIndex { model.math.isSameDay($0, model.now) }
        ZStack(alignment: .topLeading) {
            ForEach(grid.indices, id: \.self) { r in
                let row = grid[r].indices.filter { band?.contains(grid[r][$0]) == true }
                // One day alone gets the shape of today's mark, not a piece of a band.
                let one = row.count == 1
                RoundedRectangle(cornerRadius: Radius.small).fill(Theme.selected)
                    .frame(width: one ? MiniMonth.mark : w * CGFloat(row.count), height: MiniMonth.cell)
                    .offset(x: leading + w * CGFloat(row.first ?? 0) + (one ? (w - MiniMonth.mark) / 2 : 0), y: CGFloat(r) * MiniMonth.pitch + MiniMonth.rowGap)
            }
            if let hover, hover != today { mark(hover, w, band?.contains(days[hover]) == true ? Theme.selectedHover : Theme.hoverRail).id(hover).transition(.opacity) }
            if let today { mark(today, w, Theme.act).id(today).transition(.opacity) }
        }
        .animation(Motion.fast, value: hover)
        .animation(Motion.base, value: band)
    }

    private func mark(_ cell: Int, _ w: CGFloat, _ color: Color) -> some View {
        RoundedRectangle(cornerRadius: Radius.small).fill(color).frame(width: MiniMonth.mark, height: MiniMonth.cell)
            .offset(x: leading + (CGFloat(cell % 7) + 0.5) * w - MiniMonth.mark / 2, y: CGFloat(cell / 7) * MiniMonth.pitch + MiniMonth.rowGap)
    }
}

/// `MiniMonthNumerals` with what it shows.
private struct MiniMonthInk: View {
    @Environment(AppModel.self) private var model
    let month: Date
    let hover: Date?
    let leading: CGFloat
    var body: some View {
        let math = model.math, band = model.miniMonthBand
        MiniMonthNumerals(phase: Double(MiniMonthNumerals.index(month, math)), month: month, today: math.startOfDay(model.now), band: band, hover: hover,
                          leading: leading, math: math)
            .equatable()
            .animation(Motion.base, value: band)
    }
}

/// The mini month's numerals in one Canvas, drawn as cached lines like all text of the grid: every step of the calendar moves the band
/// and with it the colour of some numerals. A view for each numeral would cost more than the days of the week.
/// `phase` is the month as a month index and is animatable: when the month changes inside an animation (the week band moving into
/// another month), the old and new numerals cross-fade the way the per-day views they replace faded out and in.
private struct MiniMonthNumerals: View, Equatable, Animatable {
    var phase: Double
    let month: Date
    let today: Date
    /// The days on screen and the hovered day: their numerals are fg1.
    let band: ClosedRange<Date>?
    let hover: Date?
    let leading: CGFloat
    let math: CalendarMath
    @Environment(\.displayScale) private var scale
    @Environment(\.colorScheme) private var scheme

    var animatableData: Double {
        get { phase }
        set { phase = newValue }
    }

    static func index(_ month: Date, _ math: CalendarMath) -> Int { math.year(month) * 12 + math.month(month) - 1 }

    static func == (a: Self, b: Self) -> Bool {
        a.phase == b.phase && a.month == b.month && a.today == b.today && a.band == b.band && a.hover == b.hover
            && a.leading == b.leading && a.math.calendar == b.math.calendar
    }

    /// The days of the month `offset` months from `month`, row by row: today's in the ink of its mark, text 1 on the band and under the
    /// pointer, text 2 in the month and text 3 outside it.
    private func cells(_ offset: Int, _ ink: EventPainter.Ink) -> [(text: String, today: Bool, color: CGColor)] {
        let m = math.addMonths(month, offset)
        return math.monthGrid(for: m).joined().map { d in
            let isToday = math.isSameDay(d, today)
            return (String(math.day(d)), isToday, isToday ? ink.onAct : band?.contains(d) == true || hover == d ? ink.fg : math.isSameMonth(d, m) ? ink.fg2 : ink.fg3)
        }
    }

    var body: some View {
        let scale = scale, ink = EventPainter.Ink.of(scheme == .dark)
        let target = Double(Self.index(month, math))
        let lo = phase.rounded(.down), f = phase - lo
        // Settled: the month itself. Mid-animation: the two months the phase lies between, each at its share of the fade.
        let layers = f < 1e-9 ? [(cells(Int(lo - target), ink), 1.0)] : [(cells(Int(lo - target), ink), 1 - f), (cells(Int(lo - target) + 1, ink), f)]
        Canvas { ctx, size in
            let cw = (size.width - leading) / 7
            func px(_ v: CGFloat) -> CGFloat { (v * scale).rounded() / scale }
            ctx.withCGContext { cg in
                cg.setShouldSmoothFonts(false)      // as thin as the SwiftUI text around it
                for (cells, opacity) in layers {
                    cg.setAlpha(opacity)
                    for (i, c) in cells.enumerated() {
                        let kind: TextCache.Kind = c.today ? .monthNumToday : .time
                        let x = leading + (CGFloat(i % 7) + 0.5) * cw - TextCache.line(c.text, kind).width / 2
                        EventPainter.text(cg, c.text, kind, x: px(x), top: CGFloat(i / 7) * MiniMonth.pitch + MiniMonth.rowGap, box: MiniMonth.cell, color: c.color)
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// The ISO week number left of a mini-month row; opens that week.
private struct MiniWeekNumber: View, Equatable {
    let week: Date
    let number: Int
    let hovered: Bool
    let action: () -> Void
    let onHover: (Bool) -> Void

    static func == (a: Self, b: Self) -> Bool { a.week == b.week && a.number == b.number && a.hovered == b.hovered }

    var body: some View {
        Button(action: action) {
            Text(verbatim: String(number)).font(.smallTab).tracking(TypeTrack.small)
                .foregroundStyle(hovered ? Theme.fg : Theme.fg3)
                .frame(width: MiniMonth.weekColumn, height: MiniMonth.cell)
                .background(RoundedRectangle(cornerRadius: Radius.small).fill(hovered ? Theme.hoverRail : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover(perform: onHover)
        .help("Week \(number)")
    }
}

import SwiftUI
import HorionKit

/// The small month at the foot of the column: the title with ‹ ›, the weekday letters and always six rows of days, so nothing
/// above it moves when the month changes. The days on screen in the calendar lie on one band; today is the filled day. With week
/// numbers on, a column of ISO week numbers opens that week.
struct MiniMonth: View {
    @Environment(AppModel.self) private var model
    @State private var hoverDay: Date?
    @State private var hoverWeek: Date?
    /// The grid on screen, read by the day buttons' actions when they run: the buttons are not re-rendered when only the month
    /// changes, so their closures must not capture the dates.
    @State private var shown = MiniMonthGrid()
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
        // The days on screen; in month view the title says it already.
        let band: ClosedRange<Date>? = model.viewMode == .month ? nil : model.visibleStart...max(model.visibleStart, model.visibleDays.last ?? model.visibleStart)
        let first = math.calendar.firstWeekday
        let now = model.now
        let shown = shown
        let _ = shown.grid = grid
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

            VStack(spacing: 0) {
                ForEach(grid.indices, id: \.self) { r in
                    let week = grid[r]
                    let banded = week.indices.filter { band?.contains(week[$0]) == true }
                    HStack(spacing: 0) {
                        if weeks {
                            MiniWeekNumber(week: week[0], number: model.isoWeek(week[0]), hovered: hoverWeek == week[0],
                                           action: { model.openWeek(week[0]) },
                                           onHover: { hoverWeek = $0 ? week[0] : (hoverWeek == week[0] ? nil : hoverWeek) })
                                .equatable()
                        }
                        // Cells keep their place (identity by column) when the month changes: they update instead of being rebuilt.
                        HStack(spacing: 0) {
                            ForEach(0..<7, id: \.self) { c in
                                let d = week[c]
                                MiniDay(today: math.isSameDay(d, now), hovered: hoverDay == d, banded: banded.contains(c),
                                        action: { model.go(to: shown.grid[r][c]) },
                                        onHover: { on in
                                            let d = shown.grid[r][c]
                                            hoverDay = on ? d : (hoverDay == d ? nil : hoverDay)
                                        })
                                    .equatable()
                                    .accessibilityLabel(String(math.day(d)))   // the numeral, which the canvas draws
                                    .help(model.chromeDay(d, long: true))
                            }
                        }
                        // The days on screen lie on one band, rounded at its ends.
                        .background {
                            GeometryReader { g in
                                // One day alone gets the shape of today's mark, not a piece of a band.
                                let w = g.size.width / 7, n = CGFloat(banded.count), one = banded.count == 1
                                RoundedRectangle(cornerRadius: Radius.small).fill(Theme.selected)
                                    .frame(width: one ? Self.mark : w * n)
                                    .offset(x: w * CGFloat(banded.first ?? 0) + (one ? (w - Self.mark) / 2 : 0))
                            }
                        }
                    }
                    .frame(height: Self.cell)
                    .padding(.top, Self.rowGap)
                }
            }
            .overlay {
                MiniMonthNumerals(phase: Double(MiniMonthNumerals.index(month, math)), month: month, today: math.startOfDay(now),
                                  band: band, hover: hoverDay, leading: lead, math: math)
                    .equatable()
            }
        }
        // A fixed size keeps the rest of the window from re-measuring the mini month on every navigation.
        .frame(width: Self.width, height: Self.height)
        .animation(Motion.base, value: band)
    }
}

/// One mini-month day: the hover and today marks, the button (its tooltip is set by `MiniMonth`). The numeral
/// is drawn by `MiniMonthNumerals`. Equatable on what it shows, so neither a week step nor a month change re-renders 42 buttons.
private struct MiniDay: View, Equatable {
    let today: Bool
    let hovered: Bool
    /// On the band: hover is fitted on it, not on the window.
    var banded = false
    let action: () -> Void
    let onHover: (Bool) -> Void

    static func == (a: Self, b: Self) -> Bool { a.today == b.today && a.hovered == b.hovered && a.banded == b.banded }

    var body: some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: Radius.small)
                .fill(today ? Theme.act : hovered ? (banded ? Theme.selectedHover : Theme.hoverRail) : .clear)
                .frame(width: MiniMonth.mark, height: MiniMonth.cell).frame(maxWidth: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover(perform: onHover)
        .animation(Motion.fast, value: hovered)
    }
}

/// See `MiniMonth.shown`.
private final class MiniMonthGrid {
    var grid: [[Date]] = []
}

/// The mini month's numerals in one Canvas. Each numeral is a `Text` symbol (1 to 31 in fg2, fg3 and fg1, today's in 600), laid
/// out once and reused, so a month change redraws one canvas instead of re-resolving 42 texts.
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

    var animatableData: Double {
        get { phase }
        set { phase = newValue }
    }

    static func index(_ month: Date, _ math: CalendarMath) -> Int { math.year(month) * 12 + math.month(month) - 1 }

    static func == (a: Self, b: Self) -> Bool {
        a.phase == b.phase && a.month == b.month && a.today == b.today && a.band == b.band && a.hover == b.hover
            && a.leading == b.leading && a.math.calendar == b.math.calendar
    }

    /// Symbol ids of the visible cells of the month `offset` months from `month`, row by row: the day (fg2), plus 100 outside the
    /// month (fg3), 300 on the band or under the pointer (fg1), or 200 for today.
    private func cells(_ offset: Int) -> [Int] {
        let m = math.addMonths(month, offset)
        let grid = math.monthGrid(for: m)
        return grid.indices.flatMap { r in
            grid[r].map { d in
                let n = math.day(d)
                if math.isSameDay(d, today) { return 200 + n }
                if band?.contains(d) == true || hover == d { return 300 + n }
                return math.isSameMonth(d, m) ? n : 100 + n
            }
        }
    }

    var body: some View {
        let scale = scale
        let target = Double(Self.index(month, math))
        let lo = phase.rounded(.down), f = phase - lo
        // Settled: the month itself. Mid-animation: the two months the phase lies between, each at its share of the fade.
        let layers: [([Int], Double)] = f < 1e-9 ? [(cells(Int(lo - target)), 1)] : [(cells(Int(lo - target)), 1 - f), (cells(Int(lo - target) + 1), f)]
        let todayNumber = math.day(today)
        Canvas { ctx, size in
            let cw = (size.width - leading) / 7
            func px(_ v: CGFloat) -> CGFloat { (v * scale).rounded() / scale }
            for (codes, opacity) in layers {
                if opacity < 1 { ctx.opacity = opacity }
                for (i, code) in codes.enumerated() {
                    guard let sym = ctx.resolveSymbol(id: code) else { continue }
                    let x = leading + (CGFloat(i % 7) + 0.5) * cw, y = CGFloat(i / 7) * MiniMonth.pitch + MiniMonth.rowGap + MiniMonth.cell / 2
                    ctx.draw(sym, at: CGPoint(x: px(x), y: px(y)), anchor: .center)
                }
            }
        } symbols: {
            ForEach(1...31, id: \.self) { n in numeral(n, today: false, color: Theme.fg2).tag(n) }
            ForEach(101...131, id: \.self) { code in numeral(code - 100, today: false, color: Theme.fg3).tag(code) }
            ForEach(301...331, id: \.self) { code in numeral(code - 300, today: false, color: Theme.fg).tag(code) }
            numeral(todayNumber, today: true, color: Theme.onAct).tag(200 + todayNumber)
        }
        .allowsHitTesting(false)
    }

    private func numeral(_ n: Int, today: Bool, color: Color) -> some View {
        Text(verbatim: String(n)).font((today ? .smallTabSemibold : .smallTab)).tracking(TypeTrack.small).foregroundStyle(color)
            .frame(width: 26, height: MiniMonth.cell)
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

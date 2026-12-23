import SwiftUI
import HorionKit

/// Metrics of the header, which sits inside the calendar sheet.
enum ChromeDim {
    static let headerHeight: CGFloat = Dim.toolbarHeight
    /// Window edge to sheet, and sheet to column.
    static let gap: CGFloat = Dim.sheetGap
    /// The close button's left edge and the three buttons' centre, from the window's top left (`WindowChrome`).
    static let lightsX: CGFloat = 20
    static let lightsY: CGFloat = gap + headerHeight / 2
    /// Header inset for the traffic lights: 60 pt of buttons and 16 after them.
    static let headerLeading: CGFloat = lightsX - gap + 76
    static let headerLeadingFullScreen: CGFloat = 16
    static let headerTrailing: CGFloat = 10
    /// Below this window width the column lies over the sheet instead of beside it.
    static let columnBeside: CGFloat = 980
    static let minWindow = CGSize(width: 900, height: 600)
}

/// The calendar sheet: header, day header, all-day lane and grid (or the month) on one rounded surface.
struct CenterView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.sheet, style: .continuous)
        VStack(spacing: 0) {
            ToolbarView().frame(height: ChromeDim.headerHeight)
            if model.authState != .authorized {
                AccessEmptyState()
            } else if model.viewMode == .month {
                MonthView().offset(x: -model.gridState.monthShift).animation(Motion.column, value: model.gridState.monthShift).clipped()
            } else {
                WeekView()
            }
        }
        .background(Theme.sheet)
        .shade(.sheet)
        .onGeometryChange(for: Double.self) { [gutter = model.gutterWidth] in Double($0.size.width - gutter) } action: { model.setGridWidth($0) }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.raisedEdge, lineWidth: 0.5))
        // in a narrow window the column lies over the sheet: the message stays beside it
        .overlay(alignment: .bottom) {
            ToastHost(yieldsToSheet: true).padding(.trailing, model.chromeState.narrow && model.rightColumnVisible ? PanelMetrics.width : 0)
        }
    }
}

/// The header: the title after the traffic lights; on the right the view switch, ‹ Today ›, search while the column is closed, and
/// the button that opens and closes the column.
struct ToolbarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let open = model.rightColumnVisible
        HStack(spacing: Space.s) {
            HeaderTitle()
            ForEach(model.shownTeammates) { MateChip(mate: $0).fixedSize() }
            Spacer(minLength: 0)
            // In a narrow window the open column lies here: nothing sticks out beside it.
            if !(open && model.chromeState.narrow) {
                ViewTabs()
                PeriodButtons()
                HStack(spacing: 2) {
                    if !open && model.syncNote == .behind {
                        IconButton(icon: .warn, name: "A calendar account is not up to date") { model.rightColumnVisible = true; model.openCalendars() }
                    }
                    if !open { IconButton(icon: .search, name: "Search events  /") { model.focusColumnSearch() } }
                    IconButton(icon: .sideRight, name: "\(open ? "Hide" : "Show") the column  \u{2318}B") { model.toggleRightColumn() }
                }
            }
        }
        .padding(.leading, model.chromeState.fullScreen ? ChromeDim.headerLeadingFullScreen : ChromeDim.headerLeading)
        .padding(.trailing, ChromeDim.headerTrailing)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

/// ‹ Today › as one control.
struct PeriodButtons: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let unit = model.viewMode.baseMode == model.viewMode ? model.viewMode.title.lowercased() : "\(model.dayCount) days"
        HStack(spacing: 2) {
            IconButton(icon: .left, name: "Previous \(unit)  K", small: true) { model.previous() }
            TodayButton()
            IconButton(icon: .right, name: "Next \(unit)  J", small: true) { model.next() }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: Radius.control).fill(ShadeColors.of(.sheet).button))
        .overlay(RoundedRectangle(cornerRadius: Radius.control).strokeBorder(Theme.raisedEdge, lineWidth: 0.5))
        .shade(.raised)
        .fixedSize()
    }
}

struct TodayButton: View {
    @Environment(AppModel.self) private var model
    @State private var hover = false
    @Environment(\.hoverWash) private var wash
    var body: some View {
        Button { model.goToToday() } label: {
            Text("Today").font(.textMedium).tracking(TypeTrack.text).foregroundStyle(hover ? Theme.fg : Theme.fg2)
                .padding(.horizontal, Space.s).frame(height: Dim.segment)
                .background(RoundedRectangle(cornerRadius: Radius.small).fill(hover ? wash : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.97))
        .onHover { hover = $0 }
        .animation(Motion.fast, value: hover)
        .help("Go to today  T")
    }
}

/// `.hdr h2`: 15 / 600 fg1 with the year in 400 fg2, line 24. In week and day view its tooltip is the ISO week.
struct HeaderTitle: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let t = model.chromeTitle
        (Text(t.main).font(.title15).tracking(TypeTrack.title).foregroundColor(Theme.fg)
         + Text(" " + t.year).font(.title15Light).tracking(TypeTrack.title).foregroundColor(Theme.fg2))
            .lineLimit(1).fixedSize()
            .frame(height: 24)
            // The mockup's 21 pt line box sits at y 13.5 and Chrome snaps it to 14: half a point below SwiftUI's centring.
            .offset(y: 0.5)
            .help(model.viewMode != .month && model.authState == .authorized ? model.weekLabel : "")
            .id(model.headerTitleKey)
            .transition(.opacity)
            .animation(Motion.base, value: model.headerTitleKey)
    }
}

extension AppModel {
    var headerTitleKey: String { chromeTitle.main + chromeTitle.year }
}

/// The overlaid teammate: striped swatch in their colour, "with Maya Sterling", × removes the overlay.
struct MateChip: View {
    @Environment(AppModel.self) private var model
    let mate: Teammate
    @State private var hover = false
    var body: some View {
        let c = Theme.calendarMark(model.teammateColor(mate.email))
        Button { model.toggleMate(mate) } label: {
            HStack(spacing: 6) {
                ZStack {
                    Canvas { ctx, size in
                        var p = Path()
                        var x: CGFloat = -size.height
                        while x < size.width { p.move(to: CGPoint(x: x, y: size.height)); p.addLine(to: CGPoint(x: x + size.height, y: 0)); x += 4 }
                        ctx.stroke(p, with: .color(c.opacity(0.45)), lineWidth: 1.4)
                    }
                    RoundedRectangle(cornerRadius: Radius.swatch).strokeBorder(c, lineWidth: 1)
                }
                .frame(width: 10, height: 10).clipShape(RoundedRectangle(cornerRadius: Radius.swatch))
                Text("with \(mate.name)").font(.textMedium).lineLimit(1)
                PanelIcon(name: .x)
            }
            .buttonFace(.secondary, hot: hover)
        }
        .buttonStyle(PressStyle(scale: 0.97))
        .onHover { hover = $0 }
        .animation(Motion.fast, value: hover)
        .help("Hide \(mate.name)\u{2019}s calendar")
    }
}

/// Day / Week / Month: the one `Segmented`.
struct ViewTabs: View {
    @Environment(AppModel.self) private var model
    static let modes: [(ViewMode, String, String)] = [(.day, "Day", "D"), (.week, "Week", "W"), (.month, "Month", "M")]
    var body: some View {
        Segmented(options: Self.modes.map { ($0.0, $0.1) }, selection: model.viewMode.baseMode,
                  helps: Self.modes.map { "\($0.1) view  \($0.2)" }) { model.setMode($0) }
    }
}

extension ViewMode {
    /// Custom N-day ranges map onto Week in the view switch.
    var baseMode: ViewMode { if case .custom = self { return .week }; return self }
}

// MARK: The calendar sheet (HORION-70)

extension Motion {
    /// The column opening and closing.
    static var column: Animation? { reduced ? nil : .spring(response: 0.32, dampingFraction: 1) }
}

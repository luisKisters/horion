import SwiftUI
import HorionKit

/// The start of the grid cursor in the hour gutter. The outline is on the cursor's day (`DayTile`).
struct GridCursorPill: View {
    @Environment(AppModel.self) private var model
    let g: GridGeometry
    static let line: CGFloat = 1.5

    var body: some View {
        if let c = model.visibleCursor, model.press?.dragging != true {
            let y = g.yPos(c.start)
            // next to the now pill it would cover it, and that says about the same time
            let now = model.isCurrentPeriodToday ? g.yPos(model.math.minutesSinceMidnight(model.now)) : nil
            if now.map({ abs($0 - y) >= 17 }) != false { pill(c, y: y) }
        }
    }

    private func pill(_ c: GridCursor, y: Double) -> some View {
        Text(model.fmt.time(model.math.date(on: c.day, minutes: c.start))).font(.smallTab).foregroundStyle(Theme.fg)
            .padding(.horizontal, 5).frame(height: 16)
            .background(RoundedRectangle(cornerRadius: Radius.mark).fill(Theme.chip))
            .frame(width: Theme.gutterWidth - 4, alignment: .trailing)
            .offset(y: y - 8)
            .allowsHitTesting(false)
    }
}

/// The cursor in month view: an outline around the day, on the row of its week.
struct MonthCursorView: View {
    @Environment(AppModel.self) private var model
    let week: Date
    let cell: CGSize

    var body: some View {
        if let c = model.visibleCursor, model.press?.dragging != true, case let i = model.math.daysBetween(week, c.day), 0..<7 ~= i {
            RoundedRectangle(cornerRadius: Radius.row).strokeBorder(Theme.fg.opacity(0.6), lineWidth: GridCursorPill.line)
                .frame(width: cell.width - 4, height: cell.height - 4)
                .offset(x: CGFloat(i) * cell.width + 2, y: 2)
                .allowsHitTesting(false)
        }
    }
}

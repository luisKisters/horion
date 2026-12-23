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
            .background(RoundedRectangle(cornerRadius: Radius.nowPill).fill(Theme.bg3))
            .frame(width: Theme.gutterWidth - 4, alignment: .trailing)
            .offset(y: y - 8)
            .allowsHitTesting(false)
    }
}

/// The cursor in month view: an outline around the day.
struct MonthCursorView: View {
    @Environment(AppModel.self) private var model
    let cell: CGSize

    var body: some View {
        if let c = model.visibleCursor, let i = model.visibleDays.firstIndex(where: { model.math.isSameDay($0, c.day) }) {
            RoundedRectangle(cornerRadius: Radius.row).strokeBorder(Theme.fg.opacity(0.6), lineWidth: GridCursorPill.line)
                .frame(width: cell.width - 4, height: cell.height - 4)
                .offset(x: CGFloat(i % 7) * cell.width + 2, y: CGFloat(i / 7) * cell.height + 2)
                .allowsHitTesting(false)
        }
    }
}

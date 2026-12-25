import Foundation
import HorionKit

/// 2 to 9 days side by side (`ViewMode.custom`).
extension AppModel {
    /// Today's column has a tint, unless it is the only one.
    func isTinted(_ day: Date) -> Bool { dayCount > 1 && math.isSameDay(day, now) }

    /// The days the period has columns for: the chosen number, or fewer in a narrow window.
    var daysShown: Int { if case .custom = viewMode { DayRoom.days(viewMode.dayCount, in: gridState.width) } else { viewMode.dayCount } }

    /// Starts with the open event's day or the day under the cursor. Without either: with today, or with the first day on screen when
    /// the reader is somewhere else.
    func showDays(_ n: Int) {
        guard viewMode != .custom(n) else { return }
        if selectedEvent == nil && visibleCursor == nil { lead(from: isCurrentPeriodToday ? math.startOfDay(now) : visibleStart) }
        gridState.daysHome = nil
        setMode(.custom(n))
    }

    /// The room for days changed: the window, or the column that opened. The open event stays in sight; when the room comes back the
    /// days stand as before.
    func setGridWidth(_ w: Double) {
        let before = daysShown
        gridState.width = w
        let n = daysShown, start = visibleStart
        guard n != before else { return }
        let home = gridState.daysHome.flatMap { $0.shown == start ? $0.start : nil } ?? start
        var first = n > before ? home : start
        if let d = selectedEvent?.start ?? visibleCursor?.day, visibleDays.contains(where: { math.isSameDay($0, d) }) {
            first = strip.day(at: max(strip.index(of: home), strip.index(of: d) - n + 1))
        }
        gridState.daysHome = first == home ? nil : DaysHome(start: home, shown: first)
        lead(from: first)
        reload(moved: true)
        if gridState.room?.shown == start { gridState.room?.shown = visibleStart }
    }
}

/// Where the days stood before a narrower window moved them.
struct DaysHome: Equatable {
    var start: Date
    var shown: Date
}

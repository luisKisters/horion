import AppKit
import HorionKit
@testable import Horion

/// Snapshot states of the GRID area on the demo week (views, appearance, hour height, creating by drag). `SnapshotStates.apply` falls
/// through to this for names it does not know.
@MainActor
enum SnapshotGrid {
    static let states = ["v11-week", "v11-week-paper", "calendars", "v11-right-hidden", "month", "month-more", "day", "light-week", "month-light", "create-drag", "week-numbers", "week-zoomed", "scrolled", "month-scrolled", "month-drag", "three-days", "nine-days", "all-day-pull"]
    /// States drawn in Paper: `HeadlessRunner` switches the window to light for them.
    static let paper: Set<String> = ["light-week", "month-light", "v11-week-paper"]

    /// Puts the model into the named state. Returns false for names this area does not define.
    static func apply(_ state: String, _ m: AppModel) -> Bool {
        switch state {
        // The mockup-v11 demo week (`--fixture v11`) as the locked mockup shows it at `?demo=1#tab=read&look=R&fs=1` (its demo
        // state has week numbers on in the mini month).
        case "v11-week": m.settings.showWeekNumbers = true; SnapshotV4.scroll(m, to: DemoDataV11.scroll)
        case "v11-week-paper": m.settings.appearance = .light; m.settings.showWeekNumbers = true; SnapshotV4.scroll(m, to: DemoDataV11.scroll)
        case "calendars": m.openCalendars(); SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        case "v11-right-hidden": m.settings.showWeekNumbers = true; m.toggleRightColumn(); SnapshotV4.scroll(m, to: DemoDataV11.scroll)
        case "month": m.setMode(.month)
        case "month-more":
            m.setMode(.month)
            after(0.05) { m.openDayList(DemoDataV4.math.addDays(DemoDataV4.weekStart, 5)) }
        case "day": m.setMode(.day); SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        case "light-week": m.settings.appearance = .light; SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        case "month-light": m.setMode(.month); m.settings.appearance = .light
        case "create-drag":
            // Thursday 14:15-15:35, mid-drag: free time between Lunch and Office hours.
            let g = m.gridGeometry
            let x = 3.5 * g.dayWidth
            m.gridMouseDown(CGPoint(x: x, y: g.yPos(14 * 60 + 15) + 2))
            m.gridMouseDragged(CGPoint(x: x, y: g.yPos(15 * 60 + 35)))
            SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        case "week-numbers": m.settings.showWeekNumbers = true; SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        // Swiped to the days around 1 October, between two days: the month line and an all-day title held at the edge.
        case "scrolled": m.gridScroll.drag(by: -2.4)
        case "month-scrolled": m.setMode(.month); m.gridScroll.drag(by: -2.6)
        case "month-drag":
            // Deep work of Monday 28 September, held over Thursday 8 October.
            m.setMode(.month)
            after(0.05) {
                let f = m.gridState.monthFrame, day = CGSize(width: f.width / 7, height: f.height / CGFloat(MonthLayout.rows))
                let row = m.monthLayout(DemoDataV4.weekStart, size: MonthLayout.rowSize(in: f.size))
                guard let it = row.items.first(where: { $0.event?.title == "Deep work" }) else { return }
                m.monthDragBegan(CGPoint(x: it.rect.midX, y: it.rect.midY))
                m.monthDragged(CGPoint(x: day.width * 3.5, y: day.height * 1.5), option: false)
            }
        case "week-zoomed": m.settings.hourHeight = 96; SnapshotV4.scroll(m, to: 12 * 96)
        case "three-days": m.showDays(3); SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        case "nine-days": m.showDays(9); SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        // The all-day event of Wednesday, its end held on Thursday.
        case "all-day-pull":
            let w = m.gridGeometry.dayWidth
            if let p = m.layout.allDay.placements.first(where: { $0.firstDay == 2 }) {
                m.laneDragBegan(id: p.id, at: CGPoint(x: 2.85 * w, y: -20), edge: .bottom)
                m.gridMouseDragged(CGPoint(x: 3.4 * w, y: -20))
            }
            SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        default: return false
        }
        return true
    }
}

import Testing
import Foundation
import HorionKit
@testable import Horion

/// HORION-41 (T1): a drag on the day the clocks go back (Berlin, Sun 25 Oct 2026) saves the time it shows.
@MainActor
@Suite("Drag on a clock-change day")
struct ClockChangeDragTests {
    @Test func dragAcrossTheRepeatedHourSavesTheDroppedTime() {
        let m = makeModel()
        m.go(to: m.math.date(year: 2026, month: 10, day: 25))
        m.gridGeometry = GridGeometry(dayWidth: 180, hourHeight: 48, dayCount: 7)
        let g = m.gridGeometry, x = 6.5 * g.dayWidth      // Sunday
        // Drag-create 01:00 to 01:30, save the draft, then move it down by two hours on the grid.
        m.gridMouseDown(CGPoint(x: x, y: g.yPos(60) + 2))
        m.gridMouseDragged(CGPoint(x: x, y: g.yPos(85)))
        m.gridMouseUp(CGPoint(x: x, y: g.yPos(85)))
        let id = m.selectedEvent!.id
        #expect(m.fmt.time(m.selectedEvent!.start) == "01:00")
        m.updateSelected { $0.title = "Night shift" }
        m.draftEventID = nil
        m.gridMouseDown(CGPoint(x: x, y: g.yPos(70)))
        m.gridMouseDragged(CGPoint(x: x, y: g.yPos(190)))
        #expect(m.dragPreview?.startMinute == 180)
        m.gridMouseUp(CGPoint(x: x, y: g.yPos(190)))
        let moved = m.event(id: id)!
        #expect(m.fmt.time(moved.start) == "03:00")   // elapsed time gave 02:00
        #expect(moved.end.timeIntervalSince(moved.start) == 30 * 60)
    }
}

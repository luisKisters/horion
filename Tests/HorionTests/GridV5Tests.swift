import Testing
import Foundation
import HorionKit
@testable import Horion

/// The v11 cascade in the grid (v5 H: nothing is folded into "+N" any more) and the all-day mix (two lanes, "+N more", expand).
@MainActor
@Suite("Grid: v11 cascade and all-day mix")
struct GridV5Tests {
    func model() -> AppModel {
        let m = makeModelV4()
        m.gridGeometry = GridGeometry(dayWidth: 118, hourHeight: 46, dayCount: 7)
        return m
    }

    @Test func expandedHeightIsAtMostFourAndAHalfLanes() {
        // Lanes of 22 pt chips + 2 pt, 3 pt above the first, 6 pt below the last.
        let three: CGFloat = 79, many: CGFloat = 115, content: CGFloat = 79   // 3 × 24 + 7, 4.5 × 24 + 7, 3 + 3 × 22 + 2 × 2 + 6
        #expect(AllDayView.expandedHeight(lanes: 3) == three)
        #expect(AllDayView.expandedHeight(lanes: 7) == many)
        #expect(AllDayView.contentHeight(rows: 3) == content)
        #expect(AllDayView.contentHeight(rows: 2) == 55)
    }

    // Review fixes

    @Test func aDraftInABusyEveningCascadesAndIsHit() {
        let m = model()
        let wed = m.math.addDays(DemoDataV4.weekStart, 2)
        let s = m.math.date(on: wed, minutes: 17 * 60 + 30)
        m.createEvent(start: s, end: s.addingTimeInterval(3600))
        let id = m.draftEventID!
        let p = m.layout.timed[2].first { $0.event.id == id }!
        #expect(p.placement.over)
        let r = m.gridGeometry.rect(for: p)
        if case .event(let hit, _, _, _, _)? = m.hitTest(CGPoint(x: r.midX, y: r.midY)) { #expect(hit == id) } else { Issue.record("the draft is not hit") }
    }

    @Test func theCreatePreviewLaysOutLikeTheSavedEvent() {
        let m = model()
        let g = m.gridGeometry
        let a = CGPoint(x: 0.3 * g.dayWidth, y: g.yPos(21 * 60) + 2), b = CGPoint(x: 0.3 * g.dayWidth, y: g.yPos(22 * 60))
        m.gridMouseDown(a)
        m.gridMouseDragged(b)
        let r = m.gridDay(m.visibleDays[0])
        let walkID = m.layout.timed[0].first { $0.event.title == "Evening walk" }!.id
        let previewWalk = r.events.first { $0.id == walkID }!.placement
        let ghost = r.ghost!.placement
        // 60 minutes, not a zero-length short item: the walk 30 minutes later cascades over it (a short ghost would sit beside it).
        #expect(ghost.drawEndMinute == 22 * 60 && ghost.width == 1
                && abs(previewWalk.left * g.blockWidth - OverlapV11.indentStep) < 1e-9)
        m.gridMouseUp(b)
        let saved = m.layout.timed[0].first { $0.event.id == m.draftEventID }!.placement
        let walk = m.layout.timed[0].first { $0.id == walkID }!.placement
        #expect(saved.left == ghost.left && saved.width == ghost.width && saved.level == ghost.level && saved.indent == ghost.indent)
        #expect(walk.left == previewWalk.left && walk.width == previewWalk.width)
    }

    @Test func theSelectedAllDayEventIsNeverFolded() {
        let m = model()
        let low = m.layout.allDay.placements.first { $0.lane >= 2 }!
        m.select(eventID: low.id)
        #expect(m.allDayFold == nil)
        m.deselect()
        #expect(m.allDayFold == 2)
    }
}

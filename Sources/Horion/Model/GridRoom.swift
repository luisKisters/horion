import AppKit
import HorionKit

/// In a narrow window the column lies over the calendar. What is open in it stays in sight: the calendar moves just far enough, and
/// back when nothing is open any more.
struct GridRoom: Equatable {
    /// Where the days stood before, and the first day since then. Scrolled away from there, they stay.
    var anchor: Date
    var leftAligned: Bool
    var mode: ViewMode
    var shown: Date
}

/// Everything the room depends on (`RootView` watches it).
struct RoomNeed: Equatable {
    var mode: ViewMode
    var width: Double
    var event: String?
    var day: Date?
}

extension AppModel {
    /// The open event, or the search result ↑↓ chose.
    private var eventInSight: CalendarEvent? { event(id: selectedEventID ?? searchPreviewID) }

    /// Nil: no column lies over the calendar.
    var roomNeed: RoomNeed? {
        guard chromeState.narrow, rightColumnVisible else { return nil }
        let e = eventInSight
        return RoomNeed(mode: viewMode, width: gridState.width, event: e?.id, day: e.map { math.startOfDay($0.start) })
    }

    /// A menu of the event, or the column of a narrow window, is over the calendar at `p` (window points, top-left origin): the wheel
    /// there is not for the days.
    func liesOverGrid(_ p: CGPoint, windowWidth: Double) -> Bool {
        panelMenus.open != nil && panelMenus.menuFrame.contains(p)
            || chromeState.narrow && rightColumnVisible && p.x >= windowWidth - Double(Dim.panelWidth + Dim.sheetGap)
    }

    /// Nothing moves under a pressed mouse button, as with the column itself (`borrowColumn`, `returnColumn`).
    func fitRoom() {
        let e = roomNeed != nil ? eventInSight : nil
        if mouseIsDown { after(e == nil ? NSEvent.doubleClickInterval : 0.05) { [weak self] in self?.fitRoom() }; return }
        if gridState.room?.mode != viewMode { gridState.room = nil }
        if viewMode != .month || e == nil { gridState.monthShift = 0 }
        guard let e else { return giveRoomBack() }
        if viewMode == .month { shiftMonth(for: e.start) } else { moveDays(for: e.start) }
    }

    /// The days move left by whole columns.
    private func moveDays(for day: Date) {
        let at = strip.index(of: day) - strip.index(of: visibleStart), n = stripCount
        let free = Int((gridState.width - Double(Dim.panelWidth)) / (gridState.width / Double(n)))
        guard at < n, at >= max(1, free) else { return }
        var room = gridState.room.flatMap { $0.shown == visibleStart ? $0 : nil }
            ?? GridRoom(anchor: anchor, leftAligned: leftAligned, mode: viewMode, shown: visibleStart)
        lead(from: strip.day(at: strip.index(of: visibleStart) + at + 1 - max(1, free)))
        gridScroll.steer()
        reload(moved: true)
        room.shown = visibleStart
        gridState.room = room
    }

    /// A month has no days to its right, so the whole sheet of days slides under the column.
    private func shiftMonth(for day: Date) {
        let width = gridState.width + Double(Theme.gutterWidth), free = width - Double(Dim.panelWidth)
        let left = Double(math.daysBetween(math.startOfWeek(day), day)) * width / 7, right = left + width / 7
        guard left < gridState.monthShift || right > gridState.monthShift + free else { return }
        gridState.monthShift = max(0, right - free)
    }

    private func giveRoomBack() {
        guard let room = gridState.room else { return }
        gridState.room = nil
        guard room.shown == visibleStart else { return }
        anchor = room.anchor
        leftAligned = room.leftAligned
        gridScroll.steer()
        reload(moved: true)
    }
}

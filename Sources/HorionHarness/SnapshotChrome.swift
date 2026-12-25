import AppKit
import HorionKit
@testable import Horion

/// Snapshot states of the CHROME area. `SnapshotStates.apply` falls through to this for names it does not know.
@MainActor
enum SnapshotChrome {
    /// States of this area. "v4-search": the right column's field with "walk", results grouped by day.
    static let v4States = ["v4-search"]
    /// The other chrome states: Meet with, go to date, an empty search, the shortcuts sheet, the undo pill, no calendar access.
    static let states = ["teammate-picker", "meet-with", "teammate-overlay", "go-to-date", "search-empty", "shortcuts-sheet", "delete-recurring", "edit-recurring", "toast", "toast-long", "toast-series", "empty-access", "grid-cursor", "month-cursor", "search-preview", "search-many", "search-typo", "second-zone", "second-zone-12h", "second-zone-menu"]

    /// Puts the model into the named state. Returns false for names this area does not define.
    static func apply(_ state: String, _ m: AppModel) -> Bool {
        switch state {
        case "teammate-picker": m.openPalette(.meet); SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        case "meet-with": m.openPalette(.meet); m.setPaletteQuery("ma"); SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        case "teammate-overlay":
            // Ines Duarte's busy time (the mockup's busyFor) next to Sam's week.
            if let t = m.store.teammates.first(where: { $0.name == "Ines Duarte" }) { m.toggleMate(t) }
            SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        case "go-to-date": m.openPalette(.goTo); m.setPaletteQuery("next fri"); SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        case "search-empty": m.openPalette(.search); m.setPaletteQuery("Quokka"); SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        case "shortcuts-sheet": m.overlay = .shortcuts; SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        case "delete-recurring", "edit-recurring":
            // Club committee as the middle of a weekly series: the dialog offers "This and following".
            // Editing: moved an hour later, the dialog shows the new time over the old one.
            if let e = SnapshotStates.find(m, "Club committee", day: 3) {
                var series = e; series.seriesID = series.seriesID ?? "snap.series"
                _ = try? m.store.update(series, span: .this)
                for (i, d) in [-7, 7].enumerated() {
                    var o = series; o.id = "snap.series.\(i)"; o.start = m.math.addDays(e.start, d); o.end = m.math.addDays(e.end, d)
                    _ = try? m.store.create(o, notify: false)
                }
                m.storeChanged()
                if state == "delete-recurring" { m.overlay = .deleteRecurring(e.id) } else {
                    m.select(eventID: e.id)
                    m.nudgeSelected(dx: 0, dy: 4)
                }
            }
            SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        case "toast":
            // The undo pill after moving Club committee an hour later.
            if let e = SnapshotStates.find(m, "Club committee", day: 3) {
                var moved = e; moved.start = e.start.addingTimeInterval(3600); moved.end = e.end.addingTimeInterval(3600)
                m.showToast(m.undoToastText(old: e, new: moved), undo: true)
            }
            SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        case "toast-series":      // Long run, every Sunday, an hour later: All events
            if let e = SnapshotStates.find(m, "Long run", day: 6) {
                var moved = e; moved.start += 3600; moved.end += 3600
                m.commitMove(moved, old: e)
                m.chooseEdit(e.id, .all)
            }
            SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        case "toast-long":      // a title longer than the window
            m.showToast("Deleted \u{201C}" + String(repeating: "Prepare the talk about the long title ", count: 5) + "\u{201D}", undo: true)
            SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        case "second-zone", "second-zone-12h", "second-zone-menu":
            m.settings.secondTimeZone = state == "second-zone-12h" ? "Asia/Kolkata" : "America/New_York"
            if state == "second-zone-12h" { m.use24h = false; m.gridState.pointer.minute = 11 * 60 + 15 }
            if state == "second-zone-menu" { m.openPalette(.zone) }
            SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        case "grid-cursor":      // grown to an hour and a half on Thursday
            SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
            m.gridCursor = GridCursor(day: m.visibleDays[3], start: 14 * 60, end: 15 * 60 + 30)
        case "month-cursor":
            m.setMode(.month)
            m.placeCursor(day: m.math.addDays(m.now, 7), minute: 0)
        case "search-preview":      // "walk", then ↓: the grid shows the result
            m.setColumnQuery("walk")
            after(0.05) { m.moveResult(1) }
        case "search-many": m.focusColumnSearch(); m.setColumnQuery("standup")
        case "search-typo": m.focusColumnSearch(); m.setColumnQuery("stadnup")
        case "empty-access": break      // `HeadlessRunner` builds the model on a store that has not been granted access
        case "v4-search":
            m.setColumnQuery("walk")
            after(0.05) {
                m.gridState.scrollTarget = SnapshotV4.defaultScroll
                m.gridState.scrollTick += 1
            }
        default: return false
        }
        return true
    }
}

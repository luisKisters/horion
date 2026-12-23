import AppKit
import HorionKit

/// What the column shows: exactly one of these, so closing it always ends at the agenda. A new event is an event too (`draft`).
enum ColumnMode: Equatable { case agenda, search, event(String) }

/// What the grid showed before the search moved it.
struct GridPlace: Equatable {
    var anchor: Date
    var leftAligned: Bool
    var scrollY: Double
}

extension AppModel {
    /// Everything that belongs to the old mode goes; a closed column opens for an event or the search, and closes with it.
    func columnChanged(from old: ColumnMode) {
        if let d = draft, selectedEventID != d.id { settleDraft() }
        guard column != old else { return }
        panelState.seriesBase = nil
        if let id = selectedEventID, let e = index.event(id: id) { opened = e }
        if old == .search {
            keyWait = nil      // its field does not come any more
            chromeState.columnQuery = ""
            chromeState.searchFocused = false
            chromeState.searchMoved = nil
            chromeState.searchReturn = nil
            if overlay != .command { searchText = "" }
        } else if !isRenaming {
            resetEditorTransients()
        }
        if !isRenaming { panelState.visit += 1 }
        if column == .agenda { returnColumn() } else { gridCursor = nil; borrowColumn() }
    }

    // MARK: Search

    /// `/`, Command-F and the command menu's Search events: the column's field takes the keyboard.
    func focusColumnSearch() {
        if overlay == .command { overlay = nil }
        guard enterSearch() else { return }
        expectKeys(has: chromeState.searchFocused)
        chromeState.searchFocused = true
        chromeState.searchFocusTick += 1
    }

    /// The open event is settled first (typed text and a new event are saved, unsent changes stay marked on the grid). False: the
    /// new event could not be saved and stays open.
    @discardableResult
    func enterSearch() -> Bool {
        guard column != .search else { return true }
        gridState.dayList = nil
        closePanelMenu()
        commitFields()
        flushPendingEdit()
        settleDraft()
        guard draft == nil else { return false }
        column = .search
        return true
    }

    /// The field got or lost the keyboard. It never starts a search by itself: SwiftUI gives the keyboard to the first field of the
    /// column when an event opens, and that closed the event. Left empty, the search is over; with text the results stay.
    func searchFieldFocused(_ on: Bool) {
        if on, column != .search { return }
        if chromeState.searchFocused != on { chromeState.searchFocused = on }
        if !on, overlay == nil, column == .search, !columnSearching { column = .agenda }
    }

    /// The field's text. Events are searched through `searchText` (the same corpus as the command menu).
    func setColumnQuery(_ q: String) {
        guard q != chromeState.columnQuery, enterSearch() else { return }
        chromeState.columnQuery = q
        chromeState.searchMoved = nil
        searchText = q.trimmingCharacters(in: .whitespaces)
    }

    /// While the field has text, its results replace the agenda.
    var columnSearching: Bool { column == .search && !chromeState.columnQuery.trimmingCharacters(in: .whitespaces).isEmpty }

    /// The results grouped by day (empty while the query is empty).
    var columnResults: [SearchGroup] { columnSearching ? searchGroups : [] }

    /// The result Return opens: the one ↑↓ chose, else the first that is not over, else the last one.
    var highlightedResult: CalendarEvent? {
        let hits = columnResults.flatMap(\.events)
        return hits.first { $0.id == chromeState.searchMoved } ?? hits.first { $0.end > now } ?? hits.last
    }

    /// The result ↑↓ moved to: the grid shows it with its hover fill.
    var searchPreviewID: String? { column == .search ? chromeState.searchMoved : nil }

    /// ↑↓: the highlight moves and the grid follows. Typing alone does not move the grid.
    func moveResult(_ d: Int) {
        let hits = columnResults.flatMap(\.events)
        guard let at = hits.firstIndex(where: { $0.id == highlightedResult?.id }) else { return }
        let e = hits[min(max(at + d, 0), hits.count - 1)]
        if chromeState.searchReturn == nil {
            chromeState.searchReturn = GridPlace(anchor: anchor, leftAligned: leftAligned, scrollY: Double(gridScrollY))
        }
        chromeState.searchMoved = e.id
        keepVisible(e)
    }

    /// Esc or ✕: one press ends the search and puts the grid back where it was.
    func endSearch() {
        let place = chromeState.searchReturn
        if column == .search { column = .agenda }
        resignTextFocus()
        guard let place else { return }
        gridState.room = nil
        go(to: place.anchor)
        if leftAligned != place.leftAligned { leftAligned = place.leftAligned; reload() }
        gridState.scrollTarget = place.scrollY
        gridState.scrollTick += 1
    }

    /// Menu bar: open main window at that event.
    func open(event e: CalendarEvent) {
        openSearchResult(e)
        fitRoom()      // it was open already, and the period went back to where it is covered
        NSApp.activate(ignoringOtherApps: true)
    }

    /// The label of a day in the results.
    func columnDay(_ d: Date) -> String {
        switch math.daysBetween(now, d) {
        case 0: "Today"
        case 1: "Tomorrow"
        case -1: "Yesterday"
        default: math.year(d) == math.year(now) ? chromeDay(d) : chromeDay(d, year: true)
        }
    }

    // MARK: Opening and closing

    var mouseIsDown: Bool { chromeState.pointer.down && NSEvent.pressedMouseButtons & 1 != 0 }

    /// Under 980 pt the column covers days, so it closes there and comes back with the room.
    func setNarrow(_ narrow: Bool) {
        guard narrow != chromeState.narrow else { return }
        chromeState.narrow = narrow
        if narrow {
            chromeState.columnBeforeNarrow = rightColumnVisible && !chromeState.columnBorrowed
            chromeState.columnBorrowed = rightColumnVisible
            returnColumn()
        } else if chromeState.columnBeforeNarrow {
            rightColumnVisible = true
            chromeState.columnBorrowed = false
        }
    }

    /// The header's button and ⌘B. Closing the column closes what is in it: the event is saved, the search ends.
    func toggleRightColumn() {
        guard rightColumnVisible else { rightColumnVisible = true; return }
        closePanelMenu()
        settleDraft()
        guard draft == nil else { return }      // it could not be saved: it stays open
        chromeState.columnBorrowed = false
        let cursor = gridCursor
        if column == .search { endSearch() } else { deselect() }
        gridCursor = cursor
        rightColumnVisible = false
    }

    /// An event or the search needs the column. While the mouse is down nothing moves under it (a drag would land on another
    /// day, a click beside its button): the column opens or closes when it is up.
    func borrowColumn() {
        guard !rightColumnVisible else { return }
        if mouseIsDown { after(0.05) { [weak self] in if self?.column != .agenda { self?.borrowColumn() } }; return }
        rightColumnVisible = true
        chromeState.columnBorrowed = true
    }

    /// The event or the search is done: a column that opened only for it closes again.
    func returnColumn() {
        guard chromeState.columnBorrowed, column == .agenda else { return }
        // longer than a double-click: its second click must find the grid where the first one did
        if mouseIsDown { after(NSEvent.doubleClickInterval) { [weak self] in self?.returnColumn() }; return }
        chromeState.columnBorrowed = false
        rightColumnVisible = false
    }
}

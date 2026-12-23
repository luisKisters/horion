import AppKit
import HorionKit

// MARK: The right column's search (v4 Phase 6)

extension AppModel {
    /// `/`, Command-F and the command menu's Search events: the right column's field takes the keyboard.
    func focusColumnSearch() {
        if overlay == .command { overlay = nil }
        borrowColumn()
        chromeState.searchFocused = true
        chromeState.searchFocusTick += 1
    }

    /// The field's text. Events are searched through `searchText` (the same corpus as the command menu).
    /// Typing a new query closes the open event so the results show (the detail view takes the column over them otherwise).
    func setColumnQuery(_ q: String) {
        let t = q.trimmingCharacters(in: .whitespaces), new = t != chromeState.columnQuery.trimmingCharacters(in: .whitespaces)
        // before the event closes: a column that opened for it stays open for the search
        chromeState.columnQuery = q
        searchText = t
        if !t.isEmpty, new, selectedEventID != nil { deselect() }
    }

    /// While the field has text, its results replace the agenda.
    var columnSearching: Bool { !chromeState.columnQuery.trimmingCharacters(in: .whitespaces).isEmpty }

    /// The results grouped by day (empty while the query is empty).
    var columnResults: [SearchGroup] { columnSearching ? searchGroups : [] }

    /// Return in the field: opens the first result and gives the keyboard back to the calendar. The query stays.
    func openFirstColumnResult() {
        guard let e = columnResults.first?.events.first else { return }
        openColumnResult(e)
    }

    func openColumnResult(_ e: CalendarEvent) {
        chromeState.searchFocused = false
        openSearchResult(e)
    }

    func clearColumnSearch() { setColumnQuery(""); returnColumn() }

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

    private var mouseIsDown: Bool { chromeState.pointer.down && NSEvent.pressedMouseButtons & 1 != 0 }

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
        deselect()
        setColumnQuery("")
        chromeState.searchFocused = false
        rightColumnVisible = false
    }

    /// An event or the search needs the column. While the mouse is down nothing moves under it (a drag would land on another
    /// day, a click beside its button): the column opens or closes when it is up.
    func borrowColumn() {
        guard !rightColumnVisible else { return }
        if mouseIsDown { after(0.05) { [weak self] in if self?.selectedEventID != nil { self?.borrowColumn() } }; return }
        rightColumnVisible = true
        chromeState.columnBorrowed = true
    }

    /// The event or the search is done: a column that opened only for it closes again.
    func returnColumn() {
        guard chromeState.columnBorrowed, selectedEventID == nil, !columnSearching else { return }
        // longer than a double-click: its second click must find the grid where the first one did
        if mouseIsDown { after(NSEvent.doubleClickInterval) { [weak self] in self?.returnColumn() }; return }
        chromeState.columnBorrowed = false
        rightColumnVisible = false
    }
}

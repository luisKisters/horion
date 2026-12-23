import AppKit
import HorionKit

/// The app's side of the key table (`KeyStates`): which state it is in, and what each effect does.
extension AppModel {
    /// `typing`: a text field has the keyboard.
    func keyState(typing: Bool = false) -> KeyState {
        switch overlay {
        case .command?: return .commandMenu(mode: chromeState.paletteMode != .all)
        case .calendars?: return .calendars
        case .settings?, .shortcuts?: return .sheet
        case .some: return .dialog
        case nil: break
        }
        if press?.dragging == true || gridState.zoom != nil { return .dragging }
        // suggestions under the guest and place fields belong to their field
        if let m = panelMenus.open, m != .guests, m != .places { return .menu }
        if visibleDayList != nil { return .menu }
        switch column {
        case .search: return .search
        case .event:
            let oneLine: Set<PanelStop> = [.title, .date, .start, .end]
            let caret: KeyState.Caret = !typing ? .none : panelMenus.stop.map(oneLine.contains) == true ? .line : .block
            if typing && titleOffer != nil { return .offer }
            return isDraftOpen ? .draft(caret) : typing || panelMenus.stop != nil ? .field(caret) : .event
        case .agenda: return visibleCursor == nil ? .rest : .cursor(onEvent: cursorEvent != nil)
        }
    }

    /// One key of the table. False: the control that has the keyboard handles it.
    @discardableResult
    func press(_ k: StateKey, typing: Bool = false) -> Bool {
        let effect = KeyStates.next(keyState(typing: typing), k).effect
        if effect == .toControl { return false }
        run(effect)
        return true
    }

    private func run(_ effect: KeyEffect) {
        switch effect {
        case .nothing, .toControl, .placeCursor, .openClicked: break      // the grid does its clicks itself (`gridMouseUp`)
        case .clearAway:
            gridState.dayList = nil
            toast = nil
            if chromeState.narrow && rightColumnVisible { toggleRightColumn() }
        case .showCursor: showCursor()
        case .moveCursor(let dx, let dy): moveCursor(dx: dx, dy: dy)
        case .growCursor(let d): growCursor(d)
        case .hideCursor: gridCursor = nil
        case .openAtCursor: if let e = cursorEvent { select(eventID: e.id) }
        case .newAtCursor: createAtCursor()
        case .walk(let dx, let dy): walkSelection(dx: dx, dy: dy)
        case .step(let d): selectByTab(d)
        case .closeEvent: deselect()
        case .editTitle: editSelectedTitle()
        case .leaveField: leaveField()
        case .moveField(let d): movePanelStop(d)
        case .nudge(let dx, let dy): nudgeSelected(dx: dx, dy: dy)
        case .saveDraft: submitDraft()
        case .discardDraft: throwAwayDraft()
        case .takeOffer: takeTitleOffer()
        case .dropOffer: panelState.droppedOffer = titleOffer?.when
        case .send:
            _ = sendShortcut()
            closePanelMenu()
            leaveField()
        case .endSearch: endSearch()
        case .openResult: if let e = highlightedResult { openSearchResult(e) }
        case .moveResult(let d): moveResult(d)
        case .closeMenu: if visibleDayList != nil { gridState.dayList = nil } else { cancelPanelMenu() }
        case .paletteBack: openPalette(.all)
        case .closeOverlay: overlay = nil
        case .cancelDrag: _ = gridCancelDrag()
        }
    }

    private func leaveField() {
        panelMenus.stop = nil
        resignTextFocus()
    }

    /// Return in a one-line field of the event, after the field has written its text: a new event is saved and stays open
    /// (with guests the question comes first), any other field gives the keyboard back.
    func returnInField() {
        if isDraftOpen { submitDraft() } else { leaveField() }
    }

    /// Esc, the close button or ⌫ on a new event: it goes, and the cursor stands where it was. What was typed can come back.
    func throwAwayDraft() {
        guard var d = draft else { return }
        let meet = edits.newMeet.contains(d.id)
        let typed = meet || !d.attendees.isEmpty || [d.title, d.notes, d.location, d.conferencing].contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        discardDraft()
        resignTextFocus()
        if !d.isAllDay || viewMode == .month {
            let start = math.minutesSinceMidnight(d.start), length = Int(d.end.timeIntervalSince(d.start) / 60)
            gridCursor = d.isAllDay || length <= settings.defaultDurationMinutes ? .at(day: math.startOfDay(d.start), minute: start)
                : GridCursor(day: math.startOfDay(d.start), start: start, end: min(1440, start + length))
        }
        guard typed else { return }
        if meet { d.conferencing = GoogleMapping.newMeetLink }      // `restoreDraft` makes it a Meet to be made again
        edits.undoStack.push(.discarded(d))
        showToast("Discarded", undo: true)
    }
}

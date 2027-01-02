import Foundation
import HorionKit

/// The buttons of the two dialogs about guests, left to right: go back, do it without an email, do it with one.
enum GuestChoice: CaseIterable { case back, quiet, send }

/// Guests get an email only when Luis chose it (HORION-19). A new event with guests is saved with the panel's own buttons, or a
/// question comes: Send invite, Save without sending, Keep editing. Deleting an event with guests asks the same way.
extension AppModel {
    /// A save or a delete of this event can mail someone.
    func mailsGuests(_ e: CalendarEvent) -> Bool { store.canSendUpdates(calendarID: e.calendarID) && EditorRows.hasGuests(e) }

    /// A click elsewhere, another period or another new event: an empty draft is dropped, one with guests asks (the draft stays open
    /// behind the question), any other is saved.
    func settleDraft() {
        if isDraftOpen { commitFields() }
        guard let d = draft else { return }
        if EditorRows.isEmpty(d, newMeet: edits.newMeet.contains(d.id)) { discardDraft() } else { submitDraft() }
    }

    /// Return in the title, or Save: with guests the question comes first.
    func submitDraft() {
        if isDraftOpen { commitFields() }
        guard let d = draft else { return }
        guard mailsGuests(d) else { saveDraft(); return }
        askGuests(.inviteGuests(d.id))
    }

    func askGuests(_ o: Overlay) {
        closePanelMenu()
        resignTextFocus()       // the question takes the keys, not the field that was typed in
        panelState.guestChoice = .quiet     // a Return too many mails nobody
        if case .inviteGuests = o { panelState.inviteAsked = true }
        overlay = o
    }

    /// The question went without an answer, or the save failed: back to the draft, on its day.
    func returnToDraft() {
        panelState.inviteAsked = false
        guard let d = draft else { return }
        if !visibleDays.contains(where: { math.isSameDay($0, d.start) }) { go(to: d.start, settling: false) }
        select(eventID: d.id)
    }

    /// Deleting an event I organise with guests asks first: guests get a cancellation email, or not. A new one that was just sent has no
    /// organizer until Google answers; first guests that wait for "Send update" know nothing of it.
    func deleteNeedsGuestDialog(_ e: CalendarEvent) -> Bool { mailsGuests(e) && (e.iAmOrganizer || e.organizer == nil && EditorRows.hasGuests(edits.unsent[e.id]?.base ?? e)) }

    /// ← and → stop at the ends, Tab wraps.
    func moveGuestChoice(by d: Int, wrap: Bool) {
        let all = GuestChoice.allCases, i = all.firstIndex(of: panelState.guestChoice)! + d
        panelState.guestChoice = all[wrap ? (i + all.count) % all.count : min(max(i, 0), all.count - 1)]
    }

    /// Return or a click in one of the two dialogs.
    func chooseGuests(_ c: GuestChoice) {
        let asked = overlay
        if c != .back {
            switch asked {
            case .inviteGuests?: saveDraft(notify: c == .send)
            case .deleteWithGuests(let id)?: deleteWithGuests(id, notify: c == .send)
            default: break
            }
        }
        if overlay == asked { overlay = nil }
    }

    func deleteWithGuests(_ id: String, notify: Bool) {
        closePanelMenu()
        guard let e = event(id: id) else { overlay = nil; return }
        delete(e, span: .this, notify: notify)
    }

    // MARK: The guest list

    func removeSelectedGuest(email: String, name: String?) {
        updateSelected { ev in
            if let i = ev.attendees.firstIndex(where: { !$0.isMe && $0.email == email && $0.name == name }) { ev.attendees.remove(at: i) }
        }
    }

    /// Puts back a guest removed in the unsent change.
    func restoreGuest(_ a: Attendee) { updateSelected { ev in if !ev.attendees.contains(a) { ev.attendees.append(a) } } }

    /// The people the guest field suggests: the store's people, then Contacts and Google contacts (`peopleDirectory`), not on the list
    /// yet, matched by name or address.
    func guestSuggestions(_ q: String) -> [Teammate] {
        guard let e = selectedEvent else { return [] }
        let on = Set(e.attendees.map { $0.email.lowercased() })
        let list = peopleDirectory().filter { !on.contains($0.email.lowercased()) }
        let query = q.trimmingCharacters(in: .whitespaces)
        // empty field: the four most recent people (the demo order stands in for recency)
        return query.isEmpty ? Array(list.prefix(4)) : Array(FuzzyMatcher.filter(list, query: query) { "\($0.name) \($0.email)" }.prefix(6))
    }

    func addGuest(_ t: Teammate) {
        updateSelected { $0.attendees.append(Attendee(email: t.email, name: t.name)) }
        panelMenus.guestQuery = ""
        panelMenus.highlight = nil
        closePanelMenu()
    }

    func copyGuestAddress(_ a: Attendee) {
        guard !a.email.isEmpty else { return }
        copyToPasteboard(a.email)
        showToast("Copied \(a.email)")
    }
}

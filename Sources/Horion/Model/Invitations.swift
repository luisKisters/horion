import Foundation
import HorionKit

/// Replies, and the invitations in the column that wait for one.
extension AppModel {
    /// My reply to one event, from the editor or the menu bar: only when the store writes replies, I am on the guest list and I do
    /// not organise it. A reply is mine, not an update to send: it goes to the store at once, under a held change if there is one.
    /// `far`: the event itself when it can lie outside the loaded period. True: written.
    @discardableResult
    func setReply(_ s: ResponseStatus, eventID id: String, far: CalendarEvent? = nil, span: EditSpan = .this) -> Bool {
        // my events (I organise them) have nothing to answer; an invitation with an organizer must list me
        guard var e = event(id: id) ?? far, canRespond(e), !e.iAmOrganizer, e.organizer == nil || e.attendees.contains(where: \.isMe),
              isWritable(e), e.status != s else { return false }
        var before = e
        if var u = edits.unsent[id] {
            before = u.base
            u.base.status = s; u.edited.status = s
            e = u.base
            edits.unsent[id] = u
        } else {
            e.status = s
        }
        flushPendingEdit()
        do { try edits.update(e, base: before, span: span) } catch { showToast("Could not save your reply") }
        storeChanged(near: e)
        return true
    }

    /// The next days of the calendars that take my reply (in memory).
    private func answerable(days: Int) -> [CalendarEvent] {
        let range = DateInterval(start: now, end: math.addDays(now, days))
        return composite?.answerableEvents(in: range) ?? (store.isDemo && store.canRespond ? store.events(in: range) : [])
    }

    /// What the column asks: the next 60 days.
    var openInvitations: [CalendarEvent] { _ = storeVersion; return openInvitations(days: 60) }

    /// A new one shows as a notification whenever it is: as far ahead as Horion reads (`GoogleStore.window`).
    static let farInvitations = 800

    func openInvitations(days: Int) -> [CalendarEvent] {
        // on a calendar that someone shared with me, "me" is its owner: those invitations are not mine to answer
        let mine = Dictionary(store.accounts.flatMap { a in a.calendars.map { ($0.id, $0.isDefault ? "" : a.name.lowercased()) } }, uniquingKeysWith: { a, _ in a })
        return Invitations.open(answerable(days: days), now: now).filter { e in
            guard let address = mine[e.calendarID], address.isEmpty || e.attendees.contains(where: { $0.isMe && $0.email.lowercased() == address }) else { return false }
            return !hiddenCalendars.contains(e.calendarID) && isWritable(e) && !(e.seriesID.map(services.answeredSeries.contains) ?? false)
        }
    }

    /// Answers from the column or a notification. A series without any answer is answered as a whole; one open date of it (moved, or the only one I
    /// am invited to) alone.
    func answerInvitation(_ e: CalendarEvent, _ s: ResponseStatus) {
        invitationSeen(e)
        let series = e.seriesID.map { id in answerable(days: Self.farInvitations).filter { $0.seriesID == id && $0.calendarID == e.calendarID } } ?? []
        let whole = series.count > 1 && series.allSatisfy { $0.status == .needsAction }
        guard setReply(s, eventID: e.id, far: e, span: whole ? .all : .this), whole, let id = e.seriesID else { return }
        // Google sends the other occurrences back a moment later: until then they are not asked again
        services.answeredSeries.insert(id)
        after(15) { [weak self] in self?.services.answeredSeries.remove(id) }
    }

    /// "Tomorrow, 15:00–16:00, repeats"
    func invitationTime(_ e: CalendarEvent) -> String {
        let day = math.isSameDay(e.start, now) ? "Today" : math.isSameDay(e.start, math.addDays(now, 1)) ? "Tomorrow" : fmt.inspectorDate(e.start)
        return day + (e.isAllDay ? ", all day" : ", " + fmt.timeRange(e.start, e.end)) + (e.isRecurring ? ", repeats" : "")
    }
}

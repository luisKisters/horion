import Foundation
import Observation
import HorionKit

/// What the notifications remember between two looks at the clock.
@MainActor @Observable
final class MeetingAlertState {
    /// On screen now. Drawn by `MeetingAlertPanel` (the app only, never headless).
    fileprivate(set) var alerts: [MeetingAlert] = []
    /// "+2 more" was clicked.
    var showsAll = false
    /// The events that can notify, from `refreshUpcoming`.
    @ObservationIgnored fileprivate var events: [CalendarEvent] = []
    /// Per `MeetingAlerts.key(of:)`: when it was closed. `.distantFuture`: joined, never again.
    @ObservationIgnored fileprivate var closed: [String: Date] = [:]
    /// Fires at the next reminder, the start of Join, or when a notification goes away.
    @ObservationIgnored fileprivate var timer: Timer?
    /// The last time nobody could see a notification; its end is `.distantFuture` while the screen is off.
    @ObservationIgnored fileprivate(set) var away: DateInterval?
    /// Whether macOS announces an event itself, per event and notification: asked once.
    @ObservationIgnored fileprivate var byMacOS: [String: Bool] = [:]
}

extension AppModel {
    var meetingAlerts: [MeetingAlert] { alertState.alerts }

    /// `near`: the events around today. Those with a call notify, from any calendar. The others only from Google: macOS announces
    /// the events of its own calendars itself.
    func refreshMeetingAlerts(near: [CalendarEvent]) {
        var list = near.filter { MeetingAlerts.call($0) != nil }
        if settings.remindsOf == .all {
            let range = DateInterval(start: math.addDays(now, -1), end: math.addDays(now, MeetingAlerts.farthestDays + 1))
            let google = composite?.answerableEvents(in: range) ?? (store.isDemo ? store.events(in: range) : [])
            // Only what is due within a day: the list is made again every minute, and each event is searched for a call link.
            let soon = now.addingTimeInterval(24 * 3600)
            list += google.filter { e in
                guard let first = e.reminders.max(), !hiddenCalendars.contains(e.calendarID) else { return false }
                return e.start.addingTimeInterval(-Double(first) * 60) < soon
            }
        }
        alertState.events = list
        refreshMeetingAlerts()
    }

    /// Works out which notifications show and sets the timer for the next change. The 20 s clock also calls it (via
    /// `refreshUpcoming`), so the countdowns stay current.
    func refreshMeetingAlerts() {
        let s = alertState
        s.timer?.invalidate(); s.timer = nil
        let n = alertClock
        rememberSeen(n)
        guard settings.remindsOf != .nothing else { if !s.alerts.isEmpty { s.alerts = [] }; return }
        let lead = settings.notifyOneMinuteBefore
        let due = MeetingAlerts.active(events: s.events, now: n, closed: s.closed, leadMinute: lead, away: s.away, calendar: math.calendar)
        if due.isEmpty { s.byMacOS = [:] }
        let list = due.filter { !macOSReminds($0) }
        if list != s.alerts { s.alerts = list }
        if list.isEmpty { s.showsAll = false }
        // By the meeting's time, not by the visible events: hiding a calendar must not undo a close or a Join.
        s.closed = s.closed.filter { k, _ in !MeetingAlerts.isOver(key: k, now: n) }
        guard !options.freezeClock && !options.isHeadless,
              let next = MeetingAlerts.nextChange(events: s.events, now: n, leadMinute: lead, away: s.away, calendar: math.calendar) else { return }
        // A delay, not a date: with `--now` the clock the alerts go by is not the wall clock.
        let t = Timer(timeInterval: next.timeIntervalSince(n) + 0.2, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshMeetingAlerts() }
        }
        RunLoop.main.add(t, forMode: .common)
        s.timer = t
    }

    /// The time the notifications go by: the clock to the second in the app; `now` in headless runs, which set it (`setNow`).
    private var alertClock: Date { options.freezeClock || options.isHeadless ? now : currentTime() }

    /// A Google event that macOS has too, with a reminder: macOS announces it. Asked only when a notification comes up. A call
    /// still notifies here, for Join.
    private func macOSReminds(_ a: MeetingAlert) -> Bool {
        guard a.call == nil, let mac = composite?.base, !mac.isDemo, mac.authorization == .authorized,
              let id = CalendarSources.sharedID(a.event.externalID) else { return false }
        let key = "\(a.id) \(a.firedAt.timeIntervalSince1970)"
        if let known = alertState.byMacOS[key] { return known }
        let e = a.event
        let same = mac.events(in: DateInterval(start: e.start, end: max(e.end, e.start.addingTimeInterval(60)))).contains {
            CalendarSources.sharedID($0.externalID) == id && ($0.isAllDay || $0.start == e.start) && !$0.reminders.isEmpty
        }
        alertState.byMacOS[key] = same
        return same
    }

    // MARK: Away from the Mac

    private static let seenKey = "notificationsSeenAt"
    private var remembersSeen: Bool { !options.isHeadless && !options.demo && options.now == nil }

    /// Saved once a minute, for the reminders that come while Horion does not run.
    private func rememberSeen(_ n: Date) {
        guard remembersSeen, alertState.away?.end != .distantFuture else { return }
        let d = UserDefaults.standard, last = d.object(forKey: Self.seenKey) as? Date
        if last.map({ abs(n.timeIntervalSince($0)) >= 60 }) ?? true { d.set(n, forKey: Self.seenKey) }
    }

    /// Before the first look at the clock: since when Horion did not run.
    func readLastSeen() {
        guard remembersSeen, let last = UserDefaults.standard.object(forKey: Self.seenKey) as? Date else { return }
        screenWentOff(at: last)
        screenCameOn(at: Date())
    }

    func screenWentOff(at d: Date) {
        // back for a moment only: what came before that still counts from the next return
        let before = alertState.away.flatMap { d < $0.end.addingTimeInterval(MeetingAlerts.keepAfter) ? $0.start : nil }
        alertState.away = DateInterval(start: min(before ?? d, d), end: .distantFuture)
    }

    func screenCameOn(at d: Date) {
        guard let away = alertState.away, away.end == .distantFuture else { return }
        alertState.away = DateInterval(start: away.start, end: max(d, away.start))
    }

    // MARK: Clicks

    /// ✕ on a notification: it comes back at the event's next reminder.
    func closeMeetingAlert(_ a: MeetingAlert) {
        alertState.closed[a.id] = alertClock
        refreshMeetingAlerts()
    }

    /// Join on a notification (or the Join key): opens the call (`joinCall`, which also ends its notifications).
    func joinMeetingAlert(_ a: MeetingAlert) { joinCall(a.event) }

    /// The call of `e` was joined (from a notification, the right column or the menu bar): it does not notify again.
    func meetingJoined(_ e: CalendarEvent) {
        alertState.closed[MeetingAlerts.key(of: e)] = .distantFuture
        refreshMeetingAlerts()
    }

    /// A click on a notification without Join: opens the event in Horion.
    func openMeetingAlert(_ a: MeetingAlert) {
        alertState.closed[a.id] = alertClock
        MainWindow.show()
        open(event: a.event)
        refreshMeetingAlerts()
    }
}

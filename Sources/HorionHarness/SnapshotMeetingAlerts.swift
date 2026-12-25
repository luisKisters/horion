import AppKit
import SwiftUI
import HorionKit
@testable import Horion

/// The meeting notifications (design/mockup-v23) on a plain desk: "meeting-alerts" in Dark, "meeting-alerts-paper" in Paper.
/// Top: a Meet call in 1 min (Join, the ⌃⌘J cap). Then a Zoom call that started 4 min ago (Join, not answered), and a Teams call
/// in 15 min (an earlier reminder: no Join). "reminders": a call to join above a dentist appointment and a whole day; "reminders-many": six at once. "new-invitation": one above a reminder.
@MainActor
enum SnapshotMeetingAlerts {
    static let screens = ["meeting-alerts", "meeting-alerts-paper", "reminders", "reminders-many", "new-invitation"]

    /// `paper`: the `~paper` suffix (`meeting-alerts~paper` is the same as `meeting-alerts-paper`).
    static func run(_ state: String, _ m: AppModel, _ o: HarnessOptions, out: String, paper forcePaper: Bool = false) -> Int32? {
        guard screens.contains(state) else { return nil }
        let paper = forcePaper || state.hasSuffix("paper")
        if paper { m.settings.appearance = .light }
        if state == "new-invitation" { m.setNow(DemoDataV4.weekStart.addingTimeInterval(34 * 3600)) }
        let cals = m.store.allCalendars.map(\.id)
        let n = m.now
        func ev(_ id: String, _ title: String, in minutes: Double, cal: Int, call: String, status: ResponseStatus = .confirmed) -> CalendarEvent {
            let s = n.addingTimeInterval(minutes * 60)
            return CalendarEvent(id: id, calendarID: cals[cal % max(cals.count, 1)], title: title, start: s, end: s.addingTimeInterval(1800),
                                 status: status, conferencing: call, reminders: [10])
        }
        let evs = [
            ev("z", "Design review with the platform team", in: -4, cal: 1, call: "https://zoom.us/j/123456789", status: .needsAction),
            ev("m", "Weekly sync", in: 0.6, cal: 0, call: "https://meet.google.com/abc-defg-hij"),
            ev("t", "Quarterly planning", in: 15, cal: 2, call: "https://teams.microsoft.com/l/meetup-join/abc"),
        ]
        let alerts = MeetingAlerts.active(events: evs, now: n, closed: [:], leadMinute: true)
            + evs.suffix(1).compactMap { e in MeetingAlerts.call(e).map { MeetingAlert(id: e.id, event: e, call: $0, firedAt: n, canJoin: false) } }
        func plain(_ title: String, in minutes: Double, cal: Int, place: String = "", allDay: Bool = false) -> MeetingAlert {
            let s = allDay ? m.math.addDays(m.math.startOfDay(n), 1) : n.addingTimeInterval(minutes * 60)
            let e = CalendarEvent(id: title, calendarID: cals[cal % max(cals.count, 1)], title: title, start: s, end: s.addingTimeInterval(allDay ? 86400 : 2700),
                                  isAllDay: allDay, location: place)
            return MeetingAlert(id: title, event: e, call: nil, firedAt: n, canJoin: false)
        }
        let reminders = [plain("Dentist", in: 10, cal: 0, place: "Kantstra\u{00DF}e 12"), plain("Rent is due", in: 0, cal: 1, allDay: true)]
        let shown = switch state {
        case "reminders": alerts.filter { $0.event.id == "m" } + reminders
        case "reminders-many": reminders + (1...4).map { plain("Errand \($0)", in: 30, cal: $0) }
        case "new-invitation":
            m.openInvitations.prefix(1).map { MeetingAlert(id: "i", event: $0, call: nil, firedAt: n, canJoin: false, isInvitation: true) } + reminders.prefix(1)
        default: alerts
        }
        let view = ZStack(alignment: .topTrailing) {
            (paper ? Color(hex: "#E9E9EA") : Color(hex: "#242426")).ignoresSafeArea()
            MeetingAlertStack(preview: shown).environment(m)
        }
        let size = CGSize(width: 560, height: 300)
        let w = OffscreenWindow(view, size: size, dark: !paper, chrome: false)
        w.settle(6)
        let ok = w.writePNG(to: out, scale: o.scale)
        print(ok ? "wrote \(out)" : "failed \(out)")
        return ok ? 0 : 1
    }
}

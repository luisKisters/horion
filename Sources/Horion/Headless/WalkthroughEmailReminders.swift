import AppKit
import SwiftUI
import HorionKit

/// `--walkthrough v4-e-email` (HORION-45): the demo Google account; the tour gives Flat dinner (Sun 19:00, Meet, a 10 min popup
/// reminder) an email reminder one day before. Only the popup reminder shows a notification.
@MainActor
enum WalkthroughEmailReminders {
    static func run(_ d: Driver, _ m: AppModel) {
        d.section("Email reminders")
        d.say("Google account: Flat dinner has a Meet call, a 10 min reminder and an email reminder 1 day before")
        let server = DemoGoogleServer()
        server.addReminder(GReminder(method: "email", minutes: 1440), toEvent: "wg")
        m.connectDemoGoogle(server: server)
        WalkthroughV4.scrollGrid(d, m, to: SnapshotV4.defaultScroll + 9 * DemoDataV4.hourHeight)
        d.settle(4)
        guard let e = m.store.searchCorpus(around: m.now).first(where: { $0.title == "Flat dinner" && $0.id.hasPrefix("google:") }) else {
            d.check(false, "Flat dinner comes from Google"); return
        }
        d.check(e.reminders == [10], "only the 10 min popup is a reminder in Horion: \(e.reminders)")
        d.hold(2.0)
        d.play(0.5) { m.setNow(e.start.addingTimeInterval(-86400)) }
        d.say("Saturday 19:00, 1 day before: Google sends its email. Horion shows no notification")
        d.check(!m.meetingAlerts.contains { $0.event.title == "Flat dinner" }, "no notification 1 day before")
        d.hold(3.0)
        d.play(0.5) { m.setNow(e.start.addingTimeInterval(-600)) }
        d.say("Sunday 18:50, 10 min before: the popup reminder shows the notification")
        d.check(m.meetingAlerts.contains { $0.event.title == "Flat dinner" }, "the 10 min reminder shows the notification")
        d.hold(3.0)
        d.say("The event's reminders: only 10 min before (the email stays at Google)")
        if WalkthroughV4.openOnGrid(d, m, "Flat dinner", day: 6) { d.hold(3.5) }
        d.endCaption()
    }
}

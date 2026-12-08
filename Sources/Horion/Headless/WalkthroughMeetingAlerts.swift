import AppKit
import SwiftUI
import HorionKit

/// `--walkthrough meeting-alerts`: the meeting notifications (design/mockup-v23) on the demo Thursday, 1 Oct 2026.
/// Office hours (17:00, Google Meet) and Client call (17:30, Zoom) each have a 10 min reminder. The clock moves with `setNow`;
/// the notifications come from the model's own rules (`refreshMeetingAlerts`). A click on ✕ or Join calls what the button calls
/// (`simulatedClick`: in the app the notifications have their own window, here the app window's AppKit views take the click); ⌃⌘J goes through `MenuBarHotKey.fire(.join)`, as the Carbon hot key does. In the app the notifications float at the top
/// right of the screen; here they sit at the top right of the window.
@MainActor
enum WalkthroughMeetingAlerts {
    static func root(_ m: AppModel) -> AnyView {
        AnyView(ZStack(alignment: .topTrailing) {
            RootView()
            MeetingAlertStack().ignoresSafeArea()
        }.environment(m))
    }

    static func run(_ d: Driver, _ m: AppModel) {
        let day = m.math.date(year: 2026, month: 10, day: 1, hour: 0, minute: 0)
        func at(_ h: Int, _ min: Int) { d.play(0.5) { m.setNow(m.math.date(on: day, minutes: h * 60 + min)) } }
        func top() -> MeetingAlert? { m.meetingAlerts.first }
        MenuBarHotKey.onJoin = { if let a = m.meetingAlerts.first(where: \.canJoin) { m.joinMeetingAlert(a) } }
        let w = d.size.width
        // The top notification's buttons, window points (top-left origin): ✕ is 26 wide at the card's right, Join left of it.
        let close = CGPoint(x: w - MeetingAlertPanel.shadowSide - 12 - 13, y: MeetingAlertPanel.top + 28)
        let join = CGPoint(x: close.x - 13 - 8 - 60, y: close.y)
        let why = "the notifications have their own window in the app; here AppKit views of the app window under them take the click"

        d.section("Meeting notifications")
        at(16, 44)
        d.say("16:44. Office hours at 17:00 has a Meet call")
        d.check(m.meetingAlerts.isEmpty, "no notification before the reminder")
        d.moveCursor(to: CGPoint(x: w - 300, y: 300), duration: 0.4)
        d.hold(1.6)

        at(16, 50)
        d.say("16:50. The 10 min reminder: no Join yet")
        d.check(top()?.event.title == "Office hours" && top()?.canJoin == false, "the reminder shows without Join")
        d.hold(2.2)

        at(16, 55)
        d.say("16:55. 5 min before: Join")
        d.check(top()?.canJoin == true, "Join from 5 min before")
        d.hold(2.2)

        d.say("Join from any app", keys: ["\u{2303}", "\u{2318}", "J"])
        d.play(0.6) { MenuBarHotKey.fire(.join) }
        d.check(m.meetingAlerts.isEmpty, "⌃⌘J joins the call and the notification goes")
        d.hold(1.8)

        at(17, 20)
        d.say("17:20. Client call at 17:30: its reminder")
        d.check(top()?.event.title == "Client call" && top()?.canJoin == false, "the next call's reminder shows")
        d.hold(1.8)
        d.say("\u{2715} closes it")
        d.simulatedClick(at: close, why: why) { if let a = top() { m.closeMeetingAlert(a) } }
        d.check(m.meetingAlerts.isEmpty, "✕ closes the notification")
        d.hold(1.4)

        at(17, 25)
        d.say("17:25. Closed, so it stays away")
        d.check(m.meetingAlerts.isEmpty, "a closed notification stays closed until the next reminder")
        d.hold(1.8)

        at(17, 29)
        d.say("17:29. 1 min before: Join comes back")
        d.check(top()?.event.title == "Client call" && top()?.canJoin == true, "the 1 min Join notification")
        d.hold(2.0)
        d.say("Click Join")
        d.simulatedClick(at: join, why: why) { if let a = top() { m.joinMeetingAlert(a) } }
        d.check(m.meetingAlerts.isEmpty, "Join opens the call and the notification goes")
        d.hold(2.0)
        d.endCaption()
        MenuBarHotKey.onJoin = nil
    }
}

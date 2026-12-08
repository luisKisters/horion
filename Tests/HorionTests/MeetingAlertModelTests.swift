import Testing
import Foundation
@testable import Horion
import HorionKit

/// The model side of the meeting notifications on the demo Thursday (1 Oct 2026): Office hours at 17:00 (Meet) and
/// Client call at 17:30 (Zoom), each with a 10 min reminder.
@Suite("Meeting notifications in the model") @MainActor
struct MeetingAlertModelTests {
    func model(at time: String) -> AppModel {
        let m = AppModel(store: DemoStore(), options: LaunchOptions.parse(["Horion", "--demo", "--freeze-clock"]), persist: false)
        m.setNow(LaunchOptions.parseNow(time)!)
        return m
    }

    @Test func hidingACalendarKeepsAClose() throws {
        let m = model(at: "2026-10-01T16:55")
        let a = try #require(m.meetingAlerts.first { $0.event.title == "Office hours" })
        m.closeMeetingAlert(a)
        #expect(m.meetingAlerts.isEmpty)
        m.toggleCalendar(a.event.calendarID)
        m.toggleCalendar(a.event.calendarID)
        #expect(m.meetingAlerts.isEmpty, "shown again, the closed notification stays closed until the next reminder")
        m.setNow(LaunchOptions.parseNow("2026-10-01T16:59")!)
        #expect(m.meetingAlerts.first?.event.title == "Office hours", "the 1 min Join notification still comes")
    }

    @Test func hidingACalendarKeepsAJoin() throws {
        let m = model(at: "2026-10-01T17:29")
        let a = try #require(m.meetingAlerts.first { $0.event.title == "Client call" })
        m.meetingJoined(a.event)      // what an opened call does (`joinCall` opens the browser here, so it is not called)
        m.toggleCalendar(a.event.calendarID)
        m.toggleCalendar(a.event.calendarID)
        m.setNow(LaunchOptions.parseNow("2026-10-01T17:31")!)
        #expect(!m.meetingAlerts.contains { $0.event.title == "Client call" }, "a joined call never notifies again")
    }

    @Test func savedClashTurnsJoinOffAndItsSwitchStaysOff() throws {
        var s = AppSettings()
        s.appShortcut = .joinDefault
        s.joinShortcut = .joinDefault
        let loaded = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s))
        #expect(loaded.appShortcut == .joinDefault, "the saved key is kept")
        #expect(!loaded.joinShortcut.on, "Join starts off")
        #expect(!loaded.joinShortcut.canTurnOn(among: [loaded.menuShortcut, loaded.appShortcut]), "and its switch cannot turn it on")
        var app = loaded.appShortcut; app.on = false
        #expect(loaded.joinShortcut.canTurnOn(among: [loaded.menuShortcut, app]), "with the app key off, it can")
        // Re-recorded to another key, then Reset: back to ⌃⌘J, but off while the app key has it.
        let reset = GlobalShortcut.reset(to: .joinDefault, among: [loaded.menuShortcut, loaded.appShortcut])
        #expect(reset.sameKeys(.joinDefault) && !reset.on)
        #expect(GlobalShortcut.reset(to: .joinDefault, among: [loaded.menuShortcut, app]).on)
    }
}

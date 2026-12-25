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

    /// A Mac with its own calendars and the demo Google account, on the Wednesday of Lunch with Theo (14:00, Google, no call, 10 min before).
    func withGoogle(_ mac: CountingStore) async throws -> AppModel {
        let m = AppModel(store: CompositeStore(base: mac), options: LaunchOptions.parse(["Horion", "--demo", "--freeze-clock"]), persist: false)
        _ = try await m.connectDemoGoogleAndWait()
        return m
    }
    let beforeLunch = LaunchOptions.parseNow("2026-09-30T13:50")!

    @Test func aGoogleEventWithoutACallReminds() async throws {
        let m = try await withGoogle(CountingStore())
        m.setNow(beforeLunch)
        let a = try #require(m.meetingAlerts.first { $0.event.title == "Lunch with Theo" })
        #expect(a.call == nil && !a.canJoin)
        m.settings.remindsOf = .calls
        #expect(!m.meetingAlerts.contains { $0.call == nil }, "calls only")
        m.settings.remindsOf = .all
        #expect(m.meetingAlerts.contains(a))
        m.toggleCalendar(a.event.calendarID)
        #expect(!m.meetingAlerts.contains(a), "a hidden calendar says nothing")
        m.settings.remindsOf = .nothing
        #expect(m.meetingAlerts.isEmpty)
    }

    @Test func whatMacOSAnnouncesIsNotSaidTwice() async throws {
        let mac = CountingStore()
        let cal = try #require(mac.defaultCalendarID)
        func add(_ title: String, uid: String?) throws {
            var e = CalendarEvent(calendarID: cal, title: title, start: beforeLunch.addingTimeInterval(600), end: beforeLunch.addingTimeInterval(4200), reminders: [10])
            e.externalID = uid
            _ = try mac.create(e, notify: false)
        }
        try add("Only on this Mac", uid: nil)
        try add("Lunch with Theo", uid: "c3@google.com")
        let m = try await withGoogle(mac)
        m.setNow(beforeLunch)
        #expect(!m.meetingAlerts.contains { $0.event.title == "Only on this Mac" })
        #expect(!m.meetingAlerts.contains { $0.event.title == "Lunch with Theo" }, "macOS has the same event with a reminder")
    }

    @Test func theOldSwitchForCallsStaysOff() throws {
        func read(_ json: String) throws -> AppSettings.RemindsOf { try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8)).remindsOf }
        #expect(try read("{\"meetingNotifications\":false}") == .nothing)
        #expect(try read("{\"meetingNotifications\":true}") == .all && read("{}") == .all)
        var s = AppSettings(); s.remindsOf = .calls
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s)).remindsOf == .calls)
    }

    @Test func awayTwiceInAShortTimeIsOneAbsence() {
        let m = model(at: "2026-10-04T12:00")
        // the reminder comes at 13:00: the screen went off at 12:00, was on for a minute at 14:00, and is on again from 15:00
        func at(_ h: Int, _ min: Int = 0) -> Date { LaunchOptions.parseNow(String(format: "2026-10-04T%02d:%02d", h, min))! }
        let e = CalendarEvent(id: "x", calendarID: "c", title: "x", start: at(19), end: at(20), reminders: [360])
        m.screenWentOff(at: at(12)); m.screenCameOn(at: at(14)); m.screenWentOff(at: at(14, 1)); m.screenCameOn(at: at(15))
        #expect(m.alertState.away == DateInterval(start: at(12), end: at(15)))
        #expect(MeetingAlerts.active(events: [e], now: at(15, 5), closed: [:], leadMinute: true, away: m.alertState.away).count == 1)
        m.screenWentOff(at: at(16)); m.screenCameOn(at: at(17))
        #expect(m.alertState.away == DateInterval(start: at(16), end: at(17)))
    }
}

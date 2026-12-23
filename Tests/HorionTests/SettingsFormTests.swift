import Testing
import Foundation
import HorionKit
@testable import Horion

/// Settings by keyboard, and what its rows change.
@MainActor
@Suite("Settings: rows and keys")
struct SettingsFormTests {
    private func press(_ m: AppModel, _ code: UInt16, shift: Bool = false) { #expect(m.settingsKey(KeyInput(characters: "", keyCode: code, shift: shift))) }
    private func go(_ m: AppModel, to id: String) {
        for _ in m.settingsStops where m.settingsFocus.at != id { press(m, ShortcutResolver.keyTab) }
        #expect(m.settingsFocus.at == id)
    }

    @Test func everyControlOfEveryPageIsReachedAndTheEndsWrap() {
        let m = makeModelV4()
        for page in SettingsPage.allCases {
            m.services.settingsPage = page
            m.settingsFocus.at = nil
            let ids = m.settingsStops.map(\.id)
            #expect(Set(ids).count == ids.count && ids.first == "pages")
            var seen: [String] = []
            for _ in ids { press(m, ShortcutResolver.keyDown); seen.append(m.settingsFocus.at ?? "-") }
            #expect(seen == ids, "\(page)")
            press(m, ShortcutResolver.keyTab)
            #expect(m.settingsFocus.at == "pages")
            press(m, ShortcutResolver.keyTab, shift: true)
            #expect(m.settingsFocus.at == ids.last)
        }
    }

    @Test func arrowsChooseAndReturnPresses() {
        let m = makeModelV4()
        press(m, ShortcutResolver.keyRight)                       // no stop yet: the page
        #expect(m.services.settingsPage == .calendars)
        press(m, ShortcutResolver.keyLeft)
        press(m, ShortcutResolver.keyLeft)
        #expect(m.services.settingsPage == .general)
        go(m, to: "length")
        press(m, ShortcutResolver.keyLeft)
        #expect(m.settings.defaultDurationMinutes == 45)
        go(m, to: "declined")
        press(m, ShortcutResolver.keyReturn)
        press(m, ShortcutResolver.keyRight)                       // a switch has no left and right
        #expect(!m.settings.showDeclined)
    }

    @Test func aSwitchThatDoesNothingIsSkipped() {
        let m = makeModelV4()
        #expect(m.settingsStops.contains { $0.id == "minute" })
        m.settings.meetingNotifications = false
        #expect(!m.settingsStops.contains { $0.id == "minute" })
    }

    @Test func theChosenWeekStartWinsOverTheSystem() throws {
        let m = makeModelV4()
        m.settings.firstWeekday = 1
        #expect(m.math.calendar.firstWeekday == 1 && m.math.calendar.component(.weekday, from: m.visibleDays[0]) == 1)
        let saved = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(m.settings))
        #expect(saved.firstWeekday == 1)
        m.settings.firstWeekday = nil
        #expect(m.math.calendar.firstWeekday == DemoDataV4.math.calendar.firstWeekday)
    }

    /// Settings keeps its keys while a shortcut is recorded: the recorder needs them.
    @Test func recordingTakesTheKeys() {
        let m = makeModelV4()
        m.services.settingsPage = .shortcuts
        go(m, to: "keys:menu")
        press(m, ShortcutResolver.keyReturn)
        #expect(m.settingsFocus.recording == "keys:menu")
        #expect(!m.settingsKey(KeyInput(characters: "", keyCode: ShortcutResolver.keyTab)))
    }

    /// Through the router: while a shortcut is recorded, Esc and every other key belong to the recorder.
    @Test func theRouterLeavesKeysToTheRecorder() {
        let m = makeModelV4()
        m.overlay = .settings
        m.settingsFocus.recording = "keys:menu"
        #expect(!KeyRouter().handle(KeyInput(characters: "\u{1B}", keyCode: ShortcutResolver.keyEscape), typing: false, window: nil, model: m))
        #expect(m.overlay == .settings)
    }

    @Test func aControlThatGoesAwayHandsTheKeyboardToTheNextOne() {
        let m = makeModelV4()
        go(m, to: "minute")
        m.settings.meetingNotifications = false
        press(m, ShortcutResolver.keyLeft)                        // not the page switch
        #expect(m.services.settingsPage == .general && m.settingsFocus.at == "remind")
    }

    /// Older builds saved lengths that are not offered any more: none is chosen, and the arrow takes the first.
    @Test func aValueFromAnOlderBuildShowsAsNoChoice() {
        let m = makeModelV4()
        m.settings.defaultDurationMinutes = 90
        go(m, to: "length")
        #expect(m.settings.defaultDurationMinutes == 90)
        press(m, ShortcutResolver.keyRight)
        #expect(m.settings.defaultDurationMinutes == 30)
    }
}

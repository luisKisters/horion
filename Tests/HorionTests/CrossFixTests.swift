import Testing
import Foundation
import HorionKit
@testable import Horion

@MainActor
@Suite("Cross-cutting fixes")
struct CrossFixTests {
    @Test func demoModePinsTwentyFourHourMondayWeeks() {
        let m = makeModel()
        #expect(m.use24h && m.fmt.time(DemoDataV4.now) == "15:10")
        #expect(m.math.calendar.firstWeekday == 2 && m.visibleStart == DemoDataV4.weekStart)
    }
    @Test func realModeFollowsTheSystemLocale() {
        var o = LaunchOptions(); o.freezeClock = true; o.now = DemoDataV4.now
        let m = AppModel(store: DemoStore(), options: o, persist: false)
        #expect(m.use24h == Fmt.uses24h(.current))
        #expect(m.math.calendar.firstWeekday == Calendar.autoupdatingCurrent.firstWeekday)
        #expect(m.math.timeZone == TimeZone.current)
    }
    @Test func theLookFollowsMacOSUnlessItIsChosen() throws {
        func look(_ v: String) throws -> AppearanceSetting { try JSONDecoder().decode(AppSettings.self, from: Data(#"{"appearance":"\#(v)"}"#.utf8)).appearance }
        #expect(try look("System") == .auto && look("Dark") == .dark && look("Light") == .light && look("?") == .auto && AppSettings().appearance == .auto)
        let m = makeModel()
        m.settings.appearance = .auto
        #expect(!m.isPaper)
        m.systemIsLight = true
        #expect(m.isPaper)
        m.settings.appearance = .dark
        #expect(!m.isPaper)
    }
    @Test func droppedLocaleSettingsAreNotSaved() throws {
        let json = String(decoding: try JSONEncoder().encode(AppSettings()), as: UTF8.self)
        #expect(!json.contains("use24h") && !json.contains("weekStartsOnMonday") && !json.contains("firstVisibleHour"))
        #expect(json.contains("showDeclined") && AppSettings().showDeclined)
    }
}

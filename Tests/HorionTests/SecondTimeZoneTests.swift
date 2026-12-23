import Testing
import Foundation
import HorionKit
@testable import Horion

@MainActor
@Suite("A second time zone beside the hours")
struct SecondTimeZoneTests {
    let math = CalendarMath()      // Berlin
    func minutes(_ zone: String, _ y: Int, _ mo: Int, _ d: Int, _ h: Int) -> Int? {
        SecondZone(zone)?.minutes(on: math.date(year: y, month: mo, day: d), at: h * 60, math: math)
    }

    @Test func theTimeThere() {
        #expect(minutes("Asia/Tokyo", 2026, 1, 5, 9) == 17 * 60)
        #expect(minutes("Asia/Tokyo", 2026, 1, 5, 20) == 4 * 60)      // the next day there
        #expect(minutes("Asia/Kolkata", 2026, 1, 5, 9) == 13 * 60 + 30)
        #expect(minutes("Nowhere/Land", 2026, 1, 5, 9) == nil && SecondZone(nil) == nil)
    }

    /// Berlin leaves summer time on 25 October 2026, New York a week later: one hour less between them in that week.
    @Test func clockChanges() {
        #expect(minutes("America/New_York", 2026, 10, 24, 15) == 9 * 60)
        #expect(minutes("America/New_York", 2026, 10, 26, 15) == 10 * 60)
        #expect(minutes("America/New_York", 2026, 11, 2, 15) == 9 * 60)
        // on the day itself: before and after the change
        #expect(minutes("Asia/Tokyo", 2026, 3, 29, 1) == 9 * 60 && minutes("Asia/Tokyo", 2026, 3, 29, 3) == 10 * 60)
        // now, in the second 02:30 of the night in October: 01:30 UTC
        #expect(SecondZone("UTC")?.minutes(at: math.date(year: 2026, month: 10, day: 25, hour: 1).addingTimeInterval(2.5 * 3600)) == 90)
    }

    @Test func shortNames() {
        let jan = math.date(year: 2026, month: 1, day: 5), jul = math.date(year: 2026, month: 7, day: 6)
        let name = { (id: String, d: Date) in SecondZone.shortName(TimeZone(identifier: id)!, at: d) }
        #expect(name("Europe/Berlin", jan) == "CET" && name("Europe/Berlin", jul) == "CEST")
        #expect(name("America/New_York", jan) == "EST" && name("America/New_York", jul) == "EDT")
        #expect(name("Asia/Singapore", jan) == "GMT+8")
    }

    @Test func offByDefaultChosenAndTakenBack() throws {
        let m = makeModelV4()
        #expect(m.secondZone == nil && m.gutterWidth == Theme.gutterWidth)
        m.run(.secondTimeZone)
        #expect(m.overlay == .command && m.chromeState.paletteMode == .zone && !m.paletteRows.contains { $0.title == "Off" })
        m.setPaletteQuery("tokyo")
        #expect(m.paletteRows.first?.title == "Tokyo")
        m.runPaletteSelection()
        #expect(m.overlay == nil && m.settings.secondTimeZone == "Asia/Tokyo" && m.gutterWidth > Theme.gutterWidth)
        m.run(.secondTimeZone)
        m.settings.secondTimeZone = "America/Chicago"      // not one of the large cities
        #expect(m.paletteRows.prefix(2).map(\.title) == ["Off", "Chicago"] && m.paletteRows[1].shown)
        m.setPaletteQuery("off")
        #expect(m.paletteRows.first?.title == "Off")
        m.runPaletteSelection()
        #expect(m.secondZone == nil && m.gutterWidth == Theme.gutterWidth)
        m.openPalette(.zone); m.setPaletteQuery("utc")
        #expect(m.paletteRows.first?.title == "UTC")
    }

    @Test func settingsKeepIt() throws {
        var s = AppSettings(); s.secondTimeZone = "Asia/Tokyo"
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(s)) == s)
        let m = makeModelV4()
        m.openPalette(.zone)
        let row = try #require(m.settingsForm(.general).flatMap(\.rows).first { $0.title == "Second time zone" })
        guard case .button("Choose\u{2026}", _, _) = try #require(row.controls.first).kind else { Issue.record("it says Choose"); return }
    }

    /// Every time fits in the room it has, the pill too.
    @Test(arguments: [true, false]) func everyTimeFits(use24h: Bool) {
        let m = makeModelV4(); m.use24h = use24h; m.settings.secondTimeZone = "Asia/Kolkata"
        for t in stride(from: 0, to: 1440, by: 15) {
            #expect(TextCache.line(m.fmt.secondGutter(minutes: t), .hourBold).width + 10 <= m.secondGutterWidth + 5, "\(m.fmt.secondGutter(minutes: t))")
        }
    }
}

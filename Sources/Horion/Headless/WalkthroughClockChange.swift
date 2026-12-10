import AppKit
import SwiftUI
import HorionKit

/// `--walkthrough clock-change` (HORION-41): week numbers with a Sunday week start, and a drag on 25 Oct 2026,
/// the day the clocks go back in Berlin (03:00 becomes 02:00).
@MainActor
enum WalkthroughClockChange {
    static func run(_ d: Driver, _ m: AppModel) {
        let monday = m.math
        d.section("Week numbers with a Sunday start")
        d.say("Week numbers on, the week starts on Sunday (as for a US Mac)")
        m.settings.showWeekNumbers = true
        m.math = CalendarMath(timeZone: monday.timeZone, firstWeekday: 1)
        m.go(to: m.math.date(year: 2026, month: 10, day: 4))
        d.settle(6)
        d.frame(hold: 1.5)
        let sun4 = m.math.date(year: 2026, month: 10, day: 4)
        d.say("Sun 4 Oct to Sat 10 Oct: week 41, the week of its Monday")
        d.check(m.isoWeek(sun4) == 41, "the row from Sun 4 Oct is week 41 (shown: \(m.isoWeek(sun4)))")
        d.frame(hold: 3.5)

        d.section("Drag on the day the clocks go back")
        m.math = monday
        m.go(to: m.math.date(year: 2026, month: 10, day: 25))
        WalkthroughV4.scrollGrid(d, m, to: 0)
        d.say("Sun 25 Oct: at 03:00 the clocks go back to 02:00")
        d.frame(hold: 1.5)
        d.drag(from: d.gridPoint(day: 6, minute: 60 + 2), to: d.gridPoint(day: 6, minute: 115))
        let deadline = Date().addingTimeInterval(4)
        while !(d.win.window.firstResponder is NSTextView) && Date() < deadline {
            m.requestTitleFocus()
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        }
        d.say("A new event from 01:00 to 02:00", keys: ["\u{21A9}"])
        d.type("Night train")
        d.play(0.4) { d.special("return") }
        d.settle(6)
        d.frame(hold: 1.0)
        guard let id = m.store.events(in: DateInterval(start: m.visibleDays[6], end: m.math.addDays(m.visibleDays[6], 1)))
            .first(where: { $0.title == "Night train" })?.id else { d.check(false, "Night train is saved"); return }
        d.check(m.fmt.time(m.event(id: id)!.start) == "01:00", "Night train starts at 01:00")
        d.say("Drag it down two hours, to 03:00")
        d.drag(from: d.gridPoint(day: 6, minute: 80), to: d.gridPoint(day: 6, minute: 200), duration: 1.2)
        d.settle(6)
        let start = m.fmt.time(m.event(id: id)!.start)
        d.say("Saved at \(start), where it was dropped")
        d.check(start == "03:00", "Night train is saved at 03:00 (saved: \(start))")
        d.frame(hold: 3.0)
        d.endCaption()
    }
}

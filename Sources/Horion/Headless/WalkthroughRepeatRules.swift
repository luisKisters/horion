import Foundation
import HorionKit

/// `--walkthrough repeat-rules` (HORION-20): a rule Horion can hold opens the Repeat menu; a rule it cannot hold all of
/// ("monthly on the first Sunday, 10 times") is read-only, with a link to Google Calendar, and nothing writes it.
@MainActor
enum WalkthroughRepeatRules {
    static func run(_ d: Driver, _ m: AppModel) {
        d.section("Repeat rules survive an edit")
        SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll); d.settle(); d.frame(hold: 0.6)
        guard let run = SnapshotV4.event(m, "g1") else { d.check(false, "Long run is in the demo week"); return }
        d.say("Long run repeats every Sunday: a rule Horion can hold")
        d.clickGrid(d.gridPoint(day: 6, minute: Double(m.math.minutesSinceMidnight(run.start) + 30)))
        if m.selectedEvent?.id != run.id { m.select(eventID: run.id) }
        d.check(m.selectedEvent?.title == "Long run" && m.selectedEvent?.ruleEditable == true, "Long run is open, its rule can be edited")
        d.hold(1.4)
        let row = CGPoint(x: 1199, y: 174)
        d.say("Click the Repeat row: the menu opens")
        d.click(at: row) { m.openRepeatMenu() }
        d.check(m.panelMenus.open == .repeats, "the Repeat menu opens")
        d.hold(1.6)
        d.say("Esc closes it", keys: ["esc"])
        d.play(0.3) { m.closePanelMenu() }
        d.hold(0.6)

        d.section("A rule made in Google Calendar")
        d.say("Now the series comes from Google: monthly on the first Sunday, 10 times")
        d.play(0.4) {
            var e = m.selectedEvent ?? run
            e.recurrence = RRule.parse("RRULE:FREQ=MONTHLY;BYDAY=1SU;COUNT=10")
            e.webLink = URL(string: "https://calendar.google.com/calendar/event?eid=demo")
            _ = try? m.store.update(e, span: .all); m.storeChanged(); m.select(eventID: e.id)
        }
        let rule = m.selectedEvent?.recurrence
        d.check(rule?.isHeld == false && PanelText.editorRepeats(m.selectedEvent!, m.fmt) == "Custom rule", "the row says Custom rule")
        d.say("Before, this showed as \"Every month on day 4\" and could be changed")
        d.hold(2.0)
        d.say("Now: \"Custom rule\", read-only, with a link to edit it in Google Calendar")
        d.moveCursor(to: CGPoint(x: 1303, y: 174), duration: 0.5)
        d.hold(2.0)
        d.say("Click the row: no menu opens, so the rule cannot be cut down")
        d.click(at: row) { m.openRepeatMenu() }
        d.check(m.panelMenus.open == nil, "no Repeat menu for a rule Horion cannot hold")
        d.hold(1.4)
        d.say("Tab skips the row too")
        d.check(!m.panelStops.contains(.repeats), "the Repeat row is no Tab stop")
        d.hold(1.2)
        d.say("And no step writes it: the rule is still the one Google has")
        d.play(0.3) {
            m.stepCustomRepeat("rep:every", by: 1); m.writeHeldRule()
            m.pickRepeat(RepeatRules.rule(.daily, start: run.start, math: m.math))
        }
        d.check(m.overlay == nil && m.selectedEvent?.recurrence == rule, "the rule is unchanged")
        d.hold(1.6)
        d.endCaption()
    }
}

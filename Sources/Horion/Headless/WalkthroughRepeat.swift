import AppKit
import HorionKit

/// `--walkthrough repeat` (HORION-25): the Repeat menu. No time zone field; Esc cancels the custom steps, Return keeps them; an event
/// with guests holds a new rule until Send update; a new rule asks first, also on a series' last event.
@MainActor
enum WalkthroughRepeat {
    static func run(_ d: Driver, _ m: AppModel) {
        typealias W = WalkthroughV4
        guard let demo = m.store as? DemoStore else { d.check(false, "the demo store"); return }
        W.scrollGrid(d, m, to: SnapshotV4.defaultScroll + 4 * DemoDataV4.hourHeight)
        d.settle(4)
        func openRepeat() {
            if let p = W.menuSpot(m, .repeats, fx: 0.3) { d.click(at: p) { m.openRepeatMenu() } }
            d.settle(3)
        }
        func toCustomRow() {
            for _ in 0..<8 where m.panelMenus.highlight != "rep:every" { d.play(0.2) { d.special("down") } }
        }

        d.section("Esc cancels the custom steps")
        guard W.openOnGrid(d, m, "Flat dinner", day: 6) else { return }
        d.say("Flat dinner: no time zone field next to All day any more")
        d.check(!m.panelStops.contains(.timeZone), "the time zone field is hidden")
        d.hold(1.6)
        let rule = m.selectedEvent?.recurrence
        d.say("Open Repeat, go to Custom")
        openRepeat()
        d.check(m.panelMenus.open == .repeats, "the Repeat menu is open")
        toCustomRow()
        d.say("Every 3 weeks", keys: ["\u{2192}", "\u{2192}"])
        d.play(0.3) { d.special("right") }
        d.play(0.3) { d.special("right") }
        d.check(m.selectedEvent?.recurrence?.interval == 3, "the steps show: every 3 weeks")
        d.hold(0.8)
        d.say("Esc cancels the steps", keys: ["esc"])
        d.play(0.4) { d.special("esc") }
        d.check(m.panelMenus.open == nil && m.selectedEvent?.recurrence == rule && m.selectedUnsent == nil, "Esc: still every week, nothing changed")
        d.hold(1.4)

        d.section("Return keeps them; guests hear only with Send update")
        let notices = demo.notices.count
        d.say("Again: every 2 weeks, then Return", keys: ["\u{2192}", "\u{21A9}"])
        openRepeat()
        toCustomRow()
        d.play(0.3) { d.special("right") }
        d.play(0.4) { d.special("return") }
        d.check(m.selectedUnsent?.edited.recurrence?.interval == 2 && demo.notices.count == notices,
                "the new rule waits with the other edits: Not sent yet, nobody told")
        d.say("Flat dinner has guests: the rule waits for Send update")
        d.hold(1.8)
        if let p = W.menuSpot(m, .send, fx: 0.4) {
            W.probe(d, "split:Send update", at: p, hold: 0.3)
            d.click(at: p) { HoverProbe.shared.target = nil; m.sendUnsent(notify: true) }
        }
        let saved = m.store.searchCorpus(around: m.now).first { $0.id == m.selectedEventID }
        d.check(m.selectedUnsent == nil && saved?.recurrence?.interval == 2 && demo.notices.last?.notify == true,
                "Send update writes the rule once and tells the guests")
        d.hold(1.4)
        d.play(0.3) { m.toast = nil }

        d.section("A new rule asks first, also on the last event")
        guard W.openOnGrid(d, m, "Reading", day: 2) else { return }
        d.say("Reading, Wednesday: every day")
        openRepeat()
        W.pick(d, m, "rep:daily") { m.pickRepeat(RepeatRules.rule(.daily, start: m.selectedEvent!.start, math: m.math)) }
        d.settle(4)
        d.check(Walkthrough.placed(m, "Reading", day: 5) != nil, "Reading repeats every day")
        d.hold(0.8)
        d.say("From Friday on: does not repeat, This and following", keys: ["\u{2192}", "\u{21A9}"])
        guard W.openOnGrid(d, m, "Reading", day: 4) else { return }
        openRepeat()
        W.pick(d, m, "rep:none") { m.pickRepeat(nil) }
        d.settle(3)
        d.play(0.3) { d.special("right") }
        d.play(0.5) { d.special("return") }
        d.settle(4)
        d.check(Walkthrough.placed(m, "Reading", day: 5) == nil && Walkthrough.placed(m, "Reading", day: 3) != nil, "the series is Wednesday and Thursday now")
        d.hold(0.8)
        d.say("Thursday is the last event: Does not repeat asks first")
        guard W.openOnGrid(d, m, "Reading", day: 3) else { return }
        let thu = m.selectedEventID ?? ""
        openRepeat()
        W.pick(d, m, "rep:none") { m.pickRepeat(nil) }
        d.settle(3)
        d.check(m.overlay == .editRecurring(thu), "the question opens on the last event too")
        d.hold(2.0)
        d.say("Esc: nothing changes", keys: ["esc"])
        d.play(0.4) { d.special("esc") }
        d.check(m.overlay == nil && Walkthrough.placed(m, "Reading", day: 2) != nil, "Esc keeps the series")
        d.hold(1.0)
        d.endCaption()
    }
}

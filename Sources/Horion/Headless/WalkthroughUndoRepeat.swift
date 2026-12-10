import AppKit
import SwiftUI
import HorionKit

/// `--walkthrough undo-repeat` (HORION-21): a new weekly event, one occurrence deleted and put back with Cmd-Z, then Cmd-Z on the
/// new event takes the whole series away, in every week.
@MainActor
enum WalkthroughUndoRepeat {
    static let title = "Team sync"

    static func run(_ d: Driver, _ m: AppModel) {
        func all() -> [CalendarEvent] { m.store.searchCorpus(around: m.now).filter { $0.title == title } }

        d.section("A new weekly event")
        d.say("Drag to create an event")
        d.drag(from: d.gridPoint(day: 2, minute: 16 * 60), to: d.gridPoint(day: 2, minute: 17 * 60))
        d.check(m.isDraftOpen, "drag opens a draft")
        let deadline = Date().addingTimeInterval(4)
        while !(d.win.window.firstResponder is NSTextView) && Date() < deadline {
            m.requestTitleFocus()
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        }
        d.type(title)
        d.check(m.draft?.title == title, "title typed (\(m.draft?.title ?? "nil"))")
        d.say("Repeat: Weekly")
        if let r = m.panelMenus.frames["row:repeats"] {
            d.click(at: CGPoint(x: r.minX + 60, y: r.midY)) { m.openRepeatMenu() }
        }
        d.settle(3)
        d.check(m.panelMenus.open == .repeats, "the Repeat menu opens")
        d.hold(0.4)
        WalkthroughV4.pick(d, m, "rep:weekly") { m.repeatChoices.first { $0.key == "rep:weekly" }?.run() }
        d.check(m.draft?.recurrence?.frequency == .weekly, "the draft repeats weekly")
        d.hold(0.6)
        d.say("Return saves it", keys: ["\u{21A9}"])
        d.play(0.6) { d.special("return") }
        d.check(all().count > 4, "the weekly series is saved (\(all().count) events)")
        d.hold(0.6)
        d.say("Next week: it repeats", keys: ["J"])
        d.play(0.6) { d.key("j") }
        guard let next = Walkthrough.placed(m, title, day: 2) else { d.check(false, "\(title) shows next week"); return }
        d.hold(0.8)

        d.section("Delete one, then undo")
        d.say("Delete only this one", keys: ["\u{232B}"])
        d.clickGrid(Walkthrough.centerOf(d, next))
        d.check(m.selectedEventID == next.event.id, "click selects next week's \(title)")
        d.play(0.5) { d.special("delete") }
        d.check(m.overlay == .deleteRecurring(next.event.id), "the dialog asks: this event or all")
        d.hold(1.0)
        d.say("This event", keys: ["\u{21A9}"])
        d.play(0.5) { d.special("return") }
        d.check(Walkthrough.placed(m, title, day: 2) == nil, "only this week's one is gone")
        d.hold(0.8)
        let count = all().count
        d.say("Undo", keys: ["\u{2318}", "Z"])
        d.play(0.5) { d.key("z", cmd: true) }
        d.settle(3)
        d.check(m.layout.timed[2].filter { $0.event.title == title }.count == 1, "it comes back once, not twice")
        d.check(all().count == count + 1, "no second series (\(count) -> \(all().count))")
        d.hold(1.0)
        d.play(0.3) { m.dismissToast(); m.deselect() }

        d.section("Undo the new event")
        d.say("Undo again: the new event goes", keys: ["\u{2318}", "Z"])
        d.play(0.5) { d.key("z", cmd: true) }
        d.settle(3)
        d.check(Walkthrough.placed(m, title, day: 2) == nil, "gone from the week on screen (the 2nd)")
        d.hold(0.8)
        d.say("Every week, not only the first", keys: ["J"])
        d.play(0.6) { d.key("j") }
        d.check(Walkthrough.placed(m, title, day: 2) == nil, "gone from the 3rd week")
        d.hold(0.8)
        d.say("And the first week too", keys: ["K"])
        d.play(0.4) { d.key("k") }
        d.play(0.4) { d.key("k") }
        d.check(Walkthrough.placed(m, title, day: 2) == nil, "gone from the first week")
        d.check(all().isEmpty, "no \(title) left anywhere (\(all().count))")
        d.hold(1.2)
        d.endCaption()
    }
}

import AppKit
import SwiftUI
import HorionKit

/// `--walkthrough keep-typed` (HORION-22): a failed save keeps the new event, quit saves the last typed text, a failed text save shows
/// what is stored. The demo calendar never fails, so the tour makes it refuse saves (`DemoStore.failWrites`). A tour cannot press the
/// real ⌘Q: it calls the first step of quit (`prepareForQuit`) the way the app does.
@MainActor
enum WalkthroughKeepTyped {
    static func run(_ d: Driver, _ m: AppModel) {
        guard let demo = m.store as? DemoStore else { d.check(false, "the demo store"); return }
        func focusTitle() {
            let deadline = Date().addingTimeInterval(4)
            while !(d.win.window.firstResponder is NSTextView) && Date() < deadline {
                m.requestTitleFocus()
                RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            }
        }
        func stored(_ id: String) -> CalendarEvent? {
            m.store.events(in: DateInterval(start: m.math.addDays(m.visibleDays[0], -7), end: m.math.addDays(m.visibleDays[0], 14))).first { $0.id == id }
        }

        d.section("A failed save keeps the new event")
        d.say("C makes a new event", keys: ["C"])
        d.play(0.6) { d.key("c") }
        d.check(m.isDraftOpen, "a new event is open")
        focusTitle()
        d.type("Design review")
        d.hold(0.6)
        d.say("Simulated: the calendar now refuses every save")
        demo.failWrites = true
        d.hold(1.4)
        d.say("Return saves: the save fails, the new event stays open", keys: ["\u{21A9}"])
        d.play(0.6) { d.special("return") }
        let id = m.draft?.id ?? ""
        d.check(m.isDraftOpen && m.draft?.title == "Design review", "the new event stays open with its title (\(m.draft?.title ?? "nil"))")
        d.check(m.toast?.text.contains("Your changes are kept") == true, "the toast says the changes are kept (\(m.toast?.text ?? "nil"))")
        d.hold(2.5)
        d.say("Simulated ⌘Q: the save fails again, so quit does not close the app")
        d.play(0.4) { d.check(!m.prepareForQuit(), "quit stops: the new event could not be saved") }
        d.check(m.isDraftOpen, "the new event is still open")
        d.hold(2.0)
        d.say("The calendar takes saves again: Return saves it", keys: ["\u{21A9}"])
        demo.failWrites = false
        focusTitle()
        d.play(0.6) { d.special("return") }
        d.check(!m.isDraftOpen && stored(id)?.title == "Design review", "Design review is saved")
        d.hold(1.5)

        d.section("Quit saves the last typed text")
        demo.coalescesTextEdits = true        // as with macOS calendars: typed text is saved 0.6 s later
        let e = m.layout.timed.flatMap { $0 }.first { $0.event.title == "Standup" }!.event
        d.say("Open Standup and type in its title")
        d.play(0.6) { m.select(eventID: e.id, focusTitle: true) }
        focusTitle()
        d.play(0.2) { d.special("right") }
        d.say("Type, then a simulated ⌘Q at once: quit saves the typed text first")
        var waiting = false
        d.play(0.4) {
            d.type(" and plan", frames: false)
            waiting = m.pendingEdit != nil && stored(e.id)?.title == "Standup"
            _ = m.prepareForQuit()
        }
        d.check(waiting, "before quit the typed text was not saved yet (the save waits 0.6 s)")
        d.check(stored(e.id)?.title == "Standup and plan", "saved on quit (\(stored(e.id)?.title ?? "nil"))")
        d.hold(2.0)

        d.section("A failed text save shows what is stored")
        d.say("Simulated: the calendar refuses the next save")
        demo.failWrites = true
        focusTitle()
        d.type("!", frames: true)
        d.say("The save fails: the grid shows the stored title again")
        d.play(0.6) { m.flushPendingEdit() }
        d.check(m.layout.timed.flatMap { $0 }.contains { $0.event.id == e.id && $0.event.title == "Standup and plan" }, "the grid shows the stored title")
        d.hold(2.5)
        demo.failWrites = false
        d.endCaption()
    }
}

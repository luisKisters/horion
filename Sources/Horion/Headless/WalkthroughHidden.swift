import AppKit
import SwiftUI
import HorionKit

/// `--walkthrough v4-e-hidden` (HORION-24): a Google calendar hidden by hand is saved in the settings, and a macOS copy
/// of one of its events shows while it is hidden.
@MainActor
extension WalkthroughV4 {
    static func hiddenCalendars(_ d: Driver, _ m: AppModel) {
        d.section("Hidden calendars")
        d.say("sam.rivera@example.com through the Google API (fake server)")
        m.connectDemoGoogle()
        waitGoogle(d, m)
        guard let c = m.store as? CompositeStore,
              let flat = m.store.searchCorpus(around: m.now).first(where: { $0.title == "Flat dinner" && $0.id.hasPrefix("google:") }) else {
            d.check(false, "Google Flat dinner"); return
        }
        // The same meeting in the Work calendar (macOS Calendar), with the same iCalUID: made by this tour, as an invite to two calendars would.
        var copy = CalendarEvent(calendarID: DemoDataV4.work, title: "Flat dinner (Work copy)", start: flat.start, end: flat.end)
        copy.externalID = flat.externalID
        _ = try? c.base.create(copy)
        scrollGrid(d, m, to: SnapshotV4.eveningScroll)
        // The sidebar list does not redraw when an account connects while the app runs (a separate bug): ⌘B twice draws it again.
        d.say("⌘B twice: the sidebar draws the new Google account", keys: ["\u{2318}", "B"])
        d.play(0.6) { d.key("b", cmd: true) }
        d.play(0.8) { d.key("b", cmd: true) }
        d.settle(4)
        let shows = { (t: String) in m.layout.timed.joined().contains { $0.event.title == t } }
        d.check(shows("Flat dinner") && !shows("Flat dinner (Work copy)"), "Google's Flat dinner shows; the Work copy is hidden as a double")
        d.say("Flat dinner is in Google Personal and in Work: it shows once")
        d.hold(2.5)

        d.section("Hide Personal")
        let personal = "google:sam.rivera@example.com/\(DemoDataV4.personal)"
        // sidebar: Work (row y 307), Side project (372), then sam.rivera's group: Personal at y 437
        let eye = CGPoint(x: 213, y: 437)
        d.say("Click the eye of the Google calendar Personal")
        probe(d, "eye:\(personal)", at: eye, hold: 0.6)
        d.click(at: eye) { m.toggleCalendar(personal) }
        d.check(m.hiddenCalendars.contains(personal), "Personal is hidden")
        d.check(m.settings.calendarShown[personal] == false, "the choice is in the settings that are saved")
        HoverProbe.shared.target = nil
        d.settle(4)
        d.check(!shows("Flat dinner") && shows("Flat dinner (Work copy)"), "the Work copy shows now")
        d.say("Personal is hidden: the Work copy of Flat dinner shows")
        d.hold(3.0)

        d.section("Settings")
        d.say("Settings, Calendars: Personal is off", keys: ["\u{2318}", ","])
        d.moveCursor(to: CGPoint(x: 720, y: 300))
        d.play(0.5) { d.key(",", cmd: true) }
        settingsPage(d, m, .calendars)
        d.hold(2.5)
        d.play(0.4) { d.special("esc") }
        d.settle(3)

        d.section("Show Personal again")
        d.say("Click the eye-slash: Personal shows again, the copy hides")
        probe(d, "eye:\(personal)", at: eye, hold: 0.5)
        d.click(at: eye) { m.toggleCalendar(personal) }
        HoverProbe.shared.target = nil
        d.settle(4)
        d.check(!m.hiddenCalendars.contains(personal) && shows("Flat dinner") && !shows("Flat dinner (Work copy)"), "Personal shows; Flat dinner once again")
        d.hold(2.5)
        d.endCaption()
    }
}

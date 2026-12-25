import AppKit
import HorionKit
@testable import Horion

/// Snapshot states of the PANEL area. `SnapshotStates.apply` falls through to this for names it does not know.
@MainActor
enum SnapshotPanel {
    /// The editor scenes (design/mockup-v4 `preset()`). "v4-event" and "v4-delete" are in `SnapshotV4`.
    static let v4States = ["v4-invited", "v4-call", "v4-location", "v4-maps", "v4-calendar", "v4-reminders", "v4-guests", "v4-invite", "v4-invite-ask", "v4-pending", "v4-more", "add-guests", "add-notes", "add-tip"]
    /// The other panel states: a new event, the recurring delete question, an event on a read-only calendar.
    static let states = ["create-event", "title-offer", "delete-recurring", "readonly-event", "call-link", "call-link-card", "repeat-custom-rule", "long-event"]
    /// The field pickers (`PanelPickers.swift`): the end time list with lengths.
    static let pickerStates = ["picker-start-time", "picker-end-time", "picker-date", "picker-last-day", "picker-zone", "picker-repeat", "guests-eventkit", "menu-availability", "menu-visibility", "menu-call-draft"]

    /// Puts the model into the named state. Returns false for names this area does not define.
    static func apply(_ state: String, _ m: AppModel) -> Bool {
        func open(_ id: String) { if let e = SnapshotV4.event(m, id) { m.select(eventID: e.id) } }
        switch state {
        case "create-event":
            // Thu 1 Oct 12:00-13:00, created the way C or a drag creates: selected, title focused.
            let s = m.math.date(on: DemoDataV4.day(10, 1), minutes: 12 * 60)
            m.createEvent(start: s, end: s.addingTimeInterval(3600))
        case "title-offer":
            _ = apply("create-event", m)
            m.updateSelected { $0.title = "Lunch with Maya tomorrow 13:00 1h" }
            m.panelMenus.stop = .title
        case "delete-recurring":
            // Long run repeats every Sunday; the fixture holds one week, so the series gets its next occurrence first.
            if let e = SnapshotV4.event(m, "g1") {
                var next = e; next.id = "v4.g1.next"; next.start = m.math.addDays(e.start, 7); next.end = m.math.addDays(e.end, 7)
                _ = try? m.store.create(next, notify: false)
                m.storeChanged()
                m.select(eventID: e.id); m.requestDeleteSelected()
            }
        case "readonly-event":
            // Family as a read-only (subscribed) calendar: Lunch on Thursday shows its fields without editing.
            (m.store as? DemoStore)?.makeReadOnly(DemoDataV4.family)
            m.storeChanged()
            open("d3")
        // design/call-link round 3: Flat dinner's Meet call, Join with the logo and the small Copy on the link row; the same call on
        // the Up next card 25 min before it starts, Copy beside Join.
        case "call-link": open("wg")
        case "repeat-custom-rule":
            // HORION-20: Long run with a rule Horion cannot hold all of (monthly on the first Sunday, 10 times): the Repeat row is read-only
            if var e = SnapshotV4.event(m, "g1") {
                e.recurrence = RRule.parse("RRULE:FREQ=MONTHLY;BYDAY=1SU;COUNT=10")
                e.webLink = URL(string: "https://calendar.google.com/calendar/event?eid=demo")
                _ = try? m.store.update(e, span: .all); m.storeChanged(); m.select(eventID: e.id)
            }
        case "long-event":
            // an invitation with a long title and notes in HTML, as Google keeps them; one of a series, just renamed
            if var e = SnapshotV4.event(m, "g1") {
                e.title = "Long run with the whole club along the river, then breakfast at the market hall"
                e.notes = "<p><b>Meet at 9:30</b></p><ul><li>Route: <a href=\"https://maps.example.com/river\">the river loop</a></li><li>Bring water &amp; a jacket</li></ul>"
                _ = try? m.store.create(CalendarEvent(id: "v4.g1.next", seriesID: e.seriesID, calendarID: e.calendarID, title: e.title, start: m.math.addDays(e.start, 7), end: m.math.addDays(e.end, 7)))
                _ = try? m.store.update(e, span: .this); m.storeChanged(); m.select(eventID: e.id)
                m.updateSelected { $0.location = "Riverside Park" }
            }
        case "call-link-card":
            if let e = SnapshotV4.event(m, "wg") { m.setNow(e.start.addingTimeInterval(-25 * 60)) }
        case "v4-invited": open("d4")                                   // Office hours: Jonas organises, Going? answered Yes
        case "v4-call": open("c3"); m.openPanelMenu(.call)              // Lunch with Theo: no call yet, the call menu
        case "v4-location":
            // Lunch with Theo, "Mark" typed into the location: the suggestions (the demo list stands in for MapKit)
            if var e = SnapshotV4.event(m, "c3") { e.location = "Mark"; _ = try? m.store.update(e, span: .this); m.storeChanged(); m.select(eventID: e.id) }
            m.searchPlaces("Mark")
        case "v4-maps": open("wg"); m.openPanelMenu(.maps)
        case "v4-calendar": open("wg"); m.openPanelMenu(.calendar)
        case "v4-reminders": open("wg"); m.openPanelMenu(.reminders)
        case "v4-guests": open("wg"); m.openPanelMenu(.guests)
        // the add strip's buttons: the row comes with the keyboard in it
        case "add-guests": open("c3"); m.addRow(.participants)
        case "add-notes": open("a1"); m.addRow(.notes)
        case "add-tip":
            // the word over an add button that has the keyboard (or the pointer)
            open("c3")
            m.blurTick += 1; m.titleFocusPending = false
            m.panelMenus.stop = .add(.notes)
        case "v4-more": open("wg"); m.openPanelMenuByKeyboard(.more)
        case "v4-invite", "v4-invite-ask":
            // A new event on Saturday 18:00 with Mara and Theo, "Talk rehearsal", a Meet link made on save
            let s = m.math.date(on: m.math.addDays(DemoDataV4.weekStart, 5), minutes: 18 * 60)
            m.createEvent(start: s, end: s.addingTimeInterval(3600))
            m.updateSelected { e in
                e.title = "Talk rehearsal"
                let me = DemoDataV4.person("me")
                e.attendees = [Attendee(email: me.email, name: me.name, isOrganizer: true, isMe: true, status: .confirmed)]
                    + ["mara", "theo"].map { DemoDataV4.person($0) }.map { Attendee(email: $0.email, name: $0.name) }
            }
            m.addMeet()
            m.blurTick += 1
            m.titleFocusPending = false
            if state == "v4-invite-ask" { m.deselect() }        // a click on the empty grid
            SnapshotV4.scroll(m, to: 18 * DemoDataV4.hourHeight - 160)
            return true
        case "picker-start-time": open("wg"); m.openFieldPicker(.start)
        case "menu-availability": open("wg"); m.openPanelMenu(.availability)
        case "menu-visibility": open("wg"); m.openPanelMenu(.visibility)
        case "menu-call-draft":
            // a new event: the Meet row says the link is made on save (the longest call text)
            let s = m.math.date(on: m.math.addDays(DemoDataV4.weekStart, 5), minutes: 18 * 60)
            m.createEvent(start: s, end: s.addingTimeInterval(3600))
            m.titleFocusPending = false
            m.openPanelMenu(.call)
            SnapshotV4.scroll(m, to: 18 * DemoDataV4.hourHeight - 160)
            return true
        case "picker-end-time": open("wg"); m.openFieldPicker(.end)
        case "guests-eventkit":
            // a macOS Calendar event: the guests are read-only and the row says why
            (m.store as? DemoStore)?.canEditParticipants = false
            open("c3")
            m.addRow(.participants)
        case "picker-repeat": open("wg"); m.openRepeatMenu(byKeyboard: true); m.panelMenus.highlight = "rep:until"
        case "picker-zone":
            open("wg"); m.setSelectedTimeZone("America/New_York"); m.openZonePicker(byKeyboard: true); m.zoneQueryChanged("eu")
        case "picker-last-day":
            // "Alex away": the last day of an all-day event of several days
            let days = DateInterval(start: DemoDataV4.weekStart, end: m.math.addDays(DemoDataV4.weekStart, 7))
            if let e = m.store.events(in: days).first(where: { $0.title == "Alex away" }) { m.select(eventID: e.id); m.panelMenus.stop = .end; m.openFieldPicker(.end) }
        case "picker-date":
            open("wg"); m.openFieldPicker(.date)
            if let d = m.panelMenus.pickDay { m.showPickDay(m.math.addDays(d, 9)); m.panelMenus.picking = true }
        case "v4-pending":
            // Flat dinner with Sam's iCloud address and the call removed, not sent yet: the foot, and the more menu with Discard changes
            open("wg")
            m.updateSelected { e in e.attendees.removeAll { $0.email == DemoDataV4.person("icloud").email }; e.conferencing = "" ; e.notes = MeetNotes.visible(e.notes).text }
            m.openPanelMenu(.more)
        default: return false
        }
        SnapshotV4.scroll(m, to: SnapshotV4.defaultScroll)
        return true
    }
}

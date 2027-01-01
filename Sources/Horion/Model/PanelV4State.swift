import Foundation
import AppKit
import MapKit
import HorionKit

/// The editor's menus (design/mockup-v4 `popHTML`): one open at a time, drawn by `PanelMenuLayer` over the window and anchored to
/// the control that opened it.
enum PanelMenu: String, Hashable, CaseIterable {
    case more, calendar, color, reminders, maps, places, call, guests, availability, visibility
    /// The lists under the start and end fields (`PanelPickers.swift`).
    case startTime, endTime
    /// The mini month under the date field.
    case datePicker
    /// The same under the last day of an all-day event.
    case lastDay
    var isMonth: Bool { self == .datePicker || self == .lastDay }
    /// The event's time zone: a list searched by typing. Its field is hidden for now (HORION-25): nothing opens this, and the code stays
    /// for the time zone project.
    case timeZone
    /// The Repeat menu: the common rules, then a custom one.
    case repeats
}

/// The open menu and the frames of the controls menus anchor to. A class of its own so that frames changing while the column scrolls
/// re-render only the menu layer, not every view that reads `panelState`.
@MainActor @Observable
final class PanelMenuState {
    var open: PanelMenu? {
        didSet {
            guard open != oldValue else { return }
            fromMore = oldValue == .more && open.map(AppModel.moreMenus.contains) == true
            if let o = oldValue { onClose?(o) }
        }
    }
    /// The open menu came from the more menu: it stays in its place, and Left goes back.
    private(set) var fromMore = false
    /// Called with the menu that closed (the Repeat menu writes its held rule).
    @ObservationIgnored var onClose: ((PanelMenu) -> Void)?
    /// The location field's suggestions (`places` menu).
    var places: [PlaceSuggestion] = []
    /// The text the suggestions are for.
    var placeQuery = ""
    /// Place search: MapKit's completer in the app, the demo list in demo mode, snapshots and tests (no network).
    var completer: PlaceCompleting?
    /// The guest field's text (`guests` menu).
    var guestQuery = ""
    /// "7 more" was pressed: the whole guest list shows.
    var allGuests = false
    /// What a date, time or link field has typed and not written yet: a save or another event takes it along (`commitFields`).
    @ObservationIgnored var pending: (() -> Void)?
    /// The row the add strip opened, or whose field has the keyboard: it shows while it is empty (`.call`: the field for a pasted link).
    var opened: EditorRow?

    /// Frames (window points, top-left origin) of the control each menu opens from. Written by `PanelMenuLayer`; not observed.
    @ObservationIgnored var frames: [PanelMenu: CGRect] = [:]
    /// The open menu's own frame (window points, top-left origin), for a press outside a field's picker.
    @ObservationIgnored var menuFrame: CGRect = .zero
    /// A field the editor should focus ("Paste a link…").
    var focusRequest: PanelFocus?
    var focusTick = 0
    /// Where the keyboard is in the panel (`PanelTabOrder`): a text field, or a switch, button or menu that shows the focus ring.
    var stop: PanelStop?
    /// The menu row the keyboard is on (its `PopItem` key); nil when the menu was opened with the pointer.
    var highlight: String?
    /// Option is held: the jump letters show.
    var jumpLetters = false
    /// A field's picker (times, date) was moved with the arrow keys since the last typing: Return picks its row.
    var picking = false
    /// A picker chose a value: the field takes the model's text even while it keeps the keyboard.
    var pickTick = 0
    /// The date picker's day under the keyboard, and the month it shows.
    var pickDay: Date?
    var pickMonth: Date?
    /// What was typed into the time zone list.
    var zoneQuery = ""
}

/// Place search behind a protocol, so tests and snapshots never reach the network.
@MainActor
protocol PlaceCompleting: AnyObject {
    var onResults: (([PlaceSuggestion]) -> Void)? { get set }
    func search(_ query: String)
}

/// The demo places (mockup `PLACES`), answered at once.
@MainActor
final class DemoPlaceCompleter: PlaceCompleting {
    var onResults: (([PlaceSuggestion]) -> Void)?
    func search(_ query: String) { onResults?(PlaceSuggestion.filter(PlaceSuggestion.demo, query)) }
}

/// `MKLocalSearchCompleter` (MapKit is a system framework): addresses and places as you type.
@MainActor
final class MapKitPlaceCompleter: NSObject, PlaceCompleting, MKLocalSearchCompleterDelegate {
    var onResults: (([PlaceSuggestion]) -> Void)?
    private let completer = MKLocalSearchCompleter()
    override init() {
        super.init()
        completer.resultTypes = [.address, .pointOfInterest]
        completer.delegate = self
    }
    func search(_ query: String) {
        let q = query.trimmingCharacters(in: .whitespaces)
        if q.count < 2 { completer.cancel(); onResults?([]); return }
        completer.queryFragment = q
    }
    nonisolated func completerDidUpdateResults(_ c: MKLocalSearchCompleter) {
        let list = c.results.prefix(5).map { PlaceSuggestion(title: $0.title, subtitle: $0.subtitle) }
        MainActor.assumeIsolated { onResults?(Array(list)) }
    }
    nonisolated func completer(_ c: MKLocalSearchCompleter, didFailWithError error: Error) {
        MainActor.assumeIsolated { onResults?([]) }
    }
}

/// The v4 editor: what may change, menus, the location, the call, reminders, colour, replies, and the delete dialog.
extension AppModel {
    // MARK: What may change

    /// The shared fields (title, time, guests, call, place, notes) change only on a writable calendar, and only for the organizer when
    /// the event has one (an invitation: my reply, reminders, colour and calendar stay mine).
    func editorCanEdit(_ e: CalendarEvent) -> Bool {
        isWritable(e) && (e.organizer == nil || e.iAmOrganizer)
    }

    func editorContext(_ e: CalendarEvent) -> EditorContext {
        EditorContext(e, base: edits.unsent[e.id]?.base, canEdit: editorCanEdit(e), isDraft: draft?.id == e.id,
                      newMeet: edits.newMeet.contains(e.id), defaultReminders: defaultReminders(e), choosesCalendar: store.allCalendars.filter(\.isWritable).count > 1,
                      // its own row stays under its menu while the last reminder is unchecked
                      opened: panelMenus.opened ?? (panelMenus.open == .reminders && !panelMenus.fromMore ? .reminders : nil))
    }

    /// The panel has a foot: a new event, or changes that wait to be sent.
    func panelFoot(_ e: CalendarEvent) -> PanelStopContext.Foot {
        draft?.id == e.id ? (mailsGuests(e) ? .send : .save) : edits.unsent[e.id] != nil ? .send : .none
    }

    /// Edits to an event I organise with guests wait for "Send update" when the store can send updates (Google). EventKit saves at once.
    /// Google names no organizer while an event has no guests: its first guest waits too.
    func buffersUpdates(_ e: CalendarEvent) -> Bool {
        mailsGuests(e) && (e.organizer == nil || e.iAmOrganizer) && draft?.id != e.id
    }

    /// Going? and my own row write my reply for this event's calendar (Google yes, EventKit no). On a calendar that someone shared with me
    /// "me" is its owner: that reply is not mine to give.
    func canRespond(_ e: CalendarEvent) -> Bool {
        guard store.canRespond(calendarID: e.calendarID) else { return false }
        guard let me = e.attendees.first(where: \.isMe), let mine = accountAddress(e.calendarID, shared: true) else { return true }
        return me.email.lowercased() == mine
    }

    /// The address of the Google account that has this calendar. `shared`: nil for its main calendar.
    func accountAddress(_ calendarID: String, shared: Bool = false) -> String? {
        guard let a = store.accounts.first(where: { $0.calendars.contains { $0.id == calendarID } }), a.name.contains("@"),
              !shared || a.calendars.first(where: { $0.id == calendarID })?.isDefault != true else { return nil }
        return a.name.lowercased()
    }

    // MARK: Menus

    /// A click opens (or closes) a menu. The keyboard goes to the menu, not to the field it was in.
    func openPanelMenu(_ m: PanelMenu) {
        blurTick += 1
        panelMenus.open = panelMenus.open == m ? nil : m
        panelMenus.highlight = nil
    }
    func closePanelMenu() { if panelMenus.open != nil { keepingStop { panelMenus.open = nil } } }
    /// Esc: as `closePanelMenu`, but the Repeat menu's held custom steps are dropped, not written.
    func cancelPanelMenu() {
        if panelMenus.open == .repeats { edits.heldRule = nil }
        closePanelMenu()
    }

    /// Another event (or none) is selected: menus, the expanded row, typed queries and suggestions belong to the old one.
    func resetEditorTransients() {
        panelMenus.open = nil
        panelMenus.allGuests = false
        panelMenus.opened = nil
        panelMenus.guestQuery = ""
        panelMenus.places = []
        panelMenus.placeQuery = ""
        panelMenus.stop = nil
        panelMenus.highlight = nil
        panelMenus.picking = false
    }

    /// Moves the keyboard to an editor field.
    func focusEditorField(_ f: PanelFocus) { panelMenus.focusRequest = f; panelMenus.focusTick += 1 }

    // MARK: Delete a repeating event

    /// "This and following" only where it differs from the other two: the series has an occurrence before this one (else it
    /// is "All events") and one after it (else it is "This event").
    func deleteOffersFollowing(_ e: CalendarEvent) -> Bool {
        store.occurrence(of: e, after: false) != nil && store.occurrence(of: e, after: true) != nil
    }

    /// The recurring-delete and recurring-edit dialogs' buttons, left to right ("This and following" only where it is offered).
    /// An edit asks about the occurrence where it was, not where the held change put it.
    /// Asked once per dialog, then kept until the overlay changes.
    func spanChoices(_ id: String) -> [SpanChoice] {
        if let r = edits.recurringEdit, r.rule, r.edited.id == id { return [.cancel, .future, .all] }
        if let c = spanChoicesCache, c.id == id { return c.choices }
        let e = edits.recurringEdit.flatMap { $0.base.id == id ? $0.base : nil } ?? event(id: id)
        let following = e.map(deleteOffersFollowing) ?? false
        let choices: [SpanChoice] = following ? [.cancel, .all, .future, .this] : [.cancel, .all, .this]
        spanChoicesCache = (id, choices)
        return choices
    }

    /// ←/→ and A/D move the focus and stop at the ends; Tab and ⇧Tab move it and wrap around.
    func moveSpanChoice(_ id: String, by step: Int, wrap: Bool) {
        let all = spanChoices(id)
        let i = all.firstIndex(of: spanChoice) ?? all.count - 1
        let j = wrap ? (i + step + all.count) % all.count : min(max(i + step, 0), all.count - 1)
        spanChoice = all[j]
    }

    /// Return (or a click) on one of the recurring-delete dialog's buttons.
    func chooseDelete(_ id: String, _ choice: SpanChoice) {
        if let span = choice.span { deleteRecurring(id, span: span, notify: deleteNotify) } else { overlay = nil }
    }

    /// The recurring-delete dialog of an event with guests: `notify` says whether guests get the cancellation email.
    func deleteRecurring(_ id: String, span: EditSpan, notify: Bool) {
        guard let e = event(id: id) else { overlay = nil; return }
        delete(e, span: span, notify: notify)
    }

    // MARK: Fields

    func setSelectedTitle(_ t: String) { updateSelected { $0.title = t.components(separatedBy: .newlines).joined(separator: " ") } }

    /// The notes as typed: Google's Meet block stays at the end, hidden.
    func setSelectedNotes(_ text: String) {
        // the field also says what it shows when nothing was typed: HTML notes stay as they are then
        updateSelected { if MeetNotes.visible($0.notes).text != text { $0.notes = MeetNotes.replacingVisible(in: $0.notes, with: text) } }
    }

    /// A link in the notes.
    func openLink(_ url: URL) {
        if opensOutside && !options.noOpenLinks { NSWorkspace.shared.open(url) } else { showToast("Opens \(url.host() ?? "Mail")") }
    }

    /// Why the shared fields do not change; nil when they do.
    func lockedReason(_ e: CalendarEvent) -> String? {
        if !isWritable(e) { return "This calendar is read-only" }
        return editorCanEdit(e) ? nil : "Only \(e.organizer.map { displayed($0).label } ?? "the organiser") can change this event"
    }

    func toggleReminder(_ m: Int) { updateSelected { $0.reminders = Reminders.toggled($0.reminders, m) } }

    /// Nil: the calendar's colour.
    func setSelectedColor(_ hex: String?) { updateSelected { $0.colorHex = hex } }

    /// My reply (Going? or my own participant row). Not an update to send: Google patches my entry only.
    func setMyReply(_ s: ResponseStatus) {
        guard let id = selectedEventID else { return }
        setReply(s, eventID: id)
    }

    // MARK: Location

    func setLocationText(_ text: String) {
        updateSelected { $0.location = text }
        searchPlaces(text)
    }

    func searchPlaces(_ text: String) {
        if panelMenus.completer == nil { panelMenus.completer = store.isDemo ? DemoPlaceCompleter() : MapKitPlaceCompleter() }
        panelMenus.placeQuery = text
        let id = selectedEventID
        panelMenus.completer?.onResults = { [weak self] list in
            guard let self, self.panelMenus.placeQuery == text, self.selectedEventID == id else { return }
            self.panelMenus.places = list
            self.panelMenus.highlight = list.first.map { "menu:place:\($0.text)" }
            if !list.isEmpty { self.panelMenus.open = .places } else if self.panelMenus.open == .places { self.panelMenus.open = nil }
        }
        panelMenus.completer?.search(text)
    }

    func pickPlace(_ text: String) {
        panelMenus.places = []
        panelMenus.placeQuery = text
        closePanelMenu()
        updateSelected { $0.location = text }
        blurTick += 1
    }

    enum MapsApp { case apple, google }
    func openMaps(_ app: MapsApp) {
        closePanelMenu()
        guard let loc = selectedEvent?.location, let url = app == .apple ? MapLinks.apple(loc) : MapLinks.google(loc) else { return }
        if !opensOutside { showToast(app == .apple ? "Opens Apple Maps" : "Opens Google Maps"); return }
        NSWorkspace.shared.open(url)
    }

    func copyLocation() {
        closePanelMenu()
        guard let loc = selectedEvent?.location, !loc.isEmpty else { return }
        copyToPasteboard(loc)
        showToast("Copied address")
    }

    /// Headless runs and unit tests (no application object) never open other apps or touch the pasteboard.
    var opensOutside: Bool { !options.isHeadless && NSApp != nil }

    /// The clipboard. The demo has its own: a check that copies leaves what the person had copied.
    var pasteboard: NSPasteboard { options.demo ? NSPasteboard(name: .init("horion.demo")) : .general }

    func copyToPasteboard(_ s: String) {
        guard opensOutside else { return }
        pasteboard.clearContents()
        pasteboard.setString(s, forType: .string)
    }

    // MARK: Call

    /// Google Meet for a new event: the link is made when it is saved (demo store: a made-up code).
    func addMeet() {
        closePanelMenu()
        guard let e = selectedEvent else { return }
        if isDraftOpen { edits.newMeet.insert(e.id); reload(); return }
        updateSelected { $0.conferencing = newMeetLink(e) }
    }

    /// "Google Meet": a made-up link in the demo; Google makes the real one when the event is saved (`GoogleMapping.newMeetLink`).
    func newMeetLink(_ e: CalendarEvent) -> String {
        store.isDemo ? "https://meet.google.com/" + Self.meetCode(e.id) : GoogleMapping.newMeetLink
    }

    /// A made-up Meet code ("abc-defg-hij") from the event id.
    nonisolated static func meetCode(_ seed: String) -> String {
        var h: UInt64 = 1469598103934665603
        for b in seed.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        let a = Array("abcdefghijkmnopqrstuvwxyz")
        let letters = (0..<10).map { i in a[Int((h >> UInt64(i * 6)) % UInt64(a.count))] }
        return String(letters[0..<3]) + "-" + String(letters[3..<7]) + "-" + String(letters[7..<10])
    }

    func startPastingLink() { closePanelMenu(); openRow(.call, .video) }

    /// The link field under Join: a web address replaces the call; empty text removes it. Returns false for anything else.
    func setCallLink(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { removeCall(); return true }
        guard setVideoLink(t) else { return false }
        if panelMenus.opened == .call { panelMenus.opened = nil }
        return true
    }

    func removeCall() {
        guard let e = selectedEvent else { return }
        edits.newMeet.remove(e.id)
        updateSelected { $0 = withoutCall($0) }
        reload()
    }

    /// The call goes everywhere it was found, or the next parse would bring it back from the notes or the location.
    func withoutCall(_ e: CalendarEvent) -> CalendarEvent {
        var e = e
        e.conferencing = ""
        e.notes = CallLink.removingCalls(from: MeetNotes.visible(e.notes).text)
        e.location = CallLink.removingCalls(from: e.location)
        return e
    }

    /// The link Copy puts on the pasteboard: the parsed call's URL, else the trimmed text in the call field (nil when there is none).
    func callLinkText(_ e: CalendarEvent) -> String? {
        if let c = CallLink.parse(e) { return c.url.absoluteString }
        let link = e.conferencing.trimmingCharacters(in: .whitespacesAndNewlines)
        return link.isEmpty ? nil : link
    }

    /// design/call-link round 3: Copy next to the link and next to Join on the Up next card. Plain text only; the feedback is the
    /// button's own check for 1.5 s, no toast. Writes to `pasteboard` when given (tests), else to the app's outside headless runs.
    /// Returns whether there was a link to copy.
    @discardableResult
    func copyCallLink(_ event: CalendarEvent? = nil, to pasteboard: NSPasteboard? = nil) -> Bool {
        guard let e = event ?? selectedEvent, let link = callLinkText(e) else { return false }
        if let pasteboard {
            pasteboard.clearContents()
            pasteboard.setString(link, forType: .string)
        } else {
            copyToPasteboard(link)
        }
        return true
    }

    func restoreCall() {
        guard let u = selectedUnsent else { return }
        updateSelected { $0.conferencing = u.base.conferencing }
    }
}

extension PanelText {
    /// The editor's length (mockup `dur`): "1 h", "1 h 30 min", "45 min".
    static func editorDuration(_ minutes: Int) -> String {
        let m = max(0, minutes)
        return m >= 60 ? "\(m / 60) h" + (m % 60 > 0 ? " \(m % 60) min" : "") : "\(m) min"
    }

    /// The editor's repeat line: "Every week on Sun" for one weekday, else the general text.
    static func editorRepeats(_ e: CalendarEvent, _ fmt: Fmt) -> String? {
        guard let t = repeats(e, fmt) else { return nil }
        if t.hasPrefix("Weekly on "), !t.contains(",") { return "Every week on " + t.dropFirst("Weekly on ".count) }
        return t
    }

    /// A guest's reply as the participant list's tooltip names it.
    static func replyName(_ s: ResponseStatus) -> String {
        switch s {
        case .confirmed: "Going"
        case .tentative: "Maybe"
        case .declined: "Declined"
        case .needsAction: "Awaiting"
        }
    }
}

/// A button of the recurring-delete and recurring-edit dialogs.
enum SpanChoice: Equatable {
    case cancel, all, future, this
    var title: String {
        switch self { case .cancel: "Cancel"; case .all: "All events"; case .future: "This and following"; case .this: "This event" }
    }
    /// Nil: Cancel.
    var span: EditSpan? { switch self { case .cancel: nil; case .all: .all; case .future: .future; case .this: .this } }
}

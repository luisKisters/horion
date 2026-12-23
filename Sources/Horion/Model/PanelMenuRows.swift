import AppKit
import HorionKit

/// One row of a panel menu: what it shows and what picking it does, for the pointer and the keyboard alike.
struct PanelMenuChoice {
    enum Mark: Equatable { case swatch(String), icon(PanelIcon.Name), call(CallLink.Kind), appleMaps, googleMaps }
    /// The row the keyboard highlights (`PanelMenuState.highlight`).
    let key: String
    var title = ""
    var mark: Mark?
    /// A second line under the title.
    var sub = ""
    /// The current value of what the row opens or changes, at its right end.
    var value: String?
    /// The key that does the same.
    var shortcut: String?
    /// A check column: on, off, or none.
    var check: Bool?
    /// It opens another menu in this one's place.
    var opens: PanelMenu?
    /// A heading, or a line, above the row.
    var section: String?
    var separated = false
    var danger = false
    /// The menu stays open after the pick (reminders: several can be on).
    var staysOpen = false
    var run: () -> Void = {}
}

extension AppModel {
    /// The menus the keyboard drives (the guest and place lists follow their fields' typing).
    static let keyboardMenus: Set<PanelMenu> = [.more, .calendar, .color, .reminders, .call, .maps, .availability, .visibility, .timeZone, .repeats]
    /// The menus that the more menu opens in its own place: Left goes back to it.
    static let moreMenus: Set<PanelMenu> = [.color, .reminders, .availability, .visibility]

    func panelMenuChoices(_ m: PanelMenu) -> [PanelMenuChoice] {
        guard let e = selectedEvent else { return [] }
        switch m {
        case .more: return moreChoices(e)
        case .calendar:
            return store.accounts.flatMap { a in
                a.calendars.filter { canMove(e, to: $0) }.enumerated().map { i, c in
                    PanelMenuChoice(key: "menu:cal:\(c.id)", title: c.title, mark: .swatch(c.colorHex), check: e.calendarID == c.id,
                                    section: i == 0 ? a.name : nil) { [weak self] in self?.setSelectedCalendar(c.id) }
                }
            }
        case .color:
            let own = PanelMenuChoice(key: "menu:color", title: "Calendar colour", mark: .swatch(calendarColorHex(of: e)), check: e.colorHex == nil) { [weak self] in
                self?.setSelectedColor(nil)
            }
            return [own] + EventColors.google.map { c in
                PanelMenuChoice(key: "menu:color\(c.hex)", title: c.name, mark: .swatch(c.hex), check: e.colorHex?.uppercased() == c.hex) { [weak self] in
                    self?.setSelectedColor(c.hex)
                }
            }
        case .reminders:
            return Reminders.choices.map { r in
                PanelMenuChoice(key: "menu:rem\(r)", title: Reminders.label(r), check: e.reminders.contains(r), staysOpen: true) { [weak self] in self?.toggleReminder(r) }
            }
        case .call:
            let meet = PanelMenuChoice(key: "menu:meet", title: "Google Meet", mark: .call(.meet), sub: isDraftOpen ? "Link made when you save" : "A new meeting link") { [weak self] in
                self?.addMeet()
            }
            return (canInventVideoLink ? [meet] : []) + [PanelMenuChoice(key: "menu:paste", title: "Paste a link\u{2026}", mark: .icon(.link)) { [weak self] in self?.startPastingLink() }]
        case .maps:
            return [PanelMenuChoice(key: "menu:apple", title: "Open in Apple Maps", mark: .appleMaps) { [weak self] in self?.openMaps(.apple) },
                    PanelMenuChoice(key: "menu:google", title: "Open in Google Maps", mark: .googleMaps) { [weak self] in self?.openMaps(.google) },
                    PanelMenuChoice(key: "menu:copy", title: "Copy address", mark: .icon(.copy), separated: true) { [weak self] in self?.copyLocation() }]
        case .availability:
            return Availability.allCases.map { a in
                PanelMenuChoice(key: "menu:avail:\(a.rawValue)", title: PanelText.availability(a), check: e.availability == a) { [weak self] in self?.updateSelected { $0.availability = a } }
            }
        case .visibility:
            return EventVisibility.allCases.map { v in
                PanelMenuChoice(key: "menu:vis:\(v.rawValue)", title: PanelText.visibility(v), check: e.visibility == v) { [weak self] in self?.updateSelected { $0.visibility = v } }
            }
        case .repeats:
            return repeatChoices
        case .timeZone:
            return zoneChoices.map { z in PanelMenuChoice(key: "tz:\(z.id)") { [weak self] in self?.setSelectedTimeZone(z.id) } }
        case .places:
            return panelMenus.places.map { p in PanelMenuChoice(key: "menu:place:\(p.text)") { [weak self] in self?.pickPlace(p.text) } }
                + [PanelMenuChoice(key: "menu:asis") { [weak self] in self.map { $0.pickPlace($0.panelMenus.placeQuery) } }]
        case .guests, .startTime, .endTime, .datePicker, .lastDay:
            return []
        }
    }

    /// Not to a calendar that would drop the event's guests or its new Meet link (macOS Calendar takes neither).
    private func canMove(_ e: CalendarEvent, to c: CalendarInfo) -> Bool {
        c.isWritable && (isDraftOpen || store.canMove(from: e.calendarID, to: c.id)) && (c.id == e.calendarID
            || (!EditorRows.hasGuests(e) || store.canEditParticipants(calendarID: c.id) || !store.canEditParticipants(calendarID: e.calendarID))
            && (!edits.newMeet.contains(e.id) || store.canCreateMeetLinks(calendarID: c.id)))
    }

    /// The "…" menu: what is rare or has a good default, each with its value now, and what is done with the whole event.
    private func moreChoices(_ e: CalendarEvent) -> [PanelMenuChoice] {
        let saved = !isDraftOpen
        var c: [PanelMenuChoice] = []
        if saved {
            c.append(PanelMenuChoice(key: "more:duplicate", title: "Duplicate", shortcut: "\u{2318}D") { [weak self] in self?.duplicateEvent(e) })
            c.append(PanelMenuChoice(key: "more:copy", title: "Copy", shortcut: "\u{2318}C") { [weak self] in self?.copyEvent(e) })
        }
        if let mail = guestMailURL(e) { c.append(PanelMenuChoice(key: "more:mail", title: "Email guests") { [weak self] in self?.openOutside(mail, says: "Opens Mail") }) }
        guard isWritable(e) else { return c }
        func opens(_ m: PanelMenu, _ title: String, _ value: String, separated: Bool = false) -> PanelMenuChoice {
            PanelMenuChoice(key: "more:\(m.rawValue)", title: title, value: value, opens: m, separated: separated, staysOpen: true) { [weak self] in
                self?.openPanelMenuByKeyboard(m)
            }
        }
        c.append(opens(.availability, "Show as", PanelText.availability(e.availability), separated: !c.isEmpty))
        c.append(opens(.visibility, "Visibility", PanelText.visibility(e.visibility)))
        c.append(opens(.reminders, "Reminder", e.reminders.isEmpty ? "None" : e.reminders.count == 1 ? Reminders.label(e.reminders[0]) : "\(e.reminders.count) set"))
        c.append(opens(.color, "Colour", EventColors.google.first { $0.hex == e.colorHex?.uppercased() }?.name ?? (e.colorHex == nil ? "Calendar" : "Custom")))
        if edits.unsent[e.id] != nil {
            c.append(PanelMenuChoice(key: "more:discard", title: "Discard changes", separated: true) { [weak self] in self?.discardUnsent() })
        }
        c.append(PanelMenuChoice(key: "more:delete", title: saved ? "Delete event" : "Discard event", shortcut: saved ? "\u{232B}" : nil,
                                 separated: edits.unsent[e.id] == nil, danger: true) { [weak self] in self?.requestDeleteSelected() })
        return c
    }

    /// The row a menu opened by keyboard starts on: the current value, or the first row.
    func panelMenuStartKey(_ m: PanelMenu) -> String? {
        let c = panelMenuChoices(m)
        let current: String? = switch m {
        case .timeZone: selectedEvent.map { "tz:\($0.timeZoneID)" }
        case .repeats: selectedEvent.map(repeatKey)
        default: c.first { $0.check == true }?.key
        }
        return c.contains { $0.key == current } ? current : c.first?.key
    }

    func openPanelMenuByKeyboard(_ m: PanelMenu) {
        panelMenus.open = m
        panelMenus.highlight = panelMenuStartKey(m)
    }

    /// A row clicked, or Return on the keyboard's row.
    func pick(_ c: PanelMenuChoice) {
        keepingStop {
            if !c.staysOpen { closePanelMenu() }
            c.run()
        }
    }

    /// Up and Down in a menu: from no row, Down starts at the first one. Past the end it wraps.
    func movePanelHighlight(_ d: Int, in m: PanelMenu) {
        let keys = panelMenuChoices(m).map(\.key)
        guard !keys.isEmpty else { return }
        let i = panelMenus.highlight.flatMap(keys.firstIndex)
        panelMenus.highlight = keys[i.map { ($0 + d + keys.count) % keys.count } ?? (d > 0 ? 0 : keys.count - 1)]
    }

    private func guestMailURL(_ e: CalendarEvent) -> URL? {
        let to = e.attendees.filter { !$0.isMe && !$0.email.isEmpty }.map(\.email).joined(separator: ",")
        return to.isEmpty ? nil : URL(string: "mailto:\(to)?subject=\(MapLinks.encode(e.title))")
    }

    /// Headless runs and tests say what would open.
    private func openOutside(_ url: URL, says: String) {
        if opensOutside { NSWorkspace.shared.open(url) } else { showToast(says) }
    }
}

extension PanelText {
    static func availability(_ a: Availability) -> String { a == .busy ? "Busy" : "Free" }

    static func visibility(_ v: EventVisibility) -> String {
        switch v {
        case .standard: "Default"
        case .public: "Public"
        case .private: "Private"
        }
    }
}

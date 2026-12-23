import AppKit
import HorionKit

/// Settings as data: the pages' groups, rows and controls. The view draws it and the keyboard walks it, so every control that
/// shows can be reached with the keys.
struct SettingsControl: Identifiable {
    enum Kind {
        case toggle(Bool, () -> Void)
        /// The titles, the chosen one (nil: a value from an older build that is not offered any more), and what choosing another does.
        case choice([String], Int?, (Int) -> Void)
        case button(String, ButtonKind, () -> Void)
        case recorder(GlobalShortcut, others: [GlobalShortcut], fallback: GlobalShortcut, (GlobalShortcut) -> Void)
    }
    let id: String
    var enabled = true
    /// A choice from a list that opens, for more titles than fit side by side.
    var opens = false
    let kind: Kind
}

struct SettingsRowData: Identifiable {
    var id: String { title + (controls.first?.id ?? "") }
    let title: String
    var detail: String?
    /// The calendar's colour: a dot before the title.
    var dot: String?
    var controls: [SettingsControl] = []
}

struct SettingsGroupData: Identifiable {
    let id: String
    var title: String?
    var rows: [SettingsRowData]
}

/// Where the keyboard is in Settings. `recording`: the shortcut field that listens for new keys.
@MainActor @Observable
final class SettingsFocus {
    var at: String?
    var recording: String?
    /// The stops when `at` was set: when its control goes away, the next one takes the keyboard.
    @ObservationIgnored var stops: [String] = []
    /// macOS holds "Open at login": read when Settings opens and after the switch was used.
    var opensAtLogin = false
}

extension AppModel {
    var settingsFocus: SettingsFocus { services.settingsFocus }

    /// The page switch at the top: the first stop of the keyboard.
    var settingsPages: SettingsControl {
        let all = SettingsPage.allCases
        return SettingsControl(id: "pages", kind: .choice(all.map(\.rawValue), all.firstIndex(of: services.settingsPage) ?? 0) { [weak self] in self?.services.settingsPage = all[$0] })
    }

    func settingsForm(_ page: SettingsPage) -> [SettingsGroupData] {
        switch page {
        case .general: generalSettings
        case .calendars: calendarSettings
        case .shortcuts: shortcutSettings
        }
    }

    private func toggle(_ id: String, _ title: String, detail: String? = nil, enabled: Bool = true, _ key: WritableKeyPath<AppSettings, Bool>) -> SettingsRowData {
        SettingsRowData(title: title, detail: detail, controls: [SettingsControl(id: id, enabled: enabled, kind: .toggle(settings[keyPath: key]) { [weak self] in self?.settings[keyPath: key].toggle() })])
    }

    private func choice<T: Equatable>(_ id: String, _ title: String, detail: String? = nil, _ options: [(T, String)], _ key: WritableKeyPath<AppSettings, T>) -> SettingsRowData {
        SettingsRowData(title: title, detail: detail, controls: [SettingsControl(id: id, kind: .choice(options.map(\.1), options.firstIndex { $0.0 == settings[keyPath: key] }) { [weak self] in
            self?.settings[keyPath: key] = options[$0].0
        })])
    }

    private var generalSettings: [SettingsGroupData] {
        let demo = options.demo
        let login = SettingsControl(id: "login", kind: .toggle(demo || settingsFocus.opensAtLogin) { [weak self] in
            if !demo { LoginItem.set(!LoginItem.isOn) }          // a demo never changes this Mac
            self?.settingsFocus.opensAtLogin = LoginItem.isOn
        })
        return [
            SettingsGroupData(id: "app", rows: [
                choice("look", "Look", [(.auto, "Follow the system"), (.dark, "Dark"), (.light, "Light")], \.appearance),
                choice("menubar", "In the menu bar", [(.titleAndCountdown, "Title and time"), (.countdown, "Time"), (.icon, "Icon")], \.menuBarDisplay),
                SettingsRowData(title: "Open at login", controls: [login]),
            ]),
            SettingsGroupData(id: "calendar", title: "Calendar", rows: [
                choice("week", "Week starts on", [(nil, "Follow the system"), (2, "Monday"), (1, "Sunday")], \.firstWeekday),
            ] + newEventCalendar + [
                choice("length", "New events last", AppSettings.durationChoices.map { ($0, $0 == 60 ? "1 hour" : "\($0) min") }, \.defaultDurationMinutes),
                toggle("weekends", "Hide weekends", \.hideWeekends),
                toggle("weeknumbers", "Show week numbers", \.showWeekNumbers),
                SettingsRowData(title: "Second time zone", detail: "Beside the hours of the day.", controls: [
                    SettingsControl(id: "zone", kind: .button(settings.secondTimeZone.map(TimeZoneList.city) ?? "Choose\u{2026}", .secondary) { [weak self] in self?.openPalette(.zone) })]),
                toggle("declined", "Show declined events", \.showDeclined),
            ]),
            SettingsGroupData(id: "notifications", title: "Notifications", rows: [
                choice("remind", "Remind me of", detail: "At the times set in the event. macOS does it for its own calendars.",
                       [(.all, "All events"), (.calls, "Calls only"), (.nothing, "Nothing")], \.remindsOf),
                toggle("minute", "Once more 1 minute before a call", enabled: settings.remindsOf != .nothing, \.notifyOneMinuteBefore),
                toggle("invitations", "New invitations", detail: "Each one once, with Yes, Maybe and No.", \.showsInvitations),
            ]),
        ]
    }

    /// Where a new event goes: asked only when there is a choice.
    private var newEventCalendar: [SettingsRowData] {
        _ = storeVersion
        let all = store.accounts.flatMap { a in a.calendars.filter(\.isWritable).map { (id: $0.id, title: $0.title, account: a.name) } }
        guard all.count > 1 else { return [] }
        let titles = all.map { c in all.filter { $0.title == c.title }.count > 1 ? "\(c.title) (\(c.account))" : c.title }
        return [SettingsRowData(title: "New events go to", controls: [SettingsControl(id: "newcal", opens: true, kind: .choice(titles, all.firstIndex { $0.id == newEventCalendarID }) { [weak self] in
            self?.settings.defaultCalendarID = all[$0].id
        })])]
    }

    /// Accounts with their calendars. Google accounts come first and can be removed; then the calendars of this Mac, all at once.
    private var calendarSettings: [SettingsGroupData] {
        _ = storeVersion
        let google = services.google
        let accounts = store.accounts
        func rows(_ a: CalendarAccount?) -> [SettingsRowData] {
            (a?.calendars ?? []).map { c in
                SettingsRowData(title: c.title, detail: c.isWritable ? nil : c.isBusyOnly ? "Busy times only" : "Read-only", dot: c.colorHex,
                                controls: [SettingsControl(id: "cal:" + c.id, kind: .toggle(!hiddenCalendars.contains(c.id)) { [weak self] in self?.toggleCalendar(c.id) })])
            }
        }
        var out = google.accounts.map { g in
            var buttons = [SettingsControl(id: "remove:" + g.email, kind: .button("Remove", .secondary) { [weak self] in self?.disconnectGoogle(g.email) })]
            if g.needsReconnect { buttons.append(SettingsControl(id: "again:" + g.email, kind: .button("Connect again", .primary) { google.reconnect(g.email) })) }
            return SettingsGroupData(id: g.email, rows: [SettingsRowData(title: g.email, detail: g.statusLine, controls: buttons)] + rows(accounts.first { $0.id == g.accountID }))
        }
        var add = google.finishing ? [] : [SettingsControl(id: "connect", kind: .button(google.connecting ? "Open the page again" : "Add", google.accounts.isEmpty ? .primary : .secondary) { [weak self] in self?.connectGoogle() })]
        if google.connecting { add.insert(SettingsControl(id: "cancel", kind: .button("Cancel", .secondary) { google.cancelConnect() }), at: 0) }
        let problem = google.config.clientID == nil && google.showsClientIDNote ? GoogleConfig.missingClientIDText : google.connectProblem
        out.append(SettingsGroupData(id: "add", rows: [SettingsRowData(title: google.accounts.isEmpty ? "Google account" : "Another Google account",
                                                                       detail: google.finishing ? google.connectingLine : google.connecting ? "Finish in your browser. If Google does not let you in, cancel and use another account." : problem, controls: add)]))
        var mac = [SettingsControl(id: "mac", kind: .toggle(usesMacCalendars) { [weak self] in guard let self else { return }; setMacCalendars(!usesMacCalendars) })]
        if macCalendarsBlocked { mac.insert(SettingsControl(id: "macAllow", kind: .button("Allow\u{2026}", .secondary) { [weak self] in self?.setMacCalendars(true) }), at: 0) }
        let twice = hiddenDuplicateAccounts
        let macDetail = macCalendarsBlocked ? "Horion may not see them yet. Allow it in System Settings, Privacy & Security, Calendars."
            : twice.isEmpty ? "iCloud, subscriptions and others from the Calendar app." : "Without \(twice.joined(separator: ", ")): Google brings those already."
        out.append(SettingsGroupData(id: "mac", rows: [SettingsRowData(title: "Calendars of this Mac", detail: macDetail, controls: mac)]))
        let google_ = Set(google.accounts.map(\.accountID))
        out += accounts.filter { !google_.contains($0.id) }.map { SettingsGroupData(id: $0.id, title: $0.name, rows: rows($0)) }
        if services.contacts.access != .allowed {
            let asked = services.contacts.access == .denied
            out.append(SettingsGroupData(id: "contacts", rows: [SettingsRowData(title: "Names from Contacts", detail: "Finds guests by name.", controls: [
                SettingsControl(id: "contacts", kind: .button(asked ? "Open System Settings" : "Allow\u{2026}", .secondary) { [weak self] in self?.allowContacts() })])]))
        }
        return out
    }

    private var shortcutSettings: [SettingsGroupData] {
        let keys: [(String, String, String?, WritableKeyPath<AppSettings, GlobalShortcut>, GlobalShortcut)] = [
            ("menu", "Open the menu bar menu", nil, \.menuShortcut, .menuDefault), ("app", "Show or hide Horion", nil, \.appShortcut, .appDefault),
            ("join", "Join a call", "While its notification shows.", \.joinShortcut, .joinDefault)]
        let rows = keys.map { k in
            let others = keys.filter { $0.0 != k.0 }.map { settings[keyPath: $0.3] }, now = settings[keyPath: k.3]
            let set: (GlobalShortcut) -> Void = { [weak self] in self?.settings[keyPath: k.3] = $0 }
            return SettingsRowData(title: k.1, detail: k.2, controls: [
                SettingsControl(id: "keys:" + k.0, kind: .recorder(now, others: others, fallback: k.4, set)),
                SettingsControl(id: "on:" + k.0, kind: .toggle(now.on) {
                    // Two shortcuts that are on never share keys: turning on a clash beeps, and new keys must be recorded first.
                    guard now.on || now.canTurnOn(among: others) else { NSSound.beep(); return }
                    var s = now; s.on.toggle(); set(s)
                })])
        }
        return [SettingsGroupData(id: "global", title: "From any app", rows: rows),
                SettingsGroupData(id: "all", rows: [SettingsRowData(title: "All other shortcuts", controls: [
                    SettingsControl(id: "sheet", kind: .button("Show", .secondary) { [weak self] in self?.overlay = .shortcuts })])])]
    }

    // MARK: Keyboard

    /// The keyboard's stops, top to bottom.
    var settingsStops: [SettingsControl] {
        [settingsPages] + settingsForm(services.settingsPage).flatMap { $0.rows.flatMap(\.controls) }.filter(\.enabled)
    }

    /// Tab, ⇧Tab, ↑ and ↓ move between the controls, ← and → choose in a row of choices (without a stop: the page), Space and Return
    /// press the control. True when the key was used.
    func settingsKey(_ k: KeyInput) -> Bool {
        guard !k.command, !k.control, !k.option, settingsFocus.recording == nil else { return false }
        let stops = settingsStops, focus = settingsFocus
        if let at = focus.at, !stops.contains(where: { $0.id == at }) {
            let was = focus.stops.firstIndex(of: at) ?? 0
            focus.at = stops[min(was, stops.count - 1)].id
        }
        defer { focus.stops = stops.map(\.id) }
        let i = stops.firstIndex { $0.id == focus.at }
        typealias R = ShortcutResolver
        switch k.keyCode {
        case R.keyTab, R.keyDown, R.keyUp:
            let back = k.keyCode == R.keyUp || (k.keyCode == R.keyTab && k.shift)
            settingsFocus.at = stops[i.map { ($0 + (back ? -1 : 1) + stops.count) % stops.count } ?? (back ? stops.count - 1 : 0)].id
        case R.keyLeft, R.keyRight:
            guard case .choice(let titles, let on, let set) = stops[i ?? 0].kind else { return true }
            let n = min(max((on ?? -1) + (k.keyCode == R.keyRight ? 1 : -1), 0), titles.count - 1)
            if n != on { set(n) }
        case R.keyReturn, R.keyEnter, 49:
            guard let i else { return true }
            switch stops[i].kind {
            case .toggle(_, let flip): flip()
            case .choice(let titles, let on, let set): set(((on ?? -1) + 1) % titles.count)
            case .button(_, _, let press): press()
            case .recorder: settingsFocus.recording = stops[i].id
            }
        default: return false
        }
        return true
    }
}

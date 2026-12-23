import AppKit
import SwiftUI
import Observation
import HorionKit

extension AppModel {
    /// The menu bar item and menu for the current clock: today and the next two days, hidden calendars left out.
    var menuBarMenu: MenuBarMenuModel {
        let today = math.startOfDay(now)
        let evs = index.events(in: DateInterval(start: math.addDays(today, -1), end: math.addDays(today, 3)))
            .filter { !hiddenCalendars.contains($0.calendarID) }
        return MenuBarMenu.build(events: evs, now: now, fmt: fmt, canRespondTo: { [store] in store.canRespond(calendarID: $0.calendarID) },
                                 guestAddresses: { menuBarGuestAddresses($0) }) { hexColor(of: $0) }
    }

    /// EventKit cannot set the user's own attendee status; the demo store can.
    var canChangeResponse: Bool { store.canRespond }

    /// The other guests' addresses: their own, or a teammate's of that name.
    func menuBarGuestAddresses(_ e: CalendarEvent) -> [String] {
        e.attendees.filter { !$0.isMe }.compactMap { a in
            a.email.isEmpty ? MenuBarMenu.guestAddress(a.label) ?? recentPeople.first { $0.name == a.label }?.email : a.email
        }
    }

    func menuBarSubmenu(for e: CalendarEvent) -> [MenuBarSubItem] {
        // per calendar: with Google connected, EventKit events still cannot take a reply
        MenuBarMenu.submenu(for: e, canRespond: store.canRespond(calendarID: e.calendarID), guestAddresses: menuBarGuestAddresses(e))
    }

    /// The editor's reply path (`setReply`): the same guards, and a held change stays held.
    func setResponse(_ status: ResponseStatus, for e: CalendarEvent) {
        setReply(status, eventID: e.id)
    }
}

/// The real menu bar item: an NSStatusItem whose NSMenu is rebuilt from `MenuBarMenuModel` each time it opens.
/// Event rows are custom views (`MenuBarRowView`) with a submenu arrow; a small icon says what a row's menu has.
@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    static var shared: MenuBarController?

    let model: AppModel
    let item: NSStatusItem
    let menu = NSMenu()

    init(model: AppModel) {
        self.model = model
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        observe()
    }

    /// Re-renders the item whenever the clock (on the minute), the setting, hidden calendars or the store change.
    private func observe() {
        withObservationTracking {
            updateItem()
        } onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.observe() } }
        }
    }

    func updateItem() {
        guard let button = item.button else { return }
        _ = model.storeVersion
        let sc = model.settings.menuShortcut
        button.toolTip = sc.on ? "Horion  \(sc.display)" : "Horion"
        let m = model.menuBarMenu
        guard let f = m.focus, model.settings.menuBarDisplay != .icon else {
            button.image = MenuBarArt.glyph(soon: m.focus?.soon ?? false)
            button.imagePosition = .imageOnly
            button.attributedTitle = NSAttributedString()
            return
        }
        // a template dot: white on a dark menu bar, black on a light one, like the text beside it
        let dot = MenuBarArt.dot(color: .black)
        dot.isTemplate = true
        button.image = dot
        button.imagePosition = .imageLeading
        button.attributedTitle = Self.itemTitle(title: model.settings.menuBarDisplay == .titleAndCountdown ? m.itemTitle : nil, countdown: f.text)
    }

    /// "Title  •  2 h 3 min left": a full-strength dot with room around it, the time at 72 %. Nothing is red.
    static func itemTitle(title: String?, countdown: String) -> NSAttributedString {
        let font = NSFont.systemFont(ofSize: 13, weight: .medium)
        let s = NSMutableAttributedString(string: " ", attributes: [.font: font])
        if let title {
            s.append(NSAttributedString(string: title, attributes: [.font: font, .foregroundColor: NSColor.labelColor]))
            s.append(NSAttributedString(string: "   \u{2022}   ", attributes: [.font: NSFont.systemFont(ofSize: 10, weight: .bold), .foregroundColor: NSColor.labelColor, .baselineOffset: 1]))
        }
        s.append(NSAttributedString(string: countdown, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor.labelColor.withAlphaComponent(title == nil ? 1 : 0.72),
        ]))
        return s
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) { if menu === self.menu { rebuild(menu) } }

    /// The menus open right now, the root first. Keys go to the deepest one with a highlight.
    private var open: [NSMenu] = []
    var isOpen: Bool { !open.isEmpty }
    private var keys: Any?

    func menuWillOpen(_ menu: NSMenu) {
        open.removeAll { $0 === menu }
        open.append(menu)
        guard menu === self.menu, keys == nil else { return }
        MenuBarHotKey.suspend()   // so the menu key reaches the menu's hidden Close item
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            MainActor.assumeIsolated { self?.key(e) ?? false } ? nil : e
        }
    }

    func menuDidClose(_ menu: NSMenu) {
        open.removeAll { $0 === menu }
        guard menu === self.menu else { return }
        open.removeAll()
        guard let keys else { return }
        NSEvent.removeMonitor(keys)
        self.keys = nil
        MenuBarHotKey.resume()
    }

    /// With nothing highlighted, Down starts at the first event and Up at the last one (not at Quit).
    /// Return or Enter on an event row opens it in Horion, even when the row has a menu.
    /// Returns true when the key was handled here.
    private func key(_ e: NSEvent) -> Bool {
        // the global keys go to their menu items (Close Menu, Open Horion), even when one is ⌘ plus a row key
        if model.settings.menuShortcut.matches(e) || model.settings.appShortcut.matches(e) { return false }
        if e.modifierFlags.intersection([.command, .option, .control, .shift]) == .command { return rowShortcut(e) }
        guard e.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty else { return false }
        let lit = open.reversed().lazy.compactMap(\.highlightedItem).first
        switch e.keyCode {
        case 36, 76:
            guard let it = lit, it.view is MenuBarRowView, let ev = it.representedObject as? CalendarEvent else { return false }
            menu.cancelTracking()
            show(ev)
            return true
        case 125, 126:
            guard lit == nil, open.count == 1 else { return false }
            let rows = menu.items.filter { $0.isEnabled && $0.view is MenuBarRowView }
            guard let target = e.keyCode == 125 ? rows.first : rows.last else { return false }
            let sel = Selector(("highlightItem:"))
            guard menu.responds(to: sel) else { return false }
            menu.perform(sel, with: target)
            for it in menu.items { it.view?.needsDisplay = true }
            return true
        default:
            return false
        }
    }

    /// ⌘J, ⌘E, ⌘C, ⌘O act on the highlighted row (or the row whose menu is open), never on the first row that has the key.
    private func rowShortcut(_ e: NSEvent) -> Bool {
        guard case let ch = KeyInput(e).letter, ["j", "e", "c", "o"].contains(ch) else { return false }
        let sub = open.reversed().lazy.compactMap { m -> NSMenu? in
            if m.items.contains(where: { $0.representedObject is MenuBarAction }) { return m }
            if let it = m.highlightedItem, it.view is MenuBarRowView { return it.submenu }
            return nil
        }.first
        if let it = sub?.items.first(where: { $0.isEnabled && $0.keyEquivalent == ch }) {
            menu.cancelTracking()
            runSub(it)
        }
        return true
    }

    /// Row views draw their own highlight: redraw the rows of the menu whose highlight moved.
    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        for it in menu.items { it.view?.needsDisplay = true }
    }

    /// Half the height of the screen the menu opens on.
    private var maxHeight: CGFloat {
        ((item.button?.window?.screen ?? NSScreen.main)?.visibleFrame.height ?? 900) * 0.5
    }

    func rebuild(_ menu: NSMenu) {
        menu.removeAllItems()
        let m = model.menuBarMenu
        let lines = MenuBarMenu.lines(m, maxHeight: maxHeight)
        let width = MenuBarRowView.width(for: lines, use24h: model.use24h)
        for (i, l) in lines.enumerated() {
            switch l {
            case .header(let t): menu.addItem(header(t, countdown: i == 0 ? m.focus?.text : nil))
            case .row(let r): menu.addItem(row(r, width: width))
            case .fold(let t, let d, let sections): menu.addItem(fold(t, detail: d, sections: sections, width: width))
            case .separator: menu.addItem(.separator())
            }
        }
        // The menu key closes the open menu: the hot keys are off while it is open, and an open menu runs its items' keys.
        let menuKey = model.settings.menuShortcut
        if menuKey.on, !menuKey.keyEquivalent.isEmpty {
            let close = command("Close Menu", key: menuKey.keyEquivalent, #selector(closeMenu))
            close.keyEquivalentModifierMask = menuKey.flags
            close.isHidden = true
            close.allowsKeyEquivalentWhenHidden = true
            menu.addItem(close)
        }
        menu.addItem(.separator())
        let app = model.settings.appShortcut
        let openItem = command("Open Horion", key: app.on ? app.keyEquivalent : "", #selector(openHorion))
        openItem.keyEquivalentModifierMask = app.flags
        menu.addItem(openItem)
        menu.addItem(command("Settings\u{2026}", key: ",", #selector(openSettings)))
        menu.addItem(.separator())
        menu.addItem(command("Quit Horion", key: "q", #selector(quit)))
    }

    private func header(_ text: String, countdown: String? = nil) -> NSMenuItem {
        let it = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        it.isEnabled = false
        let font = NSFont.menuFont(ofSize: 0)
        let s = NSMutableAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor])
        if let countdown {
            s.append(NSAttributedString(string: "  " + countdown, attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: font.pointSize, weight: .regular),
                .foregroundColor: NSColor.secondaryLabelColor,
            ]))
        }
        it.attributedTitle = s
        return it
    }

    private func row(_ r: MenuBarMenuModel.Row, width: CGFloat) -> NSMenuItem {
        let it = NSMenuItem(title: "\(r.start)\t\(r.title)", action: #selector(openEvent(_:)), keyEquivalent: "")
        it.target = self
        it.representedObject = r.event
        let v = MenuBarRowView(content: .event(r), width: width, use24h: model.use24h)
        v.onClick = { [weak self] in self?.menu.cancelTracking(); self?.show(r.event) }
        v.onJoin = { [weak self] in self?.menu.cancelTracking(); self?.model.joinCall(r.event) }
        if r.join, let call = r.call { it.toolTip = "Join \(call.name)" }
        it.view = v
        let sub = NSMenu()
        sub.autoenablesItems = false
        sub.delegate = self
        for s in model.menuBarSubmenu(for: r.event) { sub.addItem(subItem(s, r.event)) }
        it.submenu = sub
        return it
    }

    /// The day after, or the rows that did not fit: one row, its list in a submenu.
    private func fold(_ title: String, detail: String?, sections: [MenuBarMenuModel.Section], width: CGFloat) -> NSMenuItem {
        let it = NSMenuItem(title: title + (detail.map { "\t" + $0 } ?? ""), action: nil, keyEquivalent: "")
        it.view = MenuBarRowView(content: .fold(title: title, detail: detail), width: width, use24h: model.use24h)
        let sub = NSMenu()
        sub.autoenablesItems = false
        sub.delegate = self
        let w = MenuBarRowView.width(for: sections.flatMap { $0.rows.map(MenuBarLine.row) }, use24h: model.use24h)
        for s in sections {
            sub.addItem(header(s.title))
            for r in s.rows { sub.addItem(row(r, width: w)) }
        }
        if sections.count == 1, let day = sections[0].rows.first?.event.start {
            sub.addItem(.separator())
            let show = command("Show the day in Horion", key: "", #selector(showDay(_:)))
            show.representedObject = day
            sub.addItem(show)
        }
        it.submenu = sub
        return it
    }

    private func subItem(_ s: MenuBarSubItem, _ e: CalendarEvent) -> NSMenuItem {
        switch s {
        case .separator: return .separator()
        case .header(let t): return header(t)
        default:
            let it = NSMenuItem(title: s.title, action: #selector(runSub(_:)), keyEquivalent: Self.key(s))
            it.target = self
            it.representedObject = MenuBarAction(item: s, event: e)
            if case .respond(_, let checked) = s { it.state = checked ? .on : .off }
            return it
        }
    }

    /// Row menu shortcuts: ⌘J Join, ⌘E Email, ⌘C Copy details, ⌘O Show in Horion.
    static func key(_ s: MenuBarSubItem) -> String {
        switch s {
        case .join: "j"
        case .email: "e"
        case .copy: "c"
        case .show: "o"
        default: ""
        }
    }

    private func command(_ title: String, key: String, _ action: Selector) -> NSMenuItem {
        let it = NSMenuItem(title: title, action: action, keyEquivalent: key)
        it.target = self
        return it
    }

    // MARK: Actions

    @objc private func openEvent(_ sender: NSMenuItem) {
        guard let e = sender.representedObject as? CalendarEvent else { return }
        show(e)
    }

    @objc private func runSub(_ sender: NSMenuItem) {
        guard let a = sender.representedObject as? MenuBarAction else { return }
        switch a.item {
        case .join: model.joinCall(a.event)   // the same Join as everywhere (ends the notifications, `--no-open-links`)
        case .email(_, let url): NSWorkspace.shared.open(url)
        case .respond(let status, _): model.setResponse(status, for: a.event)
        case .copy: model.copyToPasteboard(MenuBarMenu.details(model.event(id: a.event.id) ?? a.event, fmt: model.fmt))
        case .show: show(a.event)
        case .header, .separator: break
        }
    }

    @objc private func showDay(_ sender: NSMenuItem) {
        guard let d = sender.representedObject as? Date else { return }
        MainWindow.show()
        model.goTo(day: d)
    }

    private func show(_ e: CalendarEvent) {
        MainWindow.show()
        model.open(event: e)
    }

    @objc private func closeMenu() {}   // choosing it closes the menu
    /// Clicked, it shows Horion; through the app key (off as a hot key while the menu is open) it shows or hides it.
    @objc private func openHorion() {
        if let e = NSApp.currentEvent, e.type == .keyDown, model.settings.appShortcut.matches(e) { MainWindow.toggle() } else { MainWindow.show() }
    }
    @objc private func openSettings() { MainWindow.show(); model.handle(.settings) }
    @objc private func quit() { NSApp.terminate(nil) }
}

/// A row menu entry and the event it acts on.
final class MenuBarAction: NSObject {
    let item: MenuBarSubItem
    let event: CalendarEvent
    init(item: MenuBarSubItem, event: CalendarEvent) { self.item = item; self.event = event }
}

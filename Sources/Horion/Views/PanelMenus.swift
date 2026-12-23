import SwiftUI
import AppKit
import HorionKit

// The editor's menus (design/mockup-v4 `.pop`, `popHTML`, `place()`): `.surface()`, padding 4, 28 pt rows.
// They are drawn in the window (not as NSMenus) so the calendar menu can hold the colour grid and snapshots can show them.

/// The layer over the whole window that draws the open menu next to its anchor. A press outside closes it. `frames` are the anchor
/// preferences resolved in the window (RootView's `overlayPreferenceValue`): they are exact in every layout pass.
struct PanelMenuLayer: View {
    @Environment(AppModel.self) private var model
    static let space = "horion.root"
    let frames: [PanelMenu: CGRect]
    /// Measured size per menu: a menu stays invisible until it is measured, so it never shows in the wrong place.
    @State private var sizes: [PanelMenu: CGSize] = [:]

    var body: some View {
        let menus = model.panelMenus
        GeometryReader { geo in
            if let m = menus.open, let a = frames[m] {
                ZStack(alignment: .topLeading) {
                    if m != .places && !AppModel.fieldPickers.contains(m) {
                        Color.clear.contentShape(Rectangle()).onTapGesture { model.closePanelMenu() }
                    }
                    let size = sizes[m]
                    PanelMenuContent(menu: m)
                        .padding(Space.xs)
                        .frame(width: Self.width(m), alignment: .topLeading)
                        .surface()
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { sizes[m] = $0 }
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { menus.menuFrame = $0 }
                        .opacity(size == nil ? 0 : 1)
                        .offset(Self.origin(m, anchor: a, size: size ?? .zero, in: geo.size))
                        .transition(.opacity.combined(with: .offset(y: -4)))
                }
            }
        }
        .animation(Motion.fast, value: menus.open)
        .onChange(of: frames, initial: true) { _, f in menus.frames = f }
    }

    static func width(_ m: PanelMenu) -> CGFloat {
        switch m {
        case .calendar: 224
        case .guests: 400
        case .maps: 272
        case .places: 296
        case .reminders: 136
        case .availability: 84
        case .visibility: 164
        case .call: 190
        case .send, .inviteSend: 260
        case .deleteSend: 300
        case .startTime: 64
        case .endTime: 136
        case .datePicker: 236
        case .timeZone: 296
        case .repeats: 264
        }
    }

    /// Every panel menu opens left of the panel, over the grid (v21 `popPlace: left`): it ends 8 pt left of the right column,
    /// 6 above its anchor, so its first row is level with the field or button. Always 8 pt inside the window.
    static func origin(_ m: PanelMenu, anchor r: CGRect, size: CGSize, in win: CGSize) -> CGSize {
        let w = width(m), h = size.height
        let x = win.width - PanelMetrics.width - w - 8
        let y = r.minY - 6
        return CGSize(width: max(8, min(x, win.width - w - 8)), height: max(8, min(y, win.height - h - 8)))
    }
}

/// Frames of the controls that open a menu (`panelMenuAnchor`), as anchors: resolved in the window by RootView.
struct EditorAnchorKey: PreferenceKey {
    static let defaultValue: [PanelMenu: Anchor<CGRect>] = [:]
    static func reduce(value: inout [PanelMenu: Anchor<CGRect>], nextValue: () -> [PanelMenu: Anchor<CGRect>]) {
        value.merge(nextValue()) { _, new in new }
    }
}

extension View {
    /// Publishes this control's frame for the menu it opens.
    func panelMenuAnchor(_ m: PanelMenu) -> some View {
        // merged with the menus inside it (a row keeps its fields' menus)
        transformAnchorPreference(key: EditorAnchorKey.self, value: .bounds) { all, a in all[m] = a }
    }
}

/// `.pop .it`: 28 pt, padding 4 x 10, hover fill. An optional check column (14 pt) leads.
struct PopItem<Label: View, End: View>: View {
    var check: Bool?
    var danger = false
    var alignTop = false
    /// The keyboard's row (Return picks it).
    var highlighted = false
    /// The row's key in a menu that is not typed into: the pointer moves the keyboard's highlight, so only one row looks chosen.
    var row: String?
    let action: () -> Void
    @ViewBuilder var label: Label
    @ViewBuilder var end: End
    @State private var hover = false
    @Environment(AppModel.self) private var model
    @Environment(\.hoverWash) private var wash

    var body: some View {
        let h = row.map { $0 == model.panelMenus.highlight } ?? (hover || highlighted)
        Button(action: action) {
            HStack(alignment: alignTop ? .top : .center, spacing: 10) {
                if let check {
                    PanelIcon(name: .check, size: 14, color: Theme.fg).opacity(check ? 1 : 0).frame(width: 14)
                }
                // the label takes the free width: no spacer gap after it when the row has no end
                label.frame(maxWidth: .infinity, alignment: .leading)
                end
            }
            .font(.text).foregroundStyle(danger ? Theme.replyNo : Theme.fg)
            .padding(.horizontal, 10).padding(.vertical, alignTop ? 7 : 4)
            .frame(maxWidth: .infinity, minHeight: Dim.row, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.inner).fill(h ? wash : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0; if $0, let row { model.panelMenus.pointAt(row) } }
    }
}

extension PanelMenuState {
    /// The pointer moves the highlight. A menu that a key press opens under a resting pointer keeps the keyboard's row.
    func pointAt(_ row: String) { if NSApp.currentEvent?.type != .keyDown { highlight = row } }
}

extension PopItem where End == EmptyView {
    init(check: Bool? = nil, danger: Bool = false, alignTop: Bool = false, highlighted: Bool = false, row: String? = nil, action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.init(check: check, danger: danger, alignTop: alignTop, highlighted: highlighted, row: row, action: action, label: label, end: { EmptyView() })
    }
}

/// `.pop .sec`: small fg3 heading, 8 above and 4 under; `indent` lines it up with the text after a check column.
struct PopSection: View {
    let text: String
    var indent = false
    var body: some View {
        Text(text).font(.small).foregroundStyle(Theme.fg3).lineLimit(1).truncationMode(.tail)
            .padding(.leading, indent ? 34 : 10).padding(.trailing, 10).padding(.top, 8).padding(.bottom, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// `.pop .sep`
struct PopSep: View {
    var body: some View { Rectangle().fill(Theme.hair).frame(height: 1).padding(.vertical, 6).padding(.horizontal, 4) }
}

/// Title and a second line in fg3 (`.mt` with `.sub2`).
struct PopTwoLine: View {
    let title: Text
    let sub: String
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            title.lineLimit(1).frame(height: 18)
            if !sub.isEmpty { Text(sub).font(.small).foregroundStyle(Theme.fg3).lineLimit(1).frame(height: 16) }
        }
    }
}

/// The contents of each menu.
struct PanelMenuContent: View {
    @Environment(AppModel.self) private var model
    let menu: PanelMenu

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch menu {
            case .calendar: PanelCalendarMenu()
            case .reminders: reminders
            case .availability: availability
            case .visibility: visibility
            case .maps: maps
            case .places: places
            case .call: call
            case .guests: PanelGuestMenu()
            case .startTime, .endTime: PanelTimeList(menu: menu)
            case .datePicker: PanelDatePicker()
            case .timeZone: PanelZoneList()
            case .repeats: PanelRepeatMenu()
            case .send:
                PopItem(danger: true, action: { model.discardUnsent() }) { Text("Discard changes") }
                PopItem(action: { model.sendUnsent(notify: false) }) { Text("Save without sending") } end: {
                    PanelIcon(name: .help, size: 15).help("Saves the change in Google. Nobody gets an email.")
                }
            case .inviteSend:
                PopItem(action: { model.closePanelMenu(); model.saveDraft(notify: false) }) { Text("Save without sending invite") } end: {
                    PanelIcon(name: .help, size: 15).help("Saves the event. Guests get nothing yet.")
                }
            case .deleteSend:
                PopItem(action: {
                    if case .deleteWithGuests(let id)? = model.overlay { model.deleteWithGuests(id, notify: false) }
                }) { Text("Delete without cancellation email") } end: {
                    PanelIcon(name: .help, size: 15).help("Guests keep the event in their calendars.")
                }
            }
        }
    }

    private var reminders: some View {
        let on = model.selectedEvent?.reminders ?? []
        return ForEach(Reminders.choices, id: \.self) { r in
            PopItem(check: on.contains(r), row: "menu:rem\(r)", action: { model.toggleReminder(r) }) {
                Text(Reminders.label(r)).font(.textTab).lineLimit(1).fixedSize()
            }
        }
    }

    private var availability: some View {
        let cur = model.selectedEvent?.availability
        return ForEach(Availability.allCases, id: \.self) { a in
            let key = "menu:avail:\(a.rawValue)"
            PopItem(check: cur == a, row: key, action: {
                model.closePanelMenu(); model.updateSelected { $0.availability = a }
            }) { Text(PanelDetailView.availability(a)).lineLimit(1).fixedSize() }
        }
    }

    private var visibility: some View {
        let cur = model.selectedEvent?.visibility
        return ForEach(EventVisibility.allCases, id: \.self) { v in
            let key = "menu:vis:\(v.rawValue)"
            PopItem(check: cur == v, row: key, action: {
                model.closePanelMenu(); model.updateSelected { $0.visibility = v }
            }) { Text(PanelDetailView.visibility(v)).lineLimit(1).fixedSize() }
        }
    }

    @ViewBuilder private var maps: some View {
        let loc = model.selectedEvent?.location ?? ""
        PopSection(text: loc)
        PopItem(action: { model.openMaps(.apple) }) { HStack(spacing: 10) { MapLogo(kind: .apple); Text("Open in Apple Maps") } }
        PopItem(action: { model.openMaps(.google) }) { HStack(spacing: 10) { MapLogo(kind: .google); Text("Open in Google Maps") } }
        PopSep()
        PopItem(action: { model.copyLocation() }) { HStack(spacing: 10) { PanelIcon(name: .copy, size: 15, color: Theme.fg2); Text("Copy address") } }
    }

    @ViewBuilder private var places: some View {
        let q = model.panelMenus.placeQuery.trimmingCharacters(in: .whitespaces)
        ForEach(Array(model.panelMenus.places.enumerated()), id: \.element) { i, p in
            PopItem(alignTop: true, highlighted: i == 0, action: { model.pickPlace(p.text) }) {
                HStack(alignment: .top, spacing: 10) {
                    PanelIcon(name: .pin, size: 15).padding(.top, 1)
                    PopTwoLine(title: PanelMenuContent.highlight(p.title, q), sub: p.subtitle)
                }
            }
        }
        PopSep()
        PopItem(action: { model.pickPlace(model.panelMenus.placeQuery) }) {
            HStack(spacing: 10) {
                PanelIcon(name: .notes, size: 15)
                Text("Use \u{201C}\(model.panelMenus.placeQuery)\u{201D} as written").foregroundStyle(Theme.fg2).lineLimit(1)
            }
        }
    }

    @ViewBuilder private var call: some View {
        if model.canInventVideoLink {
            PopItem(alignTop: true, row: "menu:meet", action: { model.addMeet() }) {
                HStack(alignment: .top, spacing: 10) {
                    CallLogo(kind: .meet, size: 16).padding(.top, 2)
                    PopTwoLine(title: Text("Google Meet"), sub: model.isDraftOpen ? "Link made when you save" : "A new meeting link")
                }
            }
            PopSep()
        }
        PopItem(row: "menu:paste", action: { model.startPastingLink() }) {
            HStack(spacing: 10) { PanelIcon(name: .link, size: 16); Text("Paste a link\u{2026}") }
        }
    }

    /// The query in bold inside a name (mockup `hl`).
    static func highlight(_ text: String, _ q: String) -> Text {
        guard !q.isEmpty, let r = text.range(of: q, options: .caseInsensitive) else { return Text(text) }
        return Text(text[..<r.lowerBound]) + Text(text[r]).font(.textSemibold) + Text(text[r.upperBound...])
    }
}

/// The guest field's suggestions: people not on the list yet, "Recent" when the field is empty.
struct PanelGuestMenu: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let q = model.panelMenus.guestQuery
        let list = model.guestSuggestions(q)
        if q.trimmingCharacters(in: .whitespaces).isEmpty { PopSection(text: "Recent") }
        else if list.isEmpty { PopSection(text: "Nobody found. Type a full address to invite it.").padding(.bottom, 4) }
        ForEach(Array(list.enumerated()), id: \.element) { i, t in
            let key = "menu:guest:\(t.email)"
            PopItem(highlighted: model.panelMenus.highlight.map { $0 == key } ?? (i == 0), action: { model.addGuest(t) }) {
                PopTwoLine(title: PanelMenuContent.highlight(t.name, q.trimmingCharacters(in: .whitespaces)), sub: t.email)
            } end: {
                switch model.peopleSource(t) {
                case .recent: PanelIcon(name: .history, size: 14).help("Recent guest")
                case .contacts: PanelIcon(name: .contacts, size: 14).help("macOS Contacts")
                case .google: PanelIcon(name: .google, size: 14).help("Google contacts")
                }
            }
        }
        PopSep()
        if !model.services.contacts.isAllowed {
            PopItem(action: { model.closePanelMenu(); model.allowContacts() }) {
                HStack(spacing: 10) { PanelIcon(name: .contacts, size: 15, color: Theme.fg2); Text("Allow Contacts access to find more people").foregroundStyle(Theme.fg2) }
            }
        } else {
            // the legend of the source icons (mockup: recent, Contacts, Google)
            HStack(spacing: 12) {
                HStack(spacing: 4) { PanelIcon(name: .history, size: 12, color: Theme.fg3); Text("recent") }
                HStack(spacing: 4) { PanelIcon(name: .contacts, size: 12, color: Theme.fg3); Text("Contacts") }
                if !model.services.googlePeople.isEmpty { HStack(spacing: 4) { PanelIcon(name: .google, size: 12, color: Theme.fg3); Text("Google") } }
            }
            .font(.small).foregroundStyle(Theme.fg3).padding(.horizontal, 10).frame(height: 26)
        }
    }
}

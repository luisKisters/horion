import SwiftUI
import AppKit
import HorionKit

// The editor's menus (design/mockup-v4 `.pop`, `popHTML`, `place()`): `.surface()`, padding 4, 28 pt rows.
// They are drawn in the window (not as NSMenus) so the pickers can hold a month and snapshots can show them.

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
            // Never over a dialog: this layer is on top of it, and would take the click that answers it.
            // A menu of the more menu opens in its place (also when a pick gives the event a row for it)
            if model.overlay == nil, let m = menus.open, let a = (menus.fromMore ? nil : frames[m]) ?? frames[.more] {
                ZStack(alignment: .topLeading) {
                    if m != .places && !AppModel.fieldPickers.contains(m) {
                        Color.clear.contentShape(Rectangle()).onTapGesture { model.closePanelMenu() }
                    }
                    let size = sizes[m]
                    PanelMenuContent(menu: m)
                        .padding(Space.xs)
                        .frame(width: Self.width(m, use24h: model.use24h), alignment: .topLeading)
                        .surface()
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { sizes[m] = $0 }
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { menus.menuFrame = $0 }
                        .opacity(size == nil ? 0 : 1)
                        .offset(Self.origin(anchor: a, size: size ?? .zero, in: geo.size))
                        .transition(.opacity.combined(with: .offset(y: -4)))
                }
            }
        }
        .animation(Motion.fast, value: menus.open)
        .onChange(of: frames, initial: true) { _, f in menus.frames = f }
    }

    static func width(_ m: PanelMenu, use24h: Bool = true) -> CGFloat {
        switch m {
        case .calendar: 224
        case .guests: 400
        case .maps: 272
        case .places: 296
        case .more: 232
        case .color, .reminders: 176
        case .availability, .visibility: 136
        case .call: 190
        case .startTime: use24h ? 64 : 84
        case .endTime: use24h ? 144 : 164
        case .datePicker, .lastDay: 236
        case .timeZone: 296
        case .repeats: 264
        }
    }

    /// Every panel menu opens left of the panel, over the grid (v21 `popPlace: left`): it ends 8 pt left of the right column,
    /// 6 above its anchor, so its first row is level with the field or button. Always 8 pt inside the window.
    static func origin(anchor r: CGRect, size: CGSize, in win: CGSize) -> CGSize {
        let w = size.width, h = size.height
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

/// `.pop .it`: 28 pt, a `menuRow`. An optional check column (14 pt) leads.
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

    var body: some View {
        let h = row.map { $0 == model.panelMenus.highlight } ?? (hover || highlighted)
        Button(action: action) {
            HStack(alignment: alignTop ? .top : .center, spacing: Space.s) {
                if let check {
                    PanelIcon(name: .check, color: Theme.fg).opacity(check ? 1 : 0)
                }
                // the label takes the free width: no spacer gap after it when the row has no end
                label.frame(maxWidth: .infinity, alignment: .leading)
                end
            }
            .font(.text).foregroundStyle(danger ? Theme.replyNo : Theme.fg)
            .padding(.vertical, alignTop ? 6 : Space.xs)
            .menuRow(h)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0; if $0, let row { model.panelMenus.pointAt(row) } }
    }
}

extension PanelMenuState {
    /// The pointer moves the highlight. A menu that a key press opens under a resting pointer keeps the keyboard's row.
    func pointAt(_ row: String) { if KeyRouter.shared.mouseMoved { highlight = row } }
}

extension PopItem where End == EmptyView {
    init(check: Bool? = nil, danger: Bool = false, alignTop: Bool = false, highlighted: Bool = false, row: String? = nil, action: @escaping () -> Void, @ViewBuilder label: () -> Label) {
        self.init(check: check, danger: danger, alignTop: alignTop, highlighted: highlighted, row: row, action: action, label: label, end: { EmptyView() })
    }
}

/// The heading of a part of a menu, the section label of everywhere else; `indent` lines it up with the text after a check column.
struct PopSection: View {
    let text: String
    var indent = false
    var body: some View {
        Text(text).font(.label).foregroundStyle(Theme.fg2).lineLimit(1).truncationMode(.middle)
            .padding(.leading, Space.s + (indent ? Dim.iconGlyphSmall + Space.s : 0)).padding(.trailing, Space.s)
            .frame(maxWidth: .infinity, minHeight: Dim.row, alignment: .leading)
    }
}

/// A sentence in a menu that has no rows to show.
struct PopHint: View {
    let text: String
    var body: some View {
        Text(text).font(.small).foregroundStyle(Theme.fg3).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Space.s).frame(maxWidth: .infinity, minHeight: Dim.row, alignment: .leading)
    }
}

/// The line between the parts of a menu.
struct PopSep: View {
    var body: some View { Hairline().padding(Space.xs) }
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
            case .more, .calendar, .color, .reminders, .availability, .visibility, .maps, .call: PanelChoiceList(menu: menu)
            case .places: places
            case .guests: PanelGuestMenu()
            case .startTime, .endTime: PanelTimeList(menu: menu)
            case .datePicker, .lastDay: PanelDatePicker(last: menu == .lastDay)
            case .timeZone: PanelZoneList()
            case .repeats: PanelRepeatMenu()
            }
        }
    }

    @ViewBuilder private var places: some View {
        let q = model.panelMenus.placeQuery.trimmingCharacters(in: .whitespaces)
        let hl = model.panelMenus.highlight
        ForEach(model.panelMenus.places, id: \.self) { p in
            PopItem(alignTop: true, highlighted: hl == "menu:place:\(p.text)", action: { model.pickPlace(p.text) }) {
                HStack(alignment: .top, spacing: Space.s) {
                    PanelIcon(name: .pin, size: Dim.iconGlyph).padding(.top, 1)
                    PopTwoLine(title: PanelMenuContent.highlight(p.title, q), sub: p.subtitle)
                }
            }
        }
        PopSep()
        PopItem(highlighted: hl == "menu:asis", action: { model.pickPlace(model.panelMenus.placeQuery) }) {
            HStack(spacing: Space.s) {
                PanelIcon(name: .notes, size: Dim.iconGlyph)
                Text("Use \u{201C}\(model.panelMenus.placeQuery)\u{201D} as written").foregroundStyle(Theme.fg2).lineLimit(1)
            }
        }
    }

    /// The query in bold inside a name (mockup `hl`).
    static func highlight(_ text: String, _ q: String) -> Text {
        guard !q.isEmpty, let r = text.range(of: q, options: .caseInsensitive) else { return Text(text) }
        return Text(text[..<r.lowerBound]) + Text(text[r]).font(.textSemibold) + Text(text[r.upperBound...])
    }
}

/// A menu that is a plain list (`PanelMenuChoice`): the same rows for the pointer and the keyboard.
struct PanelChoiceList: View {
    @Environment(AppModel.self) private var model
    let menu: PanelMenu
    var body: some View {
        ForEach(model.panelMenuChoices(menu), id: \.key) { c in
            if c.separated { PopSep() }
            if let s = c.section { PopSection(text: s, indent: c.check != nil) }
            PopItem(check: c.check, danger: c.danger, alignTop: !c.sub.isEmpty, row: c.key, action: { pick(c) }) {
                HStack(alignment: c.sub.isEmpty ? .center : .top, spacing: Space.s) {
                    if let m = c.mark { mark(m).padding(.top, c.sub.isEmpty ? 0 : 2) }
                    PopTwoLine(title: Text(c.title).font(.textTab), sub: c.sub)
                }
            } end: {
                if let v = c.value { Text(v).font(.small).foregroundStyle(Theme.fg3).lineLimit(1).fixedSize() }
                if let k = c.shortcut { Keycap(text: k) }
                if c.opens != nil { PanelIcon(name: .right) }
            }
        }
    }

    /// The pointer opens the next menu without a highlighted row.
    private func pick(_ c: PanelMenuChoice) {
        if let m = c.opens { model.openPanelMenu(m) } else { model.pick(c) }
    }

    @ViewBuilder private func mark(_ m: PanelMenuChoice.Mark) -> some View {
        switch m {
        case .swatch(let hex): Circle().fill(Theme.calendarMark(hex)).frame(width: Dim.dot, height: Dim.dot)
        case .icon(let n): PanelIcon(name: n, size: 16, color: Theme.fg2)
        case .call(let k): CallLogo(kind: k, size: 16)
        case .appleMaps: MapLogo(kind: .apple)
        case .googleMaps: MapLogo(kind: .google)
        }
    }
}

/// The guest field's suggestions: people not on the list yet, "Recent" when the field is empty.
struct PanelGuestMenu: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let q = model.panelMenus.guestQuery
        let list = model.guestSuggestions(q)
        if q.trimmingCharacters(in: .whitespaces).isEmpty { PopSection(text: "Recent") }
        else if list.isEmpty { PopHint(text: "Nobody found. Type a full address to invite it.") }
        ForEach(Array(list.enumerated()), id: \.element) { i, t in
            let key = "menu:guest:\(t.email)"
            PopItem(highlighted: model.panelMenus.highlight.map { $0 == key } ?? (i == 0), action: { model.addGuest(t) }) {
                PopTwoLine(title: PanelMenuContent.highlight(t.name, q.trimmingCharacters(in: .whitespaces)), sub: t.email)
            } end: {
                switch model.peopleSource(t) {
                case .recent: PanelIcon(name: .history).help("Recent guest")
                case .contacts: PanelIcon(name: .contacts).help("macOS Contacts")
                case .google: PanelIcon(name: .google).help("Google contacts")
                }
            }
        }
        PopSep()
        if !model.services.contacts.isAllowed {
            PopItem(action: { model.closePanelMenu(); model.allowContacts() }) {
                HStack(spacing: Space.s) { PanelIcon(name: .contacts, size: Dim.iconGlyph, color: Theme.fg2); Text("Allow Contacts access to find more people").foregroundStyle(Theme.fg2) }
            }
        } else {
            // the legend of the source icons (mockup: recent, Contacts, Google)
            HStack(spacing: Space.m) {
                HStack(spacing: Space.xs) { PanelIcon(name: .history); Text("recent") }
                HStack(spacing: 4) { PanelIcon(name: .contacts); Text("Contacts") }
                if !model.services.googlePeople.isEmpty { HStack(spacing: 4) { PanelIcon(name: .google); Text("Google") } }
            }
            .font(.small).foregroundStyle(Theme.fg3).padding(.horizontal, Space.s).frame(height: Dim.row)
        }
    }
}

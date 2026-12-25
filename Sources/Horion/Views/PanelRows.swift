import SwiftUI
import AppKit
import HorionKit

// The parts of the event panel's rows (`PanelDetailView`).

/// A row: its icon in the icon column, its content from the text column to the right edge, 20 pt line boxes in a 28 pt row.
struct EditorRowBox<Mark: View, Content: View>: View {
    @ViewBuilder var mark: Mark
    @ViewBuilder var content: Content
    var body: some View {
        HStack(alignment: .top, spacing: PanelMetrics.gap) {
            mark.frame(width: PanelMetrics.icon, height: 20)
            content.frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
        }
        .padding(.vertical, (PanelMetrics.row - 20) / 2)
    }
}

extension EditorRowBox where Mark == PanelIcon {
    init(icon: PanelIcon.Name, @ViewBuilder content: () -> Content) { self.init(mark: { PanelIcon(name: icon, size: PanelMetrics.icon) }, content: content) }
}

/// What a new event does not have yet: its icon and name, quiet, where the filled row will stand. The whole line is the button.
struct PanelEmptyRow: View {
    @Environment(AppModel.self) private var model
    let row: EditorRow
    var body: some View {
        EditorRowBox(icon: PanelAddStrip.icon(row)) {
            Button { model.addRow(row) } label: {
                Text(row.name ?? "").foregroundStyle(Theme.fg3).lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading).contentShape(Rectangle())
                    .editorField(focused: false, editable: true)
            }
            .buttonStyle(.plain).accessibilityLabel(row.placeholder ?? "")
            .panelStop(.add(row))
            .modifier(AddMenuAnchor(row: row))
        }
    }
}

/// A value that a menu changes ("10 min before", "Free").
struct PanelValueRow: View {
    @Environment(AppModel.self) private var model
    let text: String
    let menu: PanelMenu
    let stop: PanelStop
    var enabled = true
    /// Opens the menu another way (the Repeat menu holds its steps).
    var open: (() -> Void)?
    var body: some View {
        Button { if let open { open() } else { model.openPanelMenu(menu) } } label: {
            Text(text).foregroundStyle(Theme.fg).lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading).contentShape(Rectangle())
                .editorField(focused: false, editable: enabled, held: model.panelMenus.open == menu)
        }
        .buttonStyle(.plain).disabled(!enabled)
        .panelStop(stop)
        .panelMenuAnchor(menu)
    }
}

/// One line of icon buttons for what the event does not have yet; their glyphs start on the icon column.
struct PanelAddStrip: View {
    @Environment(AppModel.self) private var model
    let adds: [EditorRow]
    @State private var hovered: EditorRow?
    /// The word for an icon: under the pointer, or where the keyboard is; not over the menu the button has opened.
    private func tip(_ r: EditorRow) -> String? {
        let shows = hovered == r || (hovered == nil && model.panelMenus.stop == .add(r))
        return shows && model.panelMenus.open == nil ? r.placeholder : nil
    }
    var body: some View {
        HStack(spacing: 4) {
            ForEach(adds, id: \.self) { r in
                IconButton(icon: Self.icon(r), name: r.placeholder ?? "", tooltip: false) { model.addRow(r) }
                    .onHover { if $0 { hovered = r } else if hovered == r { hovered = nil } }
                    .iconTip(tip(r), .bottomLeading)
                    .panelStop(.add(r), radius: Radius.small, inset: 0)
                    .modifier(AddMenuAnchor(row: r))
            }
        }
        .padding(.leading, -(PanelMetrics.row - PanelMetrics.icon) / 2)
        .padding(.top, 4)
        .zIndex(1)
    }

    static func icon(_ r: EditorRow) -> PanelIcon.Name {
        switch r {
        case .participants: .users
        case .call: .video
        case .location: .pin
        case .repeats: .repeats
        default: .notes
        }
    }
}

/// The call and Repeat menus open from their add button while there is no row.
private struct AddMenuAnchor: ViewModifier {
    let row: EditorRow
    func body(content: Content) -> some View {
        switch row {
        case .call: content.panelMenuAnchor(.call)
        case .repeats: content.panelMenuAnchor(.repeats)
        default: content
        }
    }
}

/// Going? Yes · Maybe · No. Read-only (the answer as text) when the store cannot write my reply (EventKit).
struct PanelGoingRow: View {
    @Environment(AppModel.self) private var model
    let e: CalendarEvent
    var body: some View {
        HStack(spacing: 10) {
            Text("Going?").foregroundStyle(Theme.fg2)
            Spacer(minLength: 0)
            if model.canRespond(e) {
                Segmented(options: [(ResponseStatus.confirmed, "Yes"), (.tentative, "Maybe"), (.declined, "No")], selection: e.myReply) { model.setMyReply($0) }
                    .panelStop(.going, inset: -3)
                    .padding(.vertical, -3)
            } else {
                Text(PanelText.response(e.myReply)).foregroundStyle(Theme.fg)
                    .help("Horion cannot answer for this calendar. Answer in the Calendar app.")
            }
        }
        .frame(minHeight: 20)
    }
}

/// A field of the panel: it looks like text until the pointer is on it (hover fill) or the keyboard is in it (raised, the focus ring on
/// its edge). Its padding hangs outside the text column on the edges in `hang`.
struct EditorFieldChrome: ViewModifier {
    var focused: Bool
    var editable: Bool
    /// Its menu is open: the hover fill stays.
    var held = false
    /// The text was refused.
    var bad = false
    var hang: Edge.Set = .horizontal
    @State private var hover = false
    func body(content: Content) -> some View {
        let on = focused && editable, h = editable && (held || hover), shape = RoundedRectangle(cornerRadius: Radius.control)
        content
            .padding(.horizontal, Space.s).padding(.vertical, 3)
            .background(shape.fill(on ? Theme.raised : h ? Theme.hoverRail : .clear))
            .overlay { if bad { shape.strokeBorder(Theme.replyNo, lineWidth: 2) } }
            .focusRing(on && !bad, inset: 0)
            .padding(hang, -Space.s).padding(.vertical, -3)
            .onHover { hover = $0 }
            .animation(Motion.fast, value: h)
            .animation(Motion.fast, value: focused)
    }
}

extension View {
    func editorField(focused: Bool, editable: Bool, held: Bool = false, bad: Bool = false, hang: Edge.Set = .horizontal) -> some View {
        modifier(EditorFieldChrome(focused: focused, editable: editable, held: held, bad: bad, hang: hang))
    }
}

/// A freshly inserted panel must not steal the keyboard: SwiftUI focuses the first text field of a new hierarchy on macOS, which would
/// swallow single-key shortcuts (Delete, T, J ...). Resign it shortly after insertion unless a new event asked for title focus.
struct ResignFocusOnInsert: NSViewRepresentable {
    let skip: () -> Bool
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        for delay in [0.0, 0.03, 0.09, 0.18] {
            after(delay) { [weak v] in
                guard !skip(), let w = v?.window, w.firstResponder is NSText else { return }
                w.makeFirstResponder(nil)
            }
        }
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

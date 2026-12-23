import SwiftUI
import HorionKit

extension AnyTransition {
    /// Command menu: scale 0.98 -> 1, y -4 -> 0, fade.
    static var palette: AnyTransition { .scale(scale: 0.98, anchor: .top).combined(with: .offset(y: -4)).combined(with: .opacity) }
    /// Sheets: scale 0.98 -> 1, fade.
    static var sheet: AnyTransition { .scale(scale: 0.98).combined(with: .opacity) }
    static var toast: AnyTransition { .offset(y: 10).combined(with: .opacity) }
}

/// Floating surfaces over the whole window: the command menu (top 102, as in design/mockup-v4), the sheets (centred), all over the scrim.
struct OverlayHost: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let isSheet = model.overlay.map(\.isSheet) ?? false
        ZStack(alignment: .top) {
            if let o = model.overlay {
                (o == .calendars ? Color.black.opacity(0.001) : Theme.scrim).ignoresSafeArea().onTapGesture { model.closeOverlay() }.transition(.opacity)
                Group {
                    switch o {
                    case .calendars:
                        // Over the Calendars row, which stays in sight under it.
                        CalendarsPopover().padding(ColumnDim.pad).padding(.bottom, Dim.row + Space.xs)
                            .padding(model.chromeState.narrow ? ChromeDim.gap : 0)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                            .transition(.opacity.combined(with: .offset(y: 4)))
                    case .command: CommandMenu().padding(.top, 102).transition(.palette)
                    case .shortcuts: ShortcutsSheet().frame(maxHeight: .infinity).transition(.sheet)
                    case .settings: SettingsSheet().frame(maxHeight: .infinity).transition(.sheet)
                    case .deleteRecurring(let id): DeleteRecurringDialog(eventID: id).frame(maxHeight: .infinity).transition(.sheet)
                    case .editRecurring(let id): EditRecurringDialog(eventID: id).frame(maxHeight: .infinity).transition(.sheet)
                    case .deleteWithGuests(let id), .inviteGuests(let id): GuestMailDialog(eventID: id).frame(maxHeight: .infinity).transition(.sheet)
                    }
                }
                // VoiceOver stays in what is on top
                .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
            }
        }
        .animation(Motion.base, value: model.overlay)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // while a sheet is open its toast sits above the scrim (the column's own toast would be dimmed under it)
        .overlay(alignment: .bottom) { if isSheet { ToastHost() } }
    }
}

/// Floating surface (menus, dialogs): raised, radius 12, a 0.5 pt edge, the big shadow.
private struct SurfaceStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: Radius.surface).fill(Theme.raised))
            .clipShape(RoundedRectangle(cornerRadius: Radius.surface))
            .overlay(RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Theme.floatEdge, lineWidth: 0.5))
            .popShadow()
            .shade(.raised)
    }
}

extension View {
    func surface() -> some View { modifier(SurfaceStyle()) }
}

// MARK: Undo toast

/// Bottom centre of the grid column.
struct ToastHost: View {
    @Environment(AppModel.self) private var model
    /// The grid column's host steps aside while a sheet shows the toast above its scrim.
    var yieldsToSheet = false
    var body: some View {
        let sheetOpen = model.overlay.map(\.isSheet) ?? false
        ZStack {
            // One pill: a newer message replaces the text in place at once (no cross-fade with the old one); it slides in and out only
            // when it appears or goes.
            if let t = model.toast, !(yieldsToSheet && sheetOpen) { ToastView(toast: t).transition(.toast) }
        }
        .padding(.bottom, 20)
        .animation(Motion.spring, value: model.toast != nil)
    }
}

/// 40 pt high: message, "Undo ⌘Z" when it can be undone, ×.
struct ToastView: View {
    @Environment(AppModel.self) private var model
    let toast: AppModel.ToastState
    @State private var hoverUndo = false
    var body: some View {
        HStack(spacing: Space.s) {
            Text(toast.text).font(.text).foregroundStyle(Theme.fg).lineLimit(1)
            if let c = toast.series { HButton(title: "Change all", kind: .ghost) { model.dismissToast(); model.changeSeries(c) } }
            if toast.undo {
                Button { model.dismissToast(); model.undo() } label: {
                    HStack(spacing: 7) {
                        Text("Undo").font(.textSemibold).foregroundStyle(Theme.fg)
                        Keycaps(keys: ["\u{2318}", "Z"])
                    }
                    .padding(.leading, Space.s).padding(.trailing, 6).frame(height: Dim.button)
                    .background(RoundedRectangle(cornerRadius: Radius.control).fill(hoverUndo ? Theme.hoverPop : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle(scale: 0.97))
                .onHover { hoverUndo = $0 }
                .animation(Motion.fast, value: hoverUndo)
            }
            IconButton(name: "xmark", small: true, color: Theme.fg3) { model.dismissToast() }
        }
        .padding(.leading, Space.l).padding(.trailing, Space.s).frame(height: 40)
        .background(RoundedRectangle(cornerRadius: Radius.surface).fill(Theme.raised))
        .overlay(RoundedRectangle(cornerRadius: Radius.surface).strokeBorder(Theme.floatEdge, lineWidth: 0.5))
        .popShadow()
        .shade(.raised)
        .fixedSize()
    }
}

// MARK: Command menu

/// One field for commands, dates, events and people. 620 pt, 50 pt input row, 32 pt rows with leading icons, footer hints.
struct CommandMenu: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool

    var body: some View {
        let mode = model.chromeState.paletteMode
        let rows = model.paletteRows
        let idx = min(model.chromeState.paletteIndex, max(0, rows.count - 1))
        VStack(spacing: 0) {
            HStack(spacing: Space.m) {
                ChromeIcon(name: .search)
                if let crumb = Self.crumb(mode) {
                    Text(crumb).font(.textMedium).foregroundStyle(Theme.fg)
                        .padding(.horizontal, 8).frame(height: 22)
                        .background(RoundedRectangle(cornerRadius: Radius.small).fill(Theme.chip))
                }
                TextField("", text: Binding(get: { model.chromeState.paletteQuery }, set: { model.setPaletteQuery($0) }),
                          prompt: Text(Self.placeholder(mode)).foregroundStyle(Theme.fg3))
                    .textFieldStyle(.plain).font(.text).foregroundStyle(Theme.fg).tint(Theme.fg)
                    .focused($focused)
                    .onSubmit { model.runPaletteSelection() }
            }
            .padding(.horizontal, 16).frame(height: 50)
            .overlay(alignment: .bottom) { Hairline() }

            if rows.isEmpty {
                PaletteEmpty(mode: mode, query: model.chromeState.paletteQuery)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { i, r in
                                if i == 0 || rows[i - 1].section != r.section {
                                    MicroLabel(text: r.section)
                                        .padding(.horizontal, 10).padding(.top, i == 0 ? 5 : 10).padding(.bottom, 5)
                                }
                                PaletteRowView(row: r, current: i == idx) { model.run(r) }
                                    .onContinuousHover { if case .active = $0, i != idx, KeyRouter.shared.mouseMoved { model.chromeState.paletteIndex = i } }
                                    .id(r.id)
                            }
                        }
                        .padding(Space.xs)
                    }
                    .frame(height: Self.listHeight(rows))
                    .onChange(of: idx) { _, i in if rows.indices.contains(i) { proxy.scrollTo(rows[i].id) } }
                }
            }

            HStack(spacing: 16) {
                if rows.indices.contains(idx) { Hint(keys: ["\u{21A9}"], text: rows[idx].verb) }
                Hint(keys: ["\u{2191}", "\u{2193}"], text: "Move")
                if mode != .all { Hint(keys: ["\u{232B}"], text: "Back") }
                Spacer(minLength: 0)
                Hint(keys: ["esc"], text: "Close")
            }
            .padding(.horizontal, 16).frame(height: 36)
            .overlay(alignment: .top) { Hairline() }
        }
        .frame(width: 620)
        .surface()
        .onAppear { focus() }
        .onChange(of: mode) { _, _ in focus() }
        .onChange(of: model.chromeState.keyWaitTick) { _, _ in
            // not while it fades out: then the wait is for the title or the search
            guard model.overlay == .command else { return }
            focused = false
            after(0) { if model.overlay == .command { focus() } }
        }
        .onChange(of: model.blurTick) { _, _ in focused = false }
    }

    /// Focus the field with the caret after the text (macOS selects it all on focus).
    private func focus() {
        focused = true
        for d in [0.0, 0.05] {
            after(d) { for w in NSApp.windows { (w.firstResponder as? NSTextView)?.moveToEndOfDocument(nil) } }
        }
    }

    static func crumb(_ m: ChromeState.PaletteMode) -> String? {
        switch m { case .all: nil; case .goTo: "Go to date"; case .search: "Events"; case .meet: "Meet with" }
    }

    static func placeholder(_ m: ChromeState.PaletteMode) -> String {
        switch m {
        case .all: "Search, go to a date, or run a command"
        case .goTo: "oct 12, next friday, w42, 2026-12-24"
        case .search: "Search events"
        case .meet: "Overlay someone\u{2019}s calendar"
        }
    }

    /// Rows are 32 pt, section labels 13 pt of text with their padding; the list stops growing at 392.
    static func listHeight(_ rows: [PaletteRow]) -> CGFloat {
        var h: CGFloat = 2 * Space.xs
        for (i, r) in rows.enumerated() {
            if i == 0 || rows[i - 1].section != r.section { h += (i == 0 ? 5 : 10) + 13 + 5 }
            h += PaletteRowView.height
        }
        return min(392, h)
    }
}

struct Hint: View {
    let keys: [String]
    let text: String
    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 3) { ForEach(keys, id: \.self) { Keycap(text: $0) } }
            Text(text).font(.small).foregroundStyle(Theme.fg3)
        }
    }
}

struct PaletteRowView: View {
    /// `.ds .cmd .it`: 32 pt.
    static let height: CGFloat = 32
    let row: PaletteRow
    let current: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.m) {
                ChromeIcon(name: row.icon, color: row.colorHex.map { Theme.calendarMark($0) } ?? Theme.fg3).frame(width: 16)
                Text(row.title + (row.more ? "\u{2026}" : "")).font(.text).foregroundStyle(row.past ? Theme.fg2 : Theme.fg)
                    .lineLimit(1).truncationMode(.tail)
                if let sub = row.sub { Text(sub).font(.smallTab).foregroundStyle(Theme.fg3).lineLimit(1).fixedSize() }
                if row.shown { Text("shown").font(.small).foregroundStyle(Theme.fg3) }
                Spacer(minLength: 0)
                if !row.keys.isEmpty { Keycaps(keys: row.keys) }
            }
            .padding(.horizontal, Space.m).frame(height: PaletteRowView.height)
            .background(RoundedRectangle(cornerRadius: Radius.inner).fill(current ? Theme.hoverPop : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct PaletteEmpty: View {
    let mode: ChromeState.PaletteMode
    let query: String
    var body: some View {
        let q = !query.trimmingCharacters(in: .whitespaces).isEmpty
        let (title, line): (String, String) = switch mode {
        case .goTo: ("No date in that", "Try \u{201C}12 oct\u{201D}, \u{201C}next friday\u{201D}, \u{201C}w42\u{201D} or \u{201C}2026-12-24\u{201D}.")
        case .search: q ? ("No events match", "Search looks at titles and places in the calendars that are shown.") : ("Search events", "Type part of a title or a place.")
        case .meet: ("Nobody by that name", "Only people from your accounts can be overlaid.")
        case .all: ("Nothing matches", "Try a command, an event title, or a date like \u{201C}12 oct\u{201D}.")
        }
        VStack(spacing: 5) {
            Text(title).font(.textSemibold).foregroundStyle(Theme.fg)
            Text(line).font(.text).foregroundStyle(Theme.fg3).multilineTextAlignment(.center).frame(maxWidth: 340)
        }
        .padding(.horizontal, 20).padding(.top, 30).padding(.bottom, 34)
        .frame(maxWidth: .infinity)
    }
}

// MARK: Sheets

/// Centred sheet: 15 / 600 title, a small close button, content below.
struct SheetFrame<Content: View>: View {
    @Environment(AppModel.self) private var model
    let title: String
    let width: CGFloat
    var closable = true
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title).font(.title15).tracking(TypeTrack.title).foregroundStyle(Theme.fg).lineLimit(1)
                Spacer()
                // the glyph, not its hover square, ends where the content ends
                if closable { IconButton(name: "xmark", help: "Close  esc") { model.closeOverlay() }.padding(.trailing, -Space.s) }
            }
            .frame(height: Dim.iconButton)
            content
        }
        .padding(.horizontal, Space.xl).padding(.top, Space.l).padding(.bottom, Space.xl)
        .frame(width: width)
        .surface()
    }
}

/// Section label of a sheet.
struct SheetLabel: View {
    let text: String
    var body: some View { MicroLabel(text: text) }
}

struct ShortcutsSheet: View {
    @Environment(AppModel.self) private var model
    /// Meet with is listed only where it exists.
    static func groups(meetWith: Bool) -> [(String, [(String, String)])] {
        all.map { g in (g.0, g.1.filter { meetWith || $0.1 != "Meet with" }) }
    }
    /// One string per row: alternatives separated by two spaces, each a whole shortcut (one cap).
    static let all: [(String, [(String, String)])] = [
        ("Move around", [("T", "Today"), ("J", "Next day, week or month"), ("K", "Previous day, week or month"), ("D  W  M", "Day, week, month"), ("2  9", "2 to 9 days"),
                         (".", "Go to date"), ("\u{2318}B  `", "Show or hide the column")]),
        ("Events", [("C", "New event"), ("\u{21E5}  \u{21E7}\u{21E5}", "Select next, previous event"),
                    ("\u{2191}  \u{2193}  \u{2190}  \u{2192}", "Move the cursor"), ("\u{21E7}\u{2191}  \u{21E7}\u{2193}", "Longer, shorter cursor"),
                    ("\u{21A9}", "New event, edit title"), ("\u{2318}\u{21A9}", "Save, send to guests"), ("\u{2325}\u{2191}  \u{2325}\u{2193}", "Move by 15 minutes"),
                    ("\u{2325}\u{2190}  \u{2325}\u{2192}", "Move by a day"), ("\u{2318}D", "Duplicate"), ("\u{2318}C  \u{2318}X  \u{2318}V", "Copy, cut, paste"), ("\u{232B}", "Delete"), ("\u{2318}Z", "Undo")]),
        ("Find", [("\u{2318}K", "Command menu"), ("/  \u{2318}F", "Search events"), ("\u{2318}J", "Join the call"), ("F", "Meet with"), ("\u{2318},", "Settings"), ("\u{2318}R", "Refresh"), ("?", "This sheet"),
                  ("esc", "Close what is open")]),
    ]
    var body: some View {
        SheetFrame(title: "Keyboard shortcuts", width: 820) {
            HStack(alignment: .top, spacing: 32) {
                ForEach(Self.groups(meetWith: model.store.canOverlayTeammates), id: \.0) { g in
                    VStack(alignment: .leading, spacing: 0) {
                        SheetLabel(text: g.0).padding(.bottom, 6)
                        ForEach(g.1, id: \.1) { k, t in
                            // `.sh__r`: the label takes the room, the caps (8 pt gap plus kbd's 3) keep their size
                            HStack(spacing: 12) {
                                Text(t).font(.text).foregroundStyle(Theme.fg).lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading).layoutPriority(1)
                                HStack(spacing: 11) {
                                    ForEach(Array(k.components(separatedBy: "  ").enumerated()), id: \.offset) { Keycap(text: $0.element) }
                                }
                                .fixedSize()
                            }
                            .frame(height: Dim.row)
                            }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.top, Space.m)
            Text("Single keys work while you are not typing in a field.").font(.small).foregroundStyle(Theme.fg3).padding(.top, 12)
        }
    }
}

struct DeleteRecurringDialog: View {
    @Environment(AppModel.self) private var model
    let eventID: String
    var body: some View {
        let event = model.event(id: eventID)
        let guests = event.map { model.deleteNeedsGuestDialog($0) } ?? false
        let following = model.spanChoices(eventID).contains(.future)
        SheetFrame(title: "Delete recurring event \u{201C}\(Self.name(event))\u{201D}", width: following ? 480 : 400, closable: false) {
            Text("This event repeats. Which events should be deleted?").font(.text).foregroundStyle(Theme.fg2).padding(.top, 12)
            if guests {
                PanelSwitch(label: "Send the guests a cancellation email", isOn: model.deleteNotify) { model.deleteNotify.toggle() }.padding(.top, Space.m)
            }
            SpanButtons(eventID: eventID, kind: .danger, choose: model.chooseDelete).padding(.top, 16)
        }
    }

    static func name(_ e: CalendarEvent?) -> String { e.map { $0.title.isEmpty ? "(No title)" : $0.title } ?? "" }
}

/// Moving or resizing a repeating event (grid, keys, the editor's time) or sending a held change to one: which occurrences change.
/// Works like the delete dialog; Cancel (or Esc) puts the event back where it was.
struct EditRecurringDialog: View {
    @Environment(AppModel.self) private var model
    let eventID: String
    var body: some View {
        let edit = model.edits.recurringEdit
        let following = model.spanChoices(eventID).contains(.future)
        SheetFrame(title: "Edit recurring event \u{201C}\(DeleteRecurringDialog.name(edit?.edited ?? model.event(id: eventID)))\u{201D}", width: following ? 480 : 400, closable: false) {
            Text(edit?.rule == true ? "This event repeats. Use the new rule for which events?" : "This event repeats. Which events should change?")
                .font(.text).foregroundStyle(Theme.fg2).padding(.top, 12)
            if let edit, edit.rule {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("Repeat").font(.text).foregroundStyle(Theme.fg3)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.repeatText(edit.edited) ?? "Does not repeat").font(.text).foregroundStyle(Theme.fg)
                        Text(PanelText.editorRepeats(edit.base, model.fmt) ?? "Does not repeat").font(.text).strikethrough().foregroundStyle(Theme.fg3)
                    }
                }
                .padding(.top, 12)
            } else if let edit, Self.when(model, edit, edit.base) != Self.when(model, edit, edit.edited) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("Time").font(.text).foregroundStyle(Theme.fg3)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Self.when(model, edit, edit.edited)).font(.text).monospacedDigit().foregroundStyle(Theme.fg)
                        Text(Self.when(model, edit, edit.base)).font(.text).monospacedDigit().strikethrough().foregroundStyle(Theme.fg3)
                    }
                }
                .padding(.top, 12)
            }
            SpanButtons(eventID: eventID, choose: model.chooseEdit).padding(.top, 16)
        }
    }

    /// "21:00–21:45", with the day ("Thu Oct 1 21:00–21:45") when the change moves it to another one.
    static func when(_ m: AppModel, _ edit: RecurringEdit, _ e: CalendarEvent) -> String {
        let times = e.isAllDay ? "All day" : m.fmt.timeRange(e.start, e.end)
        return m.math.isSameDay(edit.base.start, edit.edited.start) ? times : "\(m.fmt.inspectorDate(e.start)) \(times)"
    }
}

/// The recurring dialogs' buttons. The focused one is filled (arrows, A/D, Tab move it; Return picks it).
private struct SpanButtons: View {
    @Environment(AppModel.self) private var model
    let eventID: String
    var kind = ButtonKind.primary
    let choose: (String, SpanChoice) -> Void
    var body: some View {
        HStack(spacing: 8) {
            Spacer()
            ForEach(model.spanChoices(eventID), id: \.title) { c in
                let on = c == model.spanChoice
                HButton(title: c.title, kind: !on ? .secondary : c == .cancel ? .primary : kind) { choose(eventID, c) }
            }
        }
    }
}

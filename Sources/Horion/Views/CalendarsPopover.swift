import SwiftUI
import HorionKit

/// The column's last row: the colours of the calendars on show, "Calendars", and how many are hidden. Opens `CalendarsPopover`.
struct CalendarsRow: View {
    @Environment(AppModel.self) private var model
    @State private var hover = false

    var body: some View {
        // the store is not observed: calendars that arrive or go show through this
        let _ = model.storeVersion
        let all = model.store.allCalendars
        let shown = all.filter { !model.hiddenCalendars.contains($0.id) }
        let colors = shown.map(\.colorHex).reduce(into: [String]()) { if !$0.contains($1) && $0.count < 4 { $0.append($1) } }
        let open = model.overlay == .calendars
        let hot = hover || open
        Button { model.openCalendars() } label: {
            HStack(spacing: Space.s) {
                HStack(spacing: -3) {
                    ForEach(colors, id: \.self) { hex in
                        Circle().fill(Theme.calendarMark(hex)).frame(width: 10, height: 10)
                            .padding(1).background(Circle().fill(hot ? Theme.hoverRail : Theme.rail))
                    }
                }
                Text("Calendars").font(.text).tracking(TypeTrack.text).foregroundStyle(Theme.fg)
                Spacer(minLength: 0)
                if let note = model.syncNote {
                    if note == .behind { SFIcon(name: "exclamationmark.triangle", size: 10.5, color: Theme.fg2) }
                    Text(note.text).font(.small).foregroundStyle(Theme.fg2)
                } else if shown.count < all.count { Text("\(all.count - shown.count) hidden").font(.smallTab).foregroundStyle(Theme.fg3)
                }
                ChromeIcon(name: .down, size: 12, color: Theme.fg3).rotationEffect(.degrees(180))
            }
            .padding(.horizontal, Space.s).frame(height: Dim.row)
            .background(RoundedRectangle(cornerRadius: Radius.row).fill(hot ? Theme.hoverRail : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(Motion.fast, value: hot)
        .help("Show and hide calendars")
    }
}

/// Every calendar under its account with a tick for "on the calendar", and Settings at the end. It opens over the row it came
/// from; a click outside or Esc closes it. ↑ ↓ and Return work too (`AppModel.calendarsKey`).
struct CalendarsPopover: View {
    @Environment(AppModel.self) private var model
    static let padding: CGFloat = 4

    var body: some View {
        let _ = model.storeVersion
        let row = model.chromeState.calendarsRow
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(model.store.accounts) { a in
                            Text(a.name).font(.textMedium).tracking(TypeTrack.text).foregroundStyle(Theme.fg3).lineLimit(1).truncationMode(.middle)
                                .padding(.horizontal, Space.s).frame(height: Dim.row)
                                .padding(.top, a.id == model.store.accounts.first?.id ? 0 : Space.xs)
                            if let g = model.accountsBehind.first(where: { $0.accountID == a.id }) { AccountBehindRow(account: g) }
                            ForEach(a.calendars) { c in
                                CalendarCheckRow(cal: c, current: row == .calendar(c.id)) { model.toggleCalendar(c.id) }.id(c.id)
                            }
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: Self.listHeight(model.store.accounts, notes: model.accountsBehind.count))
                .onChange(of: row) { _, r in if case .calendar(let id)? = r { proxy.scrollTo(id) } }
            }
            if !model.store.accounts.isEmpty { Hairline().padding(.vertical, Self.padding) }
            PopoverRow(current: row == .settings, action: { model.overlay = .settings }) {
                Text("Settings").foregroundStyle(Theme.fg)
                Spacer(minLength: 0)
                Keycaps(keys: ["\u{2318}", ","])
            }
        }
        .padding(Self.padding)
        .frame(width: MiniMonth.width)
        .surface()
    }

    /// The list's own height; a long one scrolls.
    static func listHeight(_ accounts: [CalendarAccount], notes: Int = 0) -> CGFloat {
        min(420, accounts.isEmpty ? 0 : CGFloat(notes) * AccountBehindRow.height + accounts.reduce(-Space.xs) { $0 + Dim.row * CGFloat($1.calendars.count + 1) + Space.xs })
    }
}

/// Why an account is not up to date, and the way out, under its name.
private struct AccountBehindRow: View {
    @Environment(AppModel.self) private var model
    static let height: CGFloat = 40
    let account: GoogleAccountInfo

    var body: some View {
        HStack(spacing: Space.s) {
            Text(account.statusLine).font(.small).foregroundStyle(Theme.fg2).lineLimit(2).help(account.statusLine)
            Spacer(minLength: 0)
            if account.needsReconnect {
                HButton(title: "Connect") { model.services.google.reconnect(account.email) }
            } else {
                HButton(title: "Try again") { model.store.refresh() }
            }
        }
        .padding(.horizontal, Space.s).frame(height: Self.height)
    }
}

/// One calendar: a round tick in its colour (a ring when it is hidden) and its name. The whole row switches it.
private struct CalendarCheckRow: View {
    @Environment(AppModel.self) private var model
    let cal: CalendarInfo
    let current: Bool
    let action: () -> Void

    var body: some View {
        let on = !model.hiddenCalendars.contains(cal.id)
        let color = Theme.calendarMark(cal.colorHex)
        PopoverRow(current: current, action: action) {
            ZStack {
                Circle().fill(on ? color : .clear)
                Circle().strokeBorder(color, lineWidth: 1.5)
                if on { SFIcon(name: "checkmark", size: 8, color: Theme.pop, weight: .bold) }
            }
            .frame(width: 14, height: 14)
            Text(cal.title).foregroundStyle(on ? Theme.fg : Theme.fg3).lineLimit(1)
            Spacer(minLength: 0)
            if !cal.isWritable { SFIcon(name: "lock", size: 10, color: Theme.fg3).help("Read-only") }
        }
        .accessibilityLabel(cal.title).accessibilityAddTraits(on ? .isSelected : [])
        .help("\(on ? "Hide" : "Show") \(cal.title)")
    }
}

private struct PopoverRow<C: View>: View {
    let current: Bool
    let action: () -> Void
    @ViewBuilder let content: C
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.s) { content }
                .font(.text).tracking(TypeTrack.text)
                .padding(.horizontal, Space.s).frame(height: Dim.row)
                .background(RoundedRectangle(cornerRadius: Radius.surface - CalendarsPopover.padding).fill(hover || current ? Theme.hoverPop : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

// MARK: Model

/// What the Calendars row says about the sync. Quiet while everything works.
enum SyncNote {
    case syncing, behind
    var text: String { self == .syncing ? "Syncing\u{2026}" : "Not up to date" }
}

extension AppModel {
    /// The accounts whose events may be old: the last sync failed, or Google wants a new sign-in.
    var accountsBehind: [GoogleAccountInfo] { services.google.accounts.filter { $0.error != nil || $0.needsReconnect } }

    /// "Syncing…" only until an account's calendars came for the first time; the sync each minute says nothing.
    var syncNote: SyncNote? {
        if !accountsBehind.isEmpty { return .behind }
        return services.google.accounts.contains { $0.lastSync == nil && $0.calendarCount == 0 } ? .syncing : nil
    }
}

/// The keyboard's row in the calendars popover.
enum CalendarsPopoverRow: Equatable { case calendar(String), settings }

extension AppModel {
    func openCalendars() {
        chromeState.calendarsRow = nil
        overlay = overlay == .calendars ? nil : .calendars
    }

    /// ↑ ↓ move through the calendars and Settings, Return or Space takes the row. False: not a key of the popover.
    func calendarsKey(_ k: KeyInput) -> Bool {
        let rows = store.accounts.flatMap(\.calendars).map { CalendarsPopoverRow.calendar($0.id) } + [.settings]
        let at = chromeState.calendarsRow.flatMap { rows.firstIndex(of: $0) }
        switch k.keyCode {
        case ShortcutResolver.keyDown: chromeState.calendarsRow = rows[at.map { ($0 + 1) % rows.count } ?? 0]
        case ShortcutResolver.keyUp: chromeState.calendarsRow = rows[at.map { ($0 + rows.count - 1) % rows.count } ?? rows.count - 1]
        case ShortcutResolver.keyReturn, ShortcutResolver.keyEnter, 49:
            switch chromeState.calendarsRow {
            case .calendar(let id)?: toggleCalendar(id)
            case .settings?: overlay = .settings
            case nil: break
            }
        default: return false
        }
        return true
    }
}

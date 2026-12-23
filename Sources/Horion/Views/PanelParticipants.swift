import SwiftUI
import AppKit
import HorionKit

/// Guests: how many and what they answered, then one line per person with the reply at the end. More than six show as five and
/// "7 more". A guest removed in an unsent change stays, struck through, and can be put back.
struct PanelParticipants: View {
    @Environment(AppModel.self) private var model
    let e: CalendarEvent
    let canEdit: Bool
    var focus: FocusState<PanelFocus?>.Binding

    var body: some View {
        let base = model.edits.unsent[e.id]?.base
        let there = { (a: Attendee, list: [Attendee]) in list.contains { $0.email == a.email && $0.name == a.name } }
        let gone = model.removedGuests(e)
        let shown = model.shownGuests(e)
        let removable = model.canEditGuests(e)
        VStack(alignment: .leading, spacing: 0) {
            if EditorRows.hasGuests(e) || !gone.isEmpty {
                HStack(spacing: 8) {
                    Text(EditorRows.participantCount(e.attendees.count)).font(.textMedium).foregroundStyle(Theme.fg).fixedSize()
                    Text(EditorRows.replySummary(e.attendees)).font(.small).foregroundStyle(Theme.fg2).lineLimit(1)
                    Spacer(minLength: 0)
                    if canEdit {
                        PanelIconButton(icon: .plus, size: Dim.iconButtonSmall, glyph: Dim.iconGlyphSmall) { model.addRow(.participants) }
                            .help("Add guests").accessibilityLabel("Add guests")
                            .panelStop(.add(.participants), radius: Radius.small, inset: 0)
                            .padding(.trailing, PanelMetrics.smallIconBleed)
                    }
                }
                .frame(height: 20).padding(.bottom, 4)
                ForEach(Array(shown.enumerated()), id: \.offset) { i, a in
                    GuestRow(a: a, added: base.map { !there(a, $0.attendees) } ?? false,
                             action: removable && !a.isMe && !a.isOrganizer ? { model.removeSelectedGuest(email: a.email, name: a.name) } : nil)
                        .panelStop(.person(i), radius: Radius.row, inset: 0)
                }
                ForEach(Array(gone.enumerated()), id: \.offset) { i, a in
                    GuestRow(a: a, gone: true) { model.restoreGuest(a) }.panelStop(.restore(i), radius: Radius.row, inset: 0)
                }
                if shown.count < e.attendees.count {
                    Button { model.activatePanelStop(.moreGuests); model.panelMenus.stop = nil } label: {
                        Text("\(e.attendees.count - shown.count) more").foregroundStyle(Theme.fg2).frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
                            .contentShape(Rectangle()).editorField(focused: false, editable: true)
                    }
                    .buttonStyle(.plain).panelStop(.moreGuests).padding(.vertical, 4)
                }
            }
            if model.panelMenus.opened == .participants { if removable { addField } else if canEdit { NoGuestsCard() } }
        }
    }

    /// Typing filters the people the store knows; Return adds the highlighted one, or the typed address, and the field stays for the next.
    private var addField: some View {
        let focused = focus.wrappedValue == .guest
        return TextField("", text: Binding(get: { model.panelMenus.guestQuery }, set: { model.guestQueryChanged($0) }), prompt: nil)
            .textFieldStyle(.plain).font(.text).foregroundStyle(Theme.fg)
            .accessibilityLabel("Add a guest")
            .panelPlaceholder("Name or email", when: model.panelMenus.guestQuery.isEmpty)
            .focused(focus, equals: .guest)
            .onSubmit {
                let q = model.panelMenus.guestQuery.trimmingCharacters(in: .whitespaces)
                if q.isEmpty && model.highlightedGuest == nil { model.movePanelStop(1); return }
                if let t = model.highlightedGuest ?? model.guestSuggestions(q).first { model.addGuest(t) }
                else if model.inviteTyped(q) { model.panelMenus.guestQuery = ""; model.closePanelMenu() }
                after(0.02) { focus.wrappedValue = .guest }
            }
            .frame(minHeight: 20)
            .editorField(focused: focused, editable: true)
            .panelStop(.guest)
            .panelMenuAnchor(.guests)
            .padding(.top, EditorRows.hasGuests(e) ? 4 : 0)
            .onChange(of: focused) { _, f in if f { model.panelMenus.open = .guests; model.panelMenus.highlight = nil } }
    }
}

/// A guest: the name, and at the end the reply. Under the pointer: copy the address, and remove (or put back). Who organises, who I am
/// and the address are in the tooltip.
struct GuestRow: View {
    @Environment(AppModel.self) private var model
    let a: Attendee
    var gone = false
    var added = false
    /// Remove, or put back when `gone`.
    var action: (() -> Void)?
    @State private var hover = false
    private var actionName: String { gone ? "Keep this guest" : "Remove" }

    var body: some View {
        // the name from Contacts or Google when the event has none (display only: the stored guest keeps its bare address)
        let shown = model.displayed(a)
        HStack(spacing: 2) {
            Text(shown.label).foregroundStyle(gone ? Theme.fg3 : Theme.fg).strikethrough(gone).lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            if gone || added { UnsentDot(removed: gone) }
            if hover {
                if !gone && !a.email.isEmpty { small(.copy, "Copy address") { model.copyGuestAddress(a) } }
                if let action { small(gone ? .history : .x, actionName, action) }
            }
            if !gone { ReplyMark(status: a.isOrganizer ? .confirmed : a.status) }
        }
        .frame(height: 24)
        .padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: Radius.row).fill(hover ? Theme.hoverRail : Color.clear))
        .padding(.horizontal, -8)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .accessibilityElement(children: .ignore).accessibilityAddTraits(.isStaticText)
        .accessibilityLabel([shown.label, gone ? "removed" : PanelText.replyName(a.isOrganizer ? .confirmed : a.status), EditorRows.role(a)].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityActions {
            if !gone && !a.email.isEmpty { Button("Copy address") { model.copyGuestAddress(a) } }
            if let action { Button(actionName, action: action) }
        }
        .help([shown.name == nil ? "" : a.email, EditorRows.role(a)].filter { !$0.isEmpty }.joined(separator: "\n"))
    }

    private func small(_ icon: PanelIcon.Name, _ help: String, _ action: @escaping () -> Void) -> some View {
        PanelIconButton(icon: icon, size: Dim.iconButtonSmall, glyph: Dim.iconGlyphSmall, action: action).help(help).accessibilityLabel(help)
    }
}

/// The 14 pt reply mark: going (check), maybe (question), declined (cross), no reply (clock).
struct ReplyMark: View {
    let status: ResponseStatus?
    var body: some View {
        Group {
            switch status {
            case .confirmed?: PanelIcon(name: .check, size: 13, color: Theme.replyYes)
            case .tentative?: PanelIcon(name: .help, size: 13, color: Theme.replyMaybe)
            case .declined?: PanelIcon(name: .x, size: 12, color: Theme.replyNo)
            case .needsAction?: PanelIcon(name: .clock, size: 13, color: Theme.fg3)
            case nil: Color.clear
            }
        }
        .frame(width: 14, height: 14)
        .help(status.map { PanelText.replyName($0) } ?? "")
    }
}

/// The calendar is a macOS Calendar one (EventKit): Apple's API reads guests but cannot add them. A card takes the field's place
/// (mockup-v22 `guestOff: card`): what fails, why, and Settings → Calendars, where a Google account (or the demo one) connects.
struct NoGuestsCard: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("This calendar can\u{2019}t invite guests").font(.textMedium).foregroundStyle(Theme.fg)
            Text("Horion invites people from Google calendars. Move the event to one, or connect a Google account.")
                .font(.small).foregroundStyle(Theme.fg3).fixedSize(horizontal: false, vertical: true)
            Button { model.openAccountsForGuests() } label: {
                Text("Open Settings").font(.smallMedium).foregroundStyle(Theme.fg)
                    .padding(.horizontal, 8).frame(height: 24)
                    .background(RoundedRectangle(cornerRadius: Radius.small).fill(Theme.chip))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .panelStop(.guestsCard, radius: Radius.small, inset: -2)
            .padding(.top, 4)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.control).fill(Theme.raised)
            .overlay(RoundedRectangle(cornerRadius: Radius.control).strokeBorder(Theme.raisedEdge, lineWidth: 0.5)))
        .padding(.horizontal, -8)
    }
}

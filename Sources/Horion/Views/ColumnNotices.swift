import SwiftUI
import HorionKit

/// What waits for an answer, on top of the right column's agenda: a Google account that must connect again or gave nothing yet, and invitations
/// without a reply. Draws nothing when there is nothing.
struct ColumnNotices: View {
    @Environment(AppModel.self) private var model
    @State private var showsAll = false
    private static let few = 2

    var body: some View {
        let out = model.services.google.accounts.filter(\.needsReconnect)
        let empty = model.services.google.accounts.filter (\.gotNothing)
        let invites = model.openInvitations
        let shown = showsAll ? invites : Array(invites.prefix(Self.few))
        if !out.isEmpty || !empty.isEmpty || !invites.isEmpty {
            VStack(alignment: .leading, spacing: Space.s) {
                ForEach(out, id: \.email) { SignedOutCard(account: $0) }
                ForEach(empty, id: \.email) { NothingYetCard(account: $0) }
                if !invites.isEmpty {
                    ColumnLabel(text: invites.count == 1 ? "Invitation" : "Invitations", note: invites.count == 1 ? nil : "\(invites.count)")
                        .padding(.horizontal, -ColumnDim.pad).padding(.bottom, -Space.s)     // on its cards, as the agenda's labels are
                    ForEach(shown) { InvitationCard(event: $0) }
                    if invites.count > Self.few {
                        HButton(title: showsAll ? "Show fewer" : "+\(invites.count - Self.few) more", kind: .ghost, fullWidth: true) { showsAll.toggle() }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, ColumnDim.pad)
            .animation(Motion.base, value: invites.map(\.id))
        }
    }
}

private struct NoticeCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) { content }
            .padding(Space.m).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Radius.control).fill(Theme.raised))
            .overlay(RoundedRectangle(cornerRadius: Radius.control).strokeBorder(Theme.raisedEdge, lineWidth: 0.5))
            .shade(.raised)
    }
}

/// Title and time (a click opens the event), then Yes, Maybe, No. A series is answered as a whole.
private struct InvitationCard: View {
    @Environment(AppModel.self) private var model
    let event: CalendarEvent

    var body: some View {
        NoticeCard {
            Button { model.panelOpen(event) } label: {
                HStack(alignment: .top, spacing: Space.s) {
                    Circle().fill(Theme.calendarMark(model.hexColor(of: event))).frame(width: Dim.dot, height: Dim.dot).padding(.top, 5)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(event.title.isEmpty ? "(No title)" : event.title).font(.textMedium).foregroundStyle(Theme.fg).lineLimit(2)
                        Text(model.invitationTime(event)).font(.smallTab).foregroundStyle(Theme.fg2).lineLimit(1)
                        if let from = event.organizer { Text("From \(model.displayed(from).label)").font(.small).foregroundStyle(Theme.fg2).lineLimit(1) }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            InvitationAnswers(event: event)
        }
    }
}

/// Yes, Maybe, No: in the column and on the notification of a new invitation.
struct InvitationAnswers: View {
    @Environment(AppModel.self) private var model
    let event: CalendarEvent
    var body: some View {
        HStack(spacing: Space.xs) {
            ForEach([(ResponseStatus.confirmed, "Yes"), (.tentative, "Maybe"), (.declined, "No")], id: \.1) { s, title in
                HButton(title: title, fullWidth: true) {
                    // the first click of a double-click answers and the next card moves up: the second one is not for that card
                    if let c = NSApp.currentEvent, c.type == .leftMouseUp, c.clickCount > 1 { return }
                    model.answerInvitation(event, s)
                }
                    .accessibilityLabel("\(title), \(event.title)")
            }
        }
    }
}

/// The first sync did not work: an empty calendar alone would look as if there were no events.
private struct NothingYetCard: View {
    @Environment(AppModel.self) private var model
    let account: GoogleAccountInfo
    @State private var trying = false
    var body: some View {
        let g = model.services.google
        NoticeCard {
            VStack(alignment: .leading, spacing: 2) {
                Text("Your calendars are not here yet").font(.textMedium).foregroundStyle(Theme.fg)
                Text(account.email).font(.small).foregroundStyle(Theme.fg2).lineLimit(1).truncationMode(.middle)
                Text(account.statusLine).font(.small).foregroundStyle(Theme.fg2).fixedSize(horizontal: false, vertical: true)
            }
            // blocked: trying again changes nothing
            if account.isBlocked {
                HButton(title: g.connecting ? "Open the page again" : "Use another account", fullWidth: true) { g.connect() }
                if !model.usesMacCalendars { HButton(title: "Use the calendars of this Mac", kind: .ghost, fullWidth: true) { model.setMacCalendars(true) } }
            } else {
                HButton(title: trying ? "Trying\u{2026}" : "Try again", fullWidth: true, disabled: trying) {
                    trying = true
                    model.store.refresh()
                    Task {
                        repeat { try? await Task.sleep(for: .milliseconds(400)) } while g.stores.contains { $0.email == account.email && $0.isSyncing }
                        trying = false
                    }
                }
            }
        }
    }
}

/// Google refused the saved sign-in: the calendars stand still until the account connects again.
private struct SignedOutCard: View {
    @Environment(AppModel.self) private var model
    let account: GoogleAccountInfo
    var body: some View {
        let g = model.services.google
        NoticeCard {
            VStack(alignment: .leading, spacing: 2) {
                Text("Connect Google again").font(.textMedium).foregroundStyle(Theme.fg)
                Text("\(account.email) does not sync until then.").font(.small).foregroundStyle(Theme.fg2).fixedSize(horizontal: false, vertical: true)
            }
            if g.connecting {
                HStack(spacing: Space.xs) {
                    if g.finishing { Text(g.connectingLine).font(.small).foregroundStyle(Theme.fg2).frame(maxWidth: .infinity, alignment: .leading) }
                    else { HButton(title: "Open the page again", fullWidth: true) { g.reconnect(account.email) } }
                    HButton(title: "Cancel", kind: .ghost) { g.cancelConnect() }
                }
            } else {
                HButton(title: "Connect again", kind: .primary, fullWidth: true) { g.reconnect(account.email) }
            }
        }
    }
}

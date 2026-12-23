import SwiftUI
import HorionKit

/// The question before guests hear of something (`PanelGuestMail`): a new event left with a click, or an event that is deleted.
/// The focused button is filled; the arrows and Tab move it, Return picks it.
struct GuestMailDialog: View {
    @Environment(AppModel.self) private var model
    let eventID: String

    var body: some View {
        if let e = model.event(id: eventID) {
            let deletes = model.overlay == .deleteWithGuests(eventID)
            let name = e.title.trimmingCharacters(in: .whitespaces).isEmpty ? (deletes ? "(No title)" : "New event") : e.title
            SheetFrame(title: deletes ? "Delete \u{201C}\(name)\u{201D}?" : "Invite guests to \u{201C}\(name)\u{201D}?", width: 440, closable: false, bottom: 20) {
                Text(deletes ? "\(EditorRows.names(model.displayed(e.attendees))) can get a cancellation email."
                     : "\(EditorRows.names(model.displayed(e.attendees))) can get an invitation by email.")
                    .font(.text).foregroundStyle(Theme.fg2).lineSpacing(4).fixedSize(horizontal: false, vertical: true).padding(.top, 12)
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    ForEach(GuestChoice.allCases, id: \.self) { c in
                        HButton(title: Self.title(c, deletes: deletes), kind: c != model.panelState.guestChoice ? .secondary : deletes && c != .back ? .danger : .primary) {
                            model.chooseGuests(c)
                        }
                    }
                }
                .padding(.top, 16)
            }
        }
    }

    static func title(_ c: GuestChoice, deletes: Bool) -> String {
        switch c {
        case .back: deletes ? "Cancel" : "Keep editing"
        case .quiet: deletes ? "Delete without email" : "Save without sending"
        case .send: deletes ? "Delete and send email" : "Send invite"
        }
    }
}

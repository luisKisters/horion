import SwiftUI
import HorionKit

/// The panel's foot, pinned under the column: Save for a new event; with guests, or with changes to an event with guests that are not
/// sent yet, "Save without sending" and Send. ⌘↩ sends. Discard is Esc or Close for a new event, and in the "…" menu for changes.
struct PanelFoot: View {
    @Environment(AppModel.self) private var model
    let e: CalendarEvent

    static func shows(_ m: AppModel, _ e: CalendarEvent) -> Bool { m.panelFoot(e) != .none }

    var body: some View {
        let isDraft = model.draft?.id == e.id
        let offers = model.titleOffer != nil      // the line under the title has Return and Esc then
        HStack(spacing: 8) {
            if model.panelFoot(e) == .send {
                HButton(title: "Save without sending", kind: .ghost) { model.activatePanelStop(.saveQuiet) }
                    .panelStop(.saveQuiet, radius: Radius.control, inset: 0)
                    .padding(.leading, -Space.m)
                Spacer(minLength: 0)
                HButton(title: isDraft || model.edits.unsent[e.id].map { !EditorRows.hasGuests($0.base) } == true ? "Send invite" : "Send update", kind: .primary, help: "\u{2318}\u{21A9}") { model.activatePanelStop(.save) }
                    .panelStop(.save, radius: Radius.control)
            } else {
                HButton(title: "Discard", kind: .ghost, keys: offers ? [] : ["esc"]) { model.throwAwayDraft() }.padding(.leading, -Space.m)
                Spacer(minLength: 0)
                HButton(title: "Save", kind: .primary, keys: offers ? [] : ["\u{21A9}"]) { model.activatePanelStop(.save) }
                    .panelStop(.save, radius: Radius.control)
            }
        }
        .padding(.horizontal, PanelMetrics.inset).padding(.vertical, 12)
        .shade(.window)
    }
}

import SwiftUI
import HorionKit

/// The location field. Typing suggests places (`MKLocalSearchCompleter`, the demo list in demo mode); the button at its end opens
/// Apple Maps, Google Maps or copies the address.
struct PanelLocationRow: View {
    @Environment(AppModel.self) private var model
    let e: CalendarEvent
    let canEdit: Bool
    var focus: FocusState<PanelFocus?>.Binding

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            TextField("", text: Binding(get: { model.event(id: e.id)?.location ?? e.location }, set: { if model.selectedEventID == e.id { model.setLocationText($0) } }), axis: .vertical)
                .textFieldStyle(.plain).font(.text).foregroundStyle(Theme.fg).lineLimit(1...3).accessibilityLabel("Place")
                .panelPlaceholder(EditorRow.location.placeholder!, when: e.location.isEmpty)
                .focused(focus, equals: .place).disabled(!canEdit)
                .onSubmit { if model.panelMenus.open == .places { model.pickHighlighted(.places) } else { model.movePanelStop(1) } }
                .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
                .editorField(focused: focus.wrappedValue == .place, editable: canEdit)
                .panelStop(.place)
                .panelMenuAnchor(.places)
            if !e.location.isEmpty {
                PanelIconButton(icon: .open, size: Dim.iconButtonSmall, glyph: Dim.iconGlyphSmall) { model.openPanelMenu(.maps) }
                    .help("Open in Maps").accessibilityLabel("Open in Maps")
                    .panelStop(.maps, radius: Radius.small, inset: 0)
                    .panelMenuAnchor(.maps)
                    .padding(.vertical, -1).padding(.trailing, PanelMetrics.smallIconBleed)
            }
        }
    }
}

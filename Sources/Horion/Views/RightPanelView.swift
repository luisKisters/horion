import SwiftUI
import HorionKit

/// The one column. It sits on the window next to the calendar sheet, without a card of its own. The search field on top; under it
/// the open event, the search results while the field has text, or the agenda with the small month and the calendars at its foot.
struct RightPanelView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // While it is dragged the event shows the time it would get; with ⌥ a copy moves and the event stays.
        let held = model.dragPreview?.copies == false ? model.heldEvent : nil
        let e = held?.id == model.selectedEventID ? held : model.selectedEvent
        let searching = model.columnSearching
        let key = e.map { "d:\($0.id)" } ?? (searching ? "search" : "agenda")
        VStack(spacing: 0) {
            HStack(spacing: Space.xs) {
                ColumnSearchField()
                // Over the sheet the column covers the header's button.
                if model.chromeState.narrow {
                    ChromeIconButton(icon: .sideRight, rail: true, help: "Hide the column  \u{2318}B") { model.toggleRightColumn() }
                }
            }
            .padding(.horizontal, ColumnDim.pad).padding(.bottom, ColumnDim.pad)
            // On the header's middle line.
            .padding(.top, model.chromeState.narrow ? ColumnDim.pad : ChromeDim.lightsY - Dim.field / 2)
            if searching && e == nil { ColumnSearchNote() }
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: false) {
                    Group {
                        if let e { PanelDetailView(e: e) } else if searching { ColumnSearchResults() } else { AgendaView() }
                    }
                    .id(key)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 6)), removal: .identity))
                }
                // also when older results come in above it; what ran before it stays in sight
                .onChange(of: [model.highlightedResult?.id, model.columnResults.first?.events.first?.id]) { _, ids in
                    if let id = ids[0] { proxy.scrollTo(id, anchor: model.chromeState.searchMoved == nil ? UnitPoint(x: 0.5, y: 0.3) : nil) }
                }
            }
            // Rows fade out at the foot instead of being cut by the small month.
            .mask {
                VStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: Space.m)
                }
            }
            if let e {
                if PanelFoot.shows(model, e) { PanelFoot(e: e).transition(.opacity) }
            } else if !searching {
                VStack(spacing: Space.xs) {
                    MiniMonth()
                    CalendarsRow()
                }
                .padding(.horizontal, ColumnDim.pad).padding(.top, Space.s).padding(.bottom, ColumnDim.pad)
                .transition(.opacity)
            }
        }
        .animation(Motion.base, value: key)
        .frame(width: PanelMetrics.width)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.window)
        .shade(.window)
    }
}

/// Column metrics: every box (field, card, row) sits 8 pt in, its content 8 pt further.
enum ColumnDim {
    static let pad: CGFloat = 8
    static let content: CGFloat = pad + Space.s
    static let timeColumn: CGFloat = 36
    static let gap: CGFloat = 8
}

/// A section label of the column with an optional note beside it ("Next  in 1 h 50 min").
struct ColumnLabel: View {
    let text: String
    var note: String?
    var body: some View {
        HStack(spacing: Space.s) {
            Text(text).font(.textMedium).tracking(TypeTrack.text).foregroundStyle(Theme.fg2)
            if let note { Text(note).font(.smallTab).tracking(TypeTrack.small).foregroundStyle(Theme.fg3) }
        }
        .lineLimit(1)
        .padding(.horizontal, ColumnDim.content)
        .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
    }
}

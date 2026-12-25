import SwiftUI
import AppKit
import HorionKit

/// The column's search field: magnifier, "Search", the `/` hint. With the keyboard it gets the 2 pt focus ring.
struct ColumnSearchField: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool
    /// The keyboard was asked for (/ or ⌘F): the caret goes behind the text.
    @State private var asked = false

    var body: some View {
        let q = model.chromeState.columnQuery
        HStack(spacing: Space.s) {
            PanelIcon(name: .search)
            TextField("", text: Binding(get: { model.chromeState.columnQuery }, set: { model.setColumnQuery($0) }),
                      prompt: Text("Search").foregroundStyle(Theme.fg3))
                .textFieldStyle(.plain).font(.text).tracking(TypeTrack.text).foregroundStyle(Theme.fg).tint(Theme.fg)
                .focused($focused)
                // Only a search that was asked for (a click, / or ⌘F) takes the keyboard. Not while it still has it: switched off with
                // the keyboard in it, no other field of the window (the command menu's) got it any more.
                .disabled(model.column != .search && !focused)
                .allowsHitTesting(model.column == .search)
            if !q.isEmpty {
                IconButton(icon: .x, name: "Clear  esc", small: true) { model.endSearch() }.padding(.trailing, PanelMetrics.smallIconBleed)
            } else {
                Keycap(text: "/")
            }
        }
        .padding(.horizontal, Space.s).frame(height: Dim.field)
        .card()
        .focusRing(focused)
        .contentShape(Rectangle())
        .onTapGesture { model.focusColumnSearch() }
        .help("Search events  /")
        .onChange(of: model.chromeState.searchFocusTick, initial: true) { _, _ in 
            guard model.chromeState.searchFocused else { return }
            if focused { caretToEnd() } else { asked = true; focused = true }
        }
        // The field did not get it yet: the command menu still held it (`KeyWait`).
        .onChange(of: model.chromeState.keyWaitTick) { _, _ in if model.chromeState.searchFocused, model.overlay == nil { focused = true } }
        .onChange(of: focused) { _, f in
            model.searchFieldFocused(f)
            guard f, asked else { return }      // a click puts the caret where it was
            asked = false
            caretToEnd()
        }
        .onChange(of: model.chromeState.searchFocused) { _, f in if !f { focused = false } }
        .onChange(of: model.blurTick) { _, _ in focused = false }
        .animation(Motion.fast, value: focused)
    }

    private func caretToEnd() {
        for d in [0.0, 0.05] { after(d) { for w in NSApp.windows { (w.firstResponder as? NSTextView)?.moveToEndOfDocument(nil) } } }
    }
}

/// What a search did not find. It stays above the results that only come close.
struct ColumnSearchNote: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let none = "\u{201C}\(model.chromeState.columnQuery.trimmingCharacters(in: .whitespaces))\u{201D}", empty = model.columnResults.isEmpty
        if model.searchIsLoose || empty {
            // a search looks a year back and a year ahead
            Text(!model.searchIsLoose ? "Searching\u{2026}" : empty ? "Nothing for \(none), a year back or ahead" : "Nothing for \(none). Similar:")
                .font(.text).foregroundStyle(Theme.fg3)
                .padding(.horizontal, ColumnDim.content).padding(.vertical, Space.s)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The results grouped by day, in the agenda's rows. They take the agenda's place. ↑↓ move the highlight (`moveResult`), Return opens it.
struct ColumnSearchResults: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let groups = model.columnResults
        let current = model.highlightedResult?.id
        // lazy: only the rows in sight are made, not all 200 at each letter
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(groups) { g in
                ColumnLabel(text: model.columnDay(g.day)).padding(.top, g.id == groups.first?.id ? Space.xs : Space.m)
                ForEach(g.events) { e in
                    AgendaRow(event: e, match: model.chromeState.columnQuery, current: e.id == current) { model.openSearchResult(e) }.id(e.id)
                }
            }
        }
        .padding(.bottom, Space.l)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

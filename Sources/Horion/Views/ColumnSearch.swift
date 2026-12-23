import SwiftUI
import AppKit
import HorionKit

/// The column's search field: magnifier, "Search", the `/` hint. With the keyboard it gets the 2 pt focus ring.
struct ColumnSearchField: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool

    var body: some View {
        let q = model.chromeState.columnQuery
        HStack(spacing: Space.s) {
            ChromeIcon(name: .search, size: Dim.iconGlyphSmall, color: Theme.fg3)
            TextField("", text: Binding(get: { model.chromeState.columnQuery }, set: { model.setColumnQuery($0) }),
                      prompt: Text("Search").foregroundStyle(Theme.fg3))
                .textFieldStyle(.plain).font(.text).tracking(TypeTrack.text).foregroundStyle(Theme.fg).tint(Theme.fg)
                .focused($focused)
                // Only a search that was asked for (a click, / or ⌘F) takes the keyboard. Not while it still has it: switched off with
                // the keyboard in it, no other field of the window (the command menu's) got it any more.
                .disabled(model.column != .search && !focused)
                .allowsHitTesting(model.column == .search)
            if !q.isEmpty {
                Button { model.endSearch() } label: {
                    SFIcon(name: "xmark.circle.fill", size: 11, color: Theme.fg3).frame(width: 16, height: 16).contentShape(Rectangle())
                }
                .buttonStyle(.plain).named("Clear  esc")
            } else {
                Keycap(text: "/")
            }
        }
        .padding(.horizontal, Space.s).frame(height: Dim.field)
        .background(RoundedRectangle(cornerRadius: Radius.control).fill(Theme.raised))
        .overlay(RoundedRectangle(cornerRadius: Radius.control).strokeBorder(Theme.raisedEdge, lineWidth: 0.5))
        .overlay(RoundedRectangle(cornerRadius: Radius.control + 2).strokeBorder(focused ? Theme.focus : Color.clear, lineWidth: 2).padding(-2))
        .contentShape(Rectangle())
        .onTapGesture { model.focusColumnSearch() }
        .help("Search events  /")
        .onChange(of: model.chromeState.searchFocusTick, initial: true) { _, _ in if model.chromeState.searchFocused { focus() } }
        .onChange(of: focused) { _, f in model.searchFieldFocused(f) }
        .onChange(of: model.chromeState.searchFocused) { _, f in if !f { focused = false } }
        .onChange(of: model.blurTick) { _, _ in focused = false }
        .animation(Motion.fast, value: focused)
    }

    /// Takes the keyboard, again after the command menu has closed (closing it resigns the first responder for 80 ms).
    private func focus() {
        focused = true
        for d in [0.0, 0.05, 0.12] {
            after(d) {
                guard model.chromeState.searchFocused else { return }
                focused = true
                for w in NSApp.windows { (w.firstResponder as? NSTextView)?.moveToEndOfDocument(nil) }
            }
        }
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
        VStack(alignment: .leading, spacing: 0) {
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

import Foundation

/// View state of the CHROME area (CenterView toolbar, the column, Overlays, Components, KeyRouter, HorionKit/Commands and Shortcuts). Stored on `AppModel.chromeState`; the area owns this file and grows the struct.
struct ChromeState: Equatable {
    /// What the command menu's one field is for. Every mode but `.all` shows a crumb; Backspace on an empty field returns to `.all`.
    enum PaletteMode: Equatable { case all, goTo, search, meet, zone }
    var paletteMode = PaletteMode.all
    var paletteQuery = "" { didSet { if paletteQuery != oldValue { paletteIndex = 0 } } }
    var paletteIndex = 0
    /// The command menu's rows for the inputs they were built from. A reference, so filling it inside a view body is not a
    /// state change (hovering a row re-renders the menu and must not rank every event again).
    let paletteCache = PaletteCache()
    /// The right column's search field (v4): its text, whether it has the keyboard, and a tick that asks the field to take it
    /// (`/`, Command-F, the command menu's Search events).
    var columnQuery = ""
    var searchFocused = false
    var searchFocusTick = 0
    /// Goes up while keys wait and the field still has not come: it asks for the keyboard again.
    var keyWaitTick = 0
    /// The result ↑↓ chose, and where the grid was before it followed.
    var searchMoved: String?
    var searchReturn: GridPlace?
    /// The keyboard's row in the calendars popover.
    var calendarsRow: CalendarsPopoverRow?
    /// The window is in full screen: no traffic lights in the header.
    var fullScreen = false
    /// The window is too narrow for the column beside the sheet, and whether it was open before.
    var narrow = false, columnBeforeNarrow = true
    /// The column opened only for an event or a search: it closes with it.
    var columnBorrowed = false

    /// The left mouse button is down in the window (`PanelClickAway`). A reference: no view follows it.
    final class Pointer { var down = false }
    let pointer = Pointer()

    static func == (a: ChromeState, b: ChromeState) -> Bool {
        a.paletteMode == b.paletteMode && a.paletteQuery == b.paletteQuery && a.paletteIndex == b.paletteIndex
            && a.columnQuery == b.columnQuery && a.searchFocused == b.searchFocused && a.searchFocusTick == b.searchFocusTick
            && a.keyWaitTick == b.keyWaitTick && a.searchMoved == b.searchMoved && a.searchReturn == b.searchReturn && a.calendarsRow == b.calendarsRow && a.fullScreen == b.fullScreen && a.narrow == b.narrow
            && a.columnBeforeNarrow == b.columnBeforeNarrow && a.columnBorrowed == b.columnBorrowed
    }
}

final class PaletteCache {
    struct Key: Equatable {
        var mode: ChromeState.PaletteMode
        var query: String
        var hasSelection: Bool
        var layoutGeneration: Int
        var searchText: String
        var searchHits: Int
        var teammates: [String]
        var shown: [String]
        var zone: String?
        var now: Date
    }
    var key: Key?
    var rows: [PaletteRow] = []
    private(set) var builds = 0

    func rows(for key: Key, build: () -> [PaletteRow]) -> [PaletteRow] {
        if key != self.key { rows = build(); self.key = key; builds += 1 }
        return rows
    }
}

enum Overlay: Equatable {
    case command, shortcuts, settings
    case calendars                 // the column's list of calendars
    case deleteRecurring(String)   // event id
    case editRecurring(String)     // event id: which occurrences a held change (`recurringEdit`) goes to
    case deleteWithGuests(String)  // event id: is a cancellation email sent?
    case inviteGuests(String)      // the new event's id: is the invitation sent? (`PanelGuestMail`)

    /// Dialogs and sheets take every key; the command menu and the calendars popover do not dim the toast.
    var isSheet: Bool { self != .command && self != .calendars }
}

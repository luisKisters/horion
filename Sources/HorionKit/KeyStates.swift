import Foundation

/// Where the keyboard is. The column has one mode (agenda, search, an event), so nothing is stacked under it and nothing can come
/// back; menus, the command menu, sheets and dialogs lie on top and return to the state under them.
public enum KeyState: Hashable, Sendable {
    /// `none`: a switch or button, or nothing. `line`: Return ends the field. `block`: Return and ⌥ arrows are the field's own (notes,
    /// guests, a place, a link).
    public enum Caret: Hashable, Sendable, CaseIterable { case none, line, block }

    /// The agenda, no cursor.
    case rest
    case cursor(onEvent: Bool)
    case event
    /// A field, switch or button of the open event has the keyboard.
    case field(Caret)
    /// A new event that is not saved yet.
    case draft(Caret)
    /// The title of a new event, with a day or time read from it on offer under it (`TitleReading`).
    case offer
    case search
    /// A menu of the event panel, or the day list of the grid.
    case menu
    case calendars
    /// `mode`: in a sub-mode, such as Go to date.
    case commandMenu(mode: Bool)
    /// Settings, the shortcuts.
    case sheet
    /// "This event or all events?", "Tell the guests?"
    case dialog
    case dragging

    public static let all: [KeyState] = [.rest, .cursor(onEvent: false), .cursor(onEvent: true), .event] + Caret.allCases.map { .field($0) }
        + Caret.allCases.map { .draft($0) } + [.offer, .search, .menu, .calendars, .commandMenu(mode: false), .commandMenu(mode: true), .sheet, .dialog, .dragging]
}

/// The keys (and clicks in the grid) whose meaning depends on the state. Every other shortcut is in `ShortcutResolver`.
public enum StateKey: Hashable, Sendable, CaseIterable {
    case escape, enter, commandEnter, tab, backTab
    case left, right, up, down
    case shiftUp, shiftDown
    case optionLeft, optionRight, optionUp, optionDown
    case clickEmpty, clickEvent

    public init?(_ k: KeyInput) {
        typealias R = ShortcutResolver
        if k.control { return nil }
        switch k.keyCode {
        case R.keyEscape where !k.command: self = .escape
        case R.keyReturn, R.keyEnter:
            if k.option { return nil }
            self = k.command ? .commandEnter : .enter
        case R.keyTab where !k.command && !k.option: self = k.shift ? .backTab : .tab
        case R.keyLeft where !k.command && !(k.shift && k.option): self = k.option ? .optionLeft : .left
        case R.keyRight where !k.command && !(k.shift && k.option): self = k.option ? .optionRight : .right
        case R.keyUp where !k.command && !(k.shift && k.option): self = k.option ? .optionUp : k.shift ? .shiftUp : .up
        case R.keyDown where !k.command && !(k.shift && k.option): self = k.option ? .optionDown : k.shift ? .shiftDown : .down
        default: return nil
        }
    }

    /// Esc or a click outside.
    var leaves: Bool { self == .escape || self == .clickEmpty || self == .clickEvent }

    var step: (dx: Int, dy: Int) {
        switch self {
        case .left, .optionLeft: (-1, 0)
        case .right, .optionRight: (1, 0)
        case .up, .shiftUp, .optionUp: (0, -1)
        case .down, .shiftDown, .optionDown: (0, 1)
        default: (0, 0)
        }
    }
}

/// What the app does for a key. One per key press.
public enum KeyEffect: Equatable, Sendable {
    /// The key is taken and does nothing (no beep).
    case nothing
    /// The control that has the keyboard handles it (a caret, a menu, a dialog).
    case toControl
    /// Nothing is open: a toast goes, and a column that lies over the calendar.
    case clearAway
    case showCursor, moveCursor(dx: Int, dy: Int), growCursor(Int), hideCursor, placeCursor
    case openAtCursor, newAtCursor
    /// The neighbouring event in the grid; the next or previous one in time.
    case walk(dx: Int, dy: Int), step(Int)
    case openClicked
    case closeEvent, editTitle, leaveField, moveField(Int)
    case nudge(dx: Int, dy: Int)
    case saveDraft, discardDraft, send
    case takeOffer, dropOffer
    case endSearch, openResult, moveResult(Int)
    case closeMenu, paletteBack, closeOverlay, cancelDrag
}

/// The key table: a state and a key give the next state (nil: the one under what closes) and what to do.
public enum KeyStates {
    public static func next(_ s: KeyState, _ k: StateKey) -> (state: KeyState?, effect: KeyEffect) {
        let stay: (KeyState?, KeyEffect) = (s, .nothing), pass: (KeyState?, KeyEffect) = (s, .toControl)
        let (dx, dy) = k.step
        // a click in the grid means the same from everywhere; the state it leaves is settled first
        switch (s, k) {
        case (.menu, _), (.calendars, _), (.commandMenu, _), (.sheet, _), (.dialog, _), (.dragging, _): break
        case (_, .clickEmpty): return (.cursor(onEvent: false), .placeCursor)
        case (_, .clickEvent): return (.event, .openClicked)
        default: break
        }
        switch s {
        case .rest:
            switch k {
            case .escape: return (.rest, .clearAway)
            case .tab: return (.event, .step(1))
            case .backTab: return (.event, .step(-1))
            case .enter, .left, .right, .up, .down, .shiftUp, .shiftDown: return (.cursor(onEvent: false), .showCursor)
            default: return stay
            }
        case .cursor(let onEvent):
            switch k {
            case .escape: return (.rest, .hideCursor)
            case .enter: return onEvent ? (.event, .openAtCursor) : (.draft(.line), .newAtCursor)
            case .tab: return (.event, .step(1))
            case .backTab: return (.event, .step(-1))
            case .left, .right, .up, .down: return (.cursor(onEvent: false), .moveCursor(dx: dx, dy: dy))
            case .shiftUp, .shiftDown: return (.cursor(onEvent: false), .growCursor(dy))
            default: return stay
            }
        case .event:
            switch k {
            case .escape: return (.rest, .closeEvent)
            case .enter: return (.field(.line), .editTitle)
            case .commandEnter: return (.event, .send)
            case .tab: return (.event, .step(1))
            case .backTab: return (.event, .step(-1))
            case .left, .right, .up, .down: return (.event, .walk(dx: dx, dy: dy))
            case .optionLeft, .optionRight, .optionUp, .optionDown: return (.event, .nudge(dx: dx, dy: dy))
            default: return stay
            }
        case .field(let caret):
            switch k {
            case .escape: return (.event, .leaveField)
            // the field writes what was typed first, then leaves
            case .enter: return caret == .line ? (.event, .toControl) : pass
            case .commandEnter: return (.event, .send)
            // ⌥← and ⌥→ move the caret by words, as in every Mac text field
            case .optionUp, .optionDown: return caret == .block ? pass : (s, .nudge(dx: 0, dy: dy))
            case .optionLeft, .optionRight: return caret == .none ? (s, .nudge(dx: dx, dy: 0)) : pass
            default: return pass
            }
        case .draft(let caret):
            switch k {
            case .escape: return (.cursor(onEvent: false), .discardDraft)
            case .enter: return caret == .none ? (.event, .saveDraft) : caret == .line ? (.event, .toControl) : pass
            case .commandEnter: return (.event, .send)
            // fields move on by themselves (`handlePanelKey`); with the keyboard nowhere Tab starts at the first one
            case .tab where caret == .none: return (s, .moveField(1))
            case .backTab where caret == .none: return (s, .moveField(-1))
            case .optionUp, .optionDown: return caret == .block ? pass : (s, .nudge(dx: 0, dy: dy))
            case .optionLeft, .optionRight: return caret == .none ? (s, .nudge(dx: dx, dy: 0)) : pass
            default: return pass
            }
        case .offer:
            switch k {
            case .enter: return (.draft(.line), .takeOffer)
            case .escape: return (.draft(.line), .dropOffer)
            // every other key is the title's
            default:
                let title = next(.draft(.line), k)
                return title.state == .draft(.line) ? (s, title.effect) : title
            }
        case .search:
            switch k {
            case .escape: return (.rest, .endSearch)
            case .enter, .commandEnter: return (.event, .openResult)
            case .down, .tab: return (.search, .moveResult(1))
            case .up, .backTab: return (.search, .moveResult(-1))
            default: return pass
            }
        // On top of the others: nil is the state under them, as it was.
        case .menu:
            // a date or time field has its list open all the time: ⌘↩ sends from there too
            if k == .commandEnter { return (.event, .send) }
            return k.leaves ? (nil, .closeMenu) : pass
        case .commandMenu(mode: true) where k == .escape: return (.commandMenu(mode: false), .paletteBack)
        case .calendars, .commandMenu, .sheet, .dialog: return k.leaves ? (nil, .closeOverlay) : pass
        case .dragging: return k == .escape ? (nil, .cancelDrag) : stay
        }
    }
}

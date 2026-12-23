import Foundation

public struct KeyInput: Equatable, Sendable {
    /// `charactersIgnoringModifiers` (shift is kept, so "?" arrives as "?").
    public var characters: String
    public var keyCode: UInt16
    public var command: Bool, option: Bool, control: Bool, shift: Bool
    public init(characters: String, keyCode: UInt16 = 0, command: Bool = false, option: Bool = false, control: Bool = false, shift: Bool = false) {
        self.characters = characters; self.keyCode = keyCode; self.command = command; self.option = option; self.control = control; self.shift = shift
    }
}

public enum ShortcutAction: Equatable, Sendable {
    case commandMenu, today, nextPeriod, previousPeriod
    case createEvent, meetWith, goToDate, searchEvents, showShortcuts
    case viewDay, viewWeek, viewMonth
    /// 2 to 9: that many days side by side.
    case viewDays(Int)
    case toggleRightColumn, settings, menuBarCalendar, mainWindow
    case undo, refresh, deleteSelection
    /// ⌘D, ⌘C, ⌘X, ⌘V on the selected event; in a text field they stay the field's.
    case duplicate, copy, cut, paste
    /// ⌘J: joins the call of the right column's lead card (Now, or Up next).
    case joinCall
}

public enum ShortcutResolver {
    public static let keyEscape: UInt16 = 53
    public static let keyDelete: UInt16 = 51
    public static let keyForwardDelete: UInt16 = 117
    public static let keyLeft: UInt16 = 123
    public static let keyRight: UInt16 = 124
    public static let keyDown: UInt16 = 125
    public static let keyUp: UInt16 = 126
    public static let keyReturn: UInt16 = 36
    public static let keyEnter: UInt16 = 76
    public static let keyTab: UInt16 = 48

    /// Maps a key press to an action. Esc, Return, Tab and the arrows are not here: they depend on the state (`KeyStates`). Command-modified shortcuts always fire; bare keys never fire while a text field is focused.
    public static func resolve(_ k: KeyInput, textFocused: Bool) -> ShortcutAction? {
        let c = k.characters.lowercased()
        if k.command {
            // ⌃⌘K is gone: the menu bar menu has its own global key (⌃⌘E by default, Settings → Shortcuts)
            if k.control { return nil }
            if k.option { return c == "i" && !k.shift ? .toggleRightColumn : nil }
            switch c {
            case "k": return .commandMenu
            case ",": return .settings
            case "1": return .mainWindow
            case "b": return .toggleRightColumn
            case "z": return k.shift ? nil : (textFocused ? nil : .undo)
            case "r": return .refresh
            case "d" where !k.shift && !textFocused: return .duplicate
            case "c" where !k.shift && !textFocused: return .copy
            case "x" where !k.shift && !textFocused: return .cut
            case "v" where !k.shift && !textFocused: return .paste
            case "j": return .joinCall
            case "f": return .searchEvents
            default: return nil
            }
        }
        if textFocused || k.control || k.option { return nil }
        if k.keyCode == keyDelete || k.keyCode == keyForwardDelete { return .deleteSelection }
        switch c {
        case "t": return .today
        case "j": return .nextPeriod
        case "k": return .previousPeriod
        case "c": return .createEvent
        case "d": return .viewDay
        case "w": return .viewWeek
        case "m": return .viewMonth
        case "2", "3", "4", "5", "6", "7", "8", "9": return k.shift ? nil : .viewDays(Int(c) ?? 7)
        case "f": return .meetWith
        case ".": return .goToDate
        case "?": return .showShortcuts
        case "/": return k.shift ? .showShortcuts : .searchEvents
        case "`": return .toggleRightColumn
        default: return nil
        }
    }
}

public enum AccountName {
    /// The account as Settings and the calendar menu name it: the address without its domain ("sam@northwind.example" -> "sam").
    /// A name that is not an address stays as it is.
    public static func display(_ name: String) -> String {
        let t = name.trimmingCharacters(in: .whitespaces)
        guard let at = t.firstIndex(of: "@"), at != t.startIndex else { return t }
        return String(t[..<at])
    }
}

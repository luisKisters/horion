import AppKit
import HorionKit

/// One local key monitor for the whole app. It resolves single-key shortcuts only when no text field is focused
/// (`ShortcutResolver`), sends Esc, Return, Tab and the arrows through the key table (`KeyStates`), drives the command menu (arrows, Backspace out of a mode) while it is open, and keeps keys
/// away from the grid while a sheet is up.
@MainActor
final class KeyRouter {
    static let shared = KeyRouter()
    private var monitor: Any?
    private var flagsMonitor: Any?
    private var mouseMonitor: Any?
    private weak var model: AppModel?
    /// Keys that wait for a field (`hold`).
    var held: [NSEvent] = []
    var watching = false, looks = 0
    /// Where the mouse was at the last key press. A menu that opens, or rows that move, under a resting mouse are not pointed at.
    private var mouseAtKey = CGPoint(x: -1, y: -1)
    var mouseMoved: Bool { NSEvent.mouseLocation != mouseAtKey }

    func install(model: AppModel) {
        self.model = model
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let model = self.model else { return event }
            let used = MainActor.assumeIsolated { self.handle(event, model: model) }
            return used ? nil : event
        }
        // Option alone, held outside a text field: the panel shows its jump letters.
        flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            guard let self, let model = self.model else { return event }
            MainActor.assumeIsolated {
                let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
                let show = mods == .option && model.panelTakesKeys && !self.textFocused(in: event.window ?? NSApp.keyWindow)
                if model.panelMenus.jumpLetters != show { model.panelMenus.jumpLetters = show }
            }
            return event
        }
        // A click takes the keyboard's ring off a switch, button or menu of the panel (a field keeps its own focus).
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            guard let model = self?.model else { return event }
            MainActor.assumeIsolated {
                if let s = model.panelMenus.stop, !s.isText { model.panelMenus.stop = nil }
                model.keyWait = nil      // the click says where the next keys go
            }
            return event
        }
    }

    func textFocused(in window: NSWindow?) -> Bool {
        guard let r = window?.firstResponder else { return false }
        return r is NSText || (r as? NSView)?.isKind(of: NSTextView.self) == true
    }

    func handle(_ event: NSEvent, model: AppModel) -> Bool {
        mouseAtKey = NSEvent.mouseLocation
        if event.window is NSPanel { return false }
        // Return still held from the title must not answer the question it opened
        if event.isARepeat, model.overlay != nil, model.overlay != .command, event.keyCode == ShortcutResolver.keyReturn || event.keyCode == ShortcutResolver.keyEnter { return true }
        if hold(event, model: model) { return true }
        let input = KeyInput(event)
        let window = event.window ?? NSApp.keyWindow
        // half-typed text (´ before e, Japanese) takes Return, Esc and the arrows itself
        if (window?.firstResponder as? NSTextView)?.hasMarkedText() == true { return false }
        return handle(input, typing: textFocused(in: window), window: window, model: model)
    }

    /// The routing itself, from a key press already read off the event: `typing` says a text field has the keyboard, `window`
    /// is the one it went to (unit tests drive this without an application object).
    func handle(_ input: KeyInput, typing: Bool, window: NSWindow?, model: AppModel) -> Bool {
        if model.onboarding != nil, model.overlay == nil { return model.onboardingKey(input) }
        // A shortcut is being recorded: its own monitor takes every key, Esc too.
        if model.settingsFocus.recording != nil { return false }
        if model.overlay == .command, !input.command {
            switch input.keyCode {
            case ShortcutResolver.keyDown: model.movePaletteSelection(1); return true
            case ShortcutResolver.keyUp: model.movePaletteSelection(-1); return true
            case ShortcutResolver.keyDelete: if model.paletteBack() { return true }
            case 48: return true      // Tab stays in the field
            default:
                if input.control && input.letter == "n" { model.movePaletteSelection(1); return true }
                if input.control && input.letter == "p" { model.movePaletteSelection(-1); return true }
            }
        }

        if model.overlay == .calendars, !input.command, model.calendarsKey(input) { return true }

        // A dialog with a choice (recurring delete and edit, guests): ←/→ or A/D move between the buttons, Tab and ⇧Tab too
        // (wrapping), Return takes the focused one.
        let dialog: (move: (Int, Bool) -> Void, choose: () -> Void)? = switch model.overlay {
        case .deleteRecurring(let id)?: ({ model.moveSpanChoice(id, by: $0, wrap: $1) }, { model.chooseDelete(id, model.spanChoice) })
        case .editRecurring(let id)?: ({ model.moveSpanChoice(id, by: $0, wrap: $1) }, { model.chooseEdit(id, model.spanChoice) })
        case .deleteWithGuests?, .inviteGuests?: ({ model.moveGuestChoice(by: $0, wrap: $1) }, { model.chooseGuests(model.panelState.guestChoice) })
        default: nil
        }
        if let dialog, !input.command, !input.control, !input.option {
            let ch = input.letter
            switch input.keyCode {
            case ShortcutResolver.keyReturn, ShortcutResolver.keyEnter: dialog.choose(); return true
            case ShortcutResolver.keyTab: dialog.move(input.shift ? -1 : 1, true); return true
            case ShortcutResolver.keyLeft: dialog.move(-1, false); return true
            case ShortcutResolver.keyRight: dialog.move(1, false); return true
            default:
                if !input.shift && ch == "a" { dialog.move(-1, false); return true }
                if !input.shift && ch == "d" { dialog.move(1, false); return true }
            }
        }

        if model.overlay == .settings, !typing, model.settingsKey(input) { return true }

        // The event panel: Tab through its stops, keys on a switch, button or menu, Option + letter jumps (`handlePanelKey`).
        if model.handlePanelKey(input, typing: typing) { return true }

        // Esc, Return, Tab and the arrows depend on where the keyboard is: the table of `KeyStates`.
        if let k = StateKey(input) {
            if model.press(k, typing: typing) { return true }
            if model.overlay == .shortcuts, k == .enter { model.overlay = nil; return true }
            // left to the control that has the keyboard: a field, or in a sheet the next control; anything else would beep
            return !typing && !(model.keyState() == .sheet && (k == .tab || k == .backTab))
        }

        guard let action = ShortcutResolver.resolve(input, textFocused: typing) else {
            // A sheet keeps every key from the grid underneath, but ⌘Q, ⌘H, ⌘W and ⌘M are the menu bar's. Outside a field a bare
            // character has no other meaning: swallow it rather than let it beep.
            let menuBar = input.command && input.letter.first?.isLetter == true
            return (model.overlay?.isSheet == true && !menuBar || Self.isBareCharacter(input)) && !typing
        }
        switch model.overlay {
        case .command?:
            if action == .commandMenu || action == .settings { break }
            return !typing
        case .shortcuts?:
            if action == .showShortcuts { model.overlay = nil; return true }
            if action != .commandMenu && action != .settings { return true }
        case .calendars?:
            if action != .commandMenu && action != .settings { return true }
        case .settings?:
            if action == .settings { model.overlay = nil; return true }
            if action != .commandMenu && action != .showShortcuts { return true }
        case .deleteRecurring?, .editRecurring?, .deleteWithGuests?, .inviteGuests?: return true
        case nil: break
        }
        return model.handle(action)
    }

    /// One printable character without Command, Control or Option (arrows and function keys arrive as private-use characters).
    static func isBareCharacter(_ k: KeyInput) -> Bool {
        guard !k.command, !k.control, !k.option, k.characters.unicodeScalars.count == 1, let u = k.characters.unicodeScalars.first else { return false }
        return u.value >= 0x20 && u.value != 0x7F && !(0xF700...0xF8FF).contains(u.value)
    }
}

extension KeyInput {
    init(_ e: NSEvent) {
        let m = e.modifierFlags
        self.init(characters: e.charactersIgnoringModifiers ?? "", keyCode: e.keyCode, command: m.contains(.command), option: m.contains(.option),
                  control: m.contains(.control), shift: m.contains(.shift), withCommand: e.characters(byApplyingModifiers: .command))
    }
}

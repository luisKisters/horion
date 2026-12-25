import AppKit

/// A text field was asked to take the keyboard (a new event's title, the search, the command menu), and it arrives a few frames
/// later, or much later on a busy Mac. Keys pressed in between are held and go to it in order; they used to act as shortcuts.
struct KeyWait {
    /// The text field that has the keyboard while it is asked for (nil: none). The new one is another.
    var from: ObjectIdentifier?
    var until: TimeInterval
    /// Only one field will do (`FieldTakesKeyboard`), and which one once it is there: SwiftUI may give the keyboard to a field of the
    /// open event instead, and a command typed then went into the event's title.
    var named = false
    var to: ObjectIdentifier?
    static let longest: TimeInterval = 2

    /// The asked-for field has the keyboard.
    func arrived(_ field: ObjectIdentifier?) -> Bool { field != nil && (named ? field == to : field != from) }
    func isOver(at now: TimeInterval) -> Bool { now >= until }
}

extension AppModel {
    /// Called where a field is asked for. `has`: it has the keyboard already.
    func expectKeys(has: Bool, named: Bool = false) {
        guard NSApp != nil, let w = NSApp.keyWindow else { return }      // unit tests and headless runs have no keyboard
        let from = Self.fieldWithKeyboard(in: w)
        keyWait = has && from != nil ? nil : KeyWait(from: from, until: ProcessInfo.processInfo.systemUptime + KeyWait.longest, named: named)
        KeyRouter.shared.watchForField(model: self)
    }

    /// The title takes the keyboard with its text selected. The panel may still be on its way: ask again until the field has it, at
    /// most two seconds. Then `ResignFocusOnInsert` must still let it be for a moment. Once the user has typed nothing asks again:
    /// focusing again would select (and replace) what was typed.
    func requestTitleFocus() {
        guard let e = selectedEvent, editorCanEdit(e) else { return }      // its title is no field: keys would wait for nothing
        expectKeys(has: panelMenus.stop == .title)
        titleFocusPending = true; panelState.titleTyped = false; focusTitleTick += 1
        titleRequest += 1
        askForTitle(titleRequest, tries: 50)
    }
    private func askForTitle(_ request: Int, tries: Int) {
        after(0.04) { [weak self] in
            guard let self, self.titleRequest == request, self.titleFocusPending else { return }
            if self.panelMenus.stop != .title, !self.panelState.titleTyped, tries > 0 {
                self.focusTitleTick += 1
                self.askForTitle(request, tries: tries - 1)
            } else {
                after(0.25) { [weak self] in if self?.titleRequest == request { self?.titleFocusPending = false } }
            }
        }
    }

    func resignTextFocus() {
        blurTick += 1
        guard NSApp != nil else { return }      // unit tests run without an application object
        for w in NSApp.windows where w.firstResponder is NSText { w.makeFirstResponder(nil) }
    }

    /// The text field behind the window's field editor, which all fields share.
    static func fieldWithKeyboard(in window: NSWindow?) -> ObjectIdentifier? {
        guard let t = window?.firstResponder as? NSText else { return nil }
        return ObjectIdentifier((t.delegate as AnyObject?) ?? t)
    }
}

extension KeyRouter {
    /// True: the key is held until the field it was meant for has the keyboard. ⌘ keys go on, unless they come after a held one.
    func hold(_ event: NSEvent, model: AppModel) -> Bool {
        guard let wait = model.keyWait, event.window != nil else { return false }
        if held.isEmpty, event.modifierFlags.contains(.command) || wait.arrived(AppModel.fieldWithKeyboard(in: event.window)) { return false }
        held.append(event)
        return true
    }

    /// Looks every 10 ms until the field has the keyboard, then hands it the held keys. A field that never comes, or a click or a
    /// closed menu before it came (`keyWait` is nil then), takes the held keys with it: as shortcuts they would do harm.
    func watchForField(model: AppModel) {
        guard !watching else { return }
        watching = true
        look(model)
    }

    private func look(_ model: AppModel) {
        after(0.01) { [weak self, weak model] in
            guard let self, let model else { return }
            let arrived = model.keyWait?.arrived(AppModel.fieldWithKeyboard(in: NSApp.keyWindow)) == true
            guard arrived || model.keyWait?.isOver(at: ProcessInfo.processInfo.systemUptime) != false else {
                self.looks += 1
                if self.looks % 4 == 0 { model.chromeState.keyWaitTick += 1 }
                return self.look(model)
            }
            let keys = self.held
            self.held = []; self.watching = false; model.keyWait = nil
            guard arrived, !keys.isEmpty else { return }
            model.panelState.titleTyped = true      // nothing asks for the title again: Tab or Esc may be the first held key
            // in front of the keys that wait in the app's queue
            for k in keys.reversed() { NSApp.postEvent(k, atStart: true) }
        }
    }
}

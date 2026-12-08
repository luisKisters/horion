import AppKit
import Carbon.HIToolbox

/// The system-wide shortcuts from Settings → Shortcuts: the menu key (⌥⌘C) opens or closes the menu bar menu,
/// the app key (⌥⌘H) shows or hides the window, the Join key (⌃⌘J) joins the top meeting notification's call.
/// The Join key is registered only while a Join notification shows, so other apps keep it the rest of the time.
/// Carbon hot keys need no Accessibility permission.
/// Registered by the app delegate only, so headless runs never get them.
@MainActor
enum MenuBarHotKey {
    enum Action: UInt32 { case menu = 1, app = 2, join = 3 }

    private static var keys: [EventHotKeyRef] = []
    private static var handler: EventHandlerRef?
    private static var settings: AppSettings?
    /// While a recorder in Settings listens, the shortcuts are off so the keys reach it.
    private static var suspended = false
    private static var lastFire: [Action: Date] = [:]
    /// A Join notification shows (`MeetingAlertPanel`): the Join key is registered.
    private static var joinShows = false
    /// What the Join key does (set by `MeetingAlertPanel`).
    static var onJoin: (() -> Void)?

    static func register(_ s: AppSettings) {
        guard handler == nil else { return update(s) }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, ev, _ in
            var id = EventHotKeyID()
            GetEventParameter(ev, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            let n = id.id
            DispatchQueue.main.async { MainActor.assumeIsolated { if let a = MenuBarHotKey.Action(rawValue: n) { MenuBarHotKey.fire(a) } } }
            return noErr
        }, 1, &spec, nil, &handler)
        update(s)
    }

    /// Re-registers after a change in Settings. Does nothing before `register` (headless runs).
    static func update(_ s: AppSettings) {
        guard handler != nil else { return }
        settings = s
        apply()
    }

    /// A Join notification came or went.
    static func setJoinShows(_ on: Bool) {
        guard on != joinShows else { return }
        joinShows = on
        apply()
    }

    static func suspend() { suspended = true; apply() }
    static func resume() { suspended = false; apply() }

    private static func apply() {
        for k in keys { UnregisterEventHotKey(k) }
        keys = []
        guard !suspended, let s = settings else { return }
        var all = [(Action.menu, s.menuShortcut), (.app, s.appShortcut)]
        if joinShows { all.append((.join, s.joinShortcut)) }
        for (a, sc) in all where sc.on {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x434C_4452), id: a.rawValue)   // "CLDR"
            if RegisterEventHotKey(UInt32(sc.keyCode), sc.carbonModifiers, id, GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
                keys.append(ref)
            }
        }
    }

    /// Runs a shortcut. The open menu sees the key press too (its key monitor), so a second call within 0.4 s is the same press.
    static func fire(_ a: Action) {
        if let t = lastFire[a], Date().timeIntervalSince(t) < 0.4 { return }
        lastFire[a] = Date()
        switch a {
        case .menu: MenuBarControl.toggle()
        case .app: MainWindow.toggle()
        case .join: onJoin?()
        }
    }

    static func unregister() {
        for k in keys { UnregisterEventHotKey(k) }
        keys = []
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }
}

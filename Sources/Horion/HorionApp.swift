import SwiftUI
import AppKit
import HorionKit

let launchOptions = LaunchOptions.parse(CommandLine.arguments)

/// Starts Horion. The app target (Sources/HorionApp) holds nothing else, so the harness and the tests can link everything here.
@MainActor
public func runHorion() {
    Typeface.register()
    if !launchOptions.demo { LegacyMigration.run() }
    HorionApp.main()
}

/// Process-wide singletons for the real app (the model is shared by the main window and the menu bar item).
@MainActor
enum AppContext {
    static let model: AppModel = {
        // EventKit for iCloud and local calendars, plus the connected Google accounts (v4 Phase 8b)
        let store: CalendarStore
        if launchOptions.onboarding { store = CompositeStore(base: DemoStore(authorization: .notDetermined)) }
        else if launchOptions.demo { store = DemoStore(around: true, fixture: launchOptions.fixture) }
        else { store = CompositeStore(base: EventKitStore()) }
        return AppModel(store: store, options: launchOptions)
    }()
}

struct HorionApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private let model = AppContext.model

    var body: some Scene {
        // One window, never a group: `openWindow(id: "main")` brings this one back instead of opening a copy.
        Window("Horion", id: "main") {
            RootView()
                .environment(model)
                .frame(minWidth: ChromeDim.minWindow.width, minHeight: ChromeDim.minWindow.height)
                .background(WindowConfigurator(model: model))
                .onAppear {
                    guard launchOptions.printLaunch else { return }
                    // Two run-loop turns later the first frame has been laid out and committed.
                    DispatchQueue.main.async { DispatchQueue.main.async {
                        let ms = Date().timeIntervalSince(LaunchOptions.processStart) * 1000
                        print(String(format: "launch to interactive window: %.0f ms", ms))
                        let fr = NSApp.windows.first { !($0 is NSPanel) }?.firstResponder
                        print("first responder: \(fr.map { String(describing: type(of: $0)) } ?? "none")")
                        fflush(stdout)
                        exit(0)
                    } }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1440, height: 900)
        .commands { AppCommands(model: model) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Google sign-in answers through Horion's URL scheme. The handler is set before launch ends, so a redirect that starts Horion
    /// is not lost, and SwiftUI does not open a window for the URL.
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(openURL(_:reply:)),
                                                     forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    @objc private func openURL(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let s = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue, let url = URL(string: s) else { return }
        MainActor.assumeIsolated {
            if GoogleAuth.handleRedirect(url) { NSApp.activate(ignoringOtherApps: true) }
        }
    }

    /// Watches the look of macOS, for "Follow the system".
    private var look: NSKeyValueObservation?

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            KeyRouter.shared.install(model: AppContext.model)
            let bar = MenuBarController(model: AppContext.model)
            MenuBarController.shared = bar
            MenuBarHotKey.register(AppContext.model.settings)
            MeetingAlertPanel.shared = MeetingAlertPanel(model: AppContext.model)
            if launchOptions.demo { NSApp.activate(ignoringOtherApps: true) }
            // macOS opens the windows of the last time: none, when Horion ended with its window closed. A turn later they are there.
            if MainWindow.opens(at: NSAppleEventManager.shared().currentAppleEvent) {
                DispatchQueue.main.async { if !NSApp.isHidden, MainWindow.window?.isVisible != true { MainWindow.show() } }
            }
            look = NSApp.observe(\.effectiveAppearance, options: .initial) { _, _ in
                MainActor.assumeIsolated { AppContext.model.systemIsLight = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .aqua }
            }
        }
    }
    /// Changes to events with guests that were not sent yet are never dropped silently: send them, save them without sending,
    /// or stay. The last typed text and a new event are saved first (`prepareForQuit`).
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            let m = AppContext.model
            let errors = m.services.google.writeErrors      // before anything is saved or a dialog waits
            guard Self.askAboutInvite(m) else { return Self.stay() }
            if !m.prepareForQuit() && !Self.quitWithoutDraft() { return Self.stay() }
            if m.edits.recurringEdit != nil { return Self.stay() }      // a time typed last: "All events?" is asked in the window
            let n = m.edits.unsent.count
            guard n > 0 else { return Self.afterWrites(m, errors: errors) }
            let a = NSAlert()
            a.messageText = n == 1 ? "1 event has changes that are not sent" : "\(n) events have changes that are not sent"
            a.informativeText = "Send the update to the guests, save the changes without sending, or go back."
            a.addButton(withTitle: "Send update")
            a.addButton(withTitle: "Save without sending")
            a.addButton(withTitle: "Cancel")
            switch a.runModal() {
            case .alertFirstButtonReturn: return m.sendAllUnsent(notify: true) ? Self.afterWrites(m, errors: errors) : Self.stay()
            case .alertSecondButtonReturn: return m.sendAllUnsent(notify: false) ? Self.afterWrites(m, errors: errors) : Self.stay()
            default: return .terminateCancel
            }
        }
    }

    /// A new event with guests: quitting asks as a click elsewhere does. False: keep editing.
    @MainActor private static func askAboutInvite(_ m: AppModel) -> Bool {
        if m.isDraftOpen { m.commitFields() }
        guard let d = m.draft, m.mailsGuests(d) else { return true }
        if case .inviteGuests? = m.overlay { m.overlay = nil }       // the same question, already open in the window
        m.returnToDraft()
        let a = NSAlert()
        a.messageText = "The new event has guests"
        a.informativeText = "Send \(EditorRows.names(d.attendees)) an invitation, or save the event without sending it."
        a.addButton(withTitle: "Send invite")
        a.addButton(withTitle: "Save without sending")
        a.addButton(withTitle: "Keep editing")
        switch a.runModal() {
        case .alertFirstButtonReturn: m.saveDraft(notify: true)
        case .alertSecondButtonReturn: m.saveDraft()
        default: return false
        }
        return true
    }

    /// The new event could not be saved: go back to it, or quit and lose it.
    @MainActor private static func quitWithoutDraft() -> Bool {
        let a = NSAlert()
        a.messageText = "The new event could not be saved"
        a.informativeText = "Go back to keep it and try again, or quit without it."
        a.addButton(withTitle: "Go back")
        a.addButton(withTitle: "Quit without saving")
        return a.runModal() == .alertSecondButtonReturn
    }

    /// Quit stops: the window comes forward, so the toast that says why can be seen (also when the window was closed).
    @MainActor private static func stay() -> NSApplication.TerminateReply {
        MainWindow.show()
        return .terminateCancel
    }

    /// A write to Google still on the way: the app waits for its answer, up to 10 s, then quits. A write that Google refused
    /// since ⌘Q keeps the app open, so its toast can be seen.
    @MainActor private static func afterWrites(_ m: AppModel, errors: Int) -> NSApplication.TerminateReply {
        let google = m.services.google
        let ok = { (late: Bool) in mayQuit(refused: google.writeErrors != errors, late: late, unsent: !m.edits.unsent.isEmpty) }
        guard google.isWriting else { return ok(false) ? .terminateNow : stay() }
        let until = Date().addingTimeInterval(10)
        let t = Timer(timeInterval: 0.05, repeats: true) { t in
            MainActor.assumeIsolated {
                let late = Date() >= until
                guard late || !google.isWriting else { return }
                t.invalidate()
                let ok = ok(late)
                if !ok { MainWindow.show() }
                NSApp.reply(toApplicationShouldTerminate: ok)
            }
        }
        RunLoop.main.add(t, forMode: .common)
        return .terminateLater
    }

    /// A refused write keeps the app open, also after the 10 s. So does a held change that is not sent, unless the time is up.
    static func mayQuit(refused: Bool, late: Bool, unsent: Bool) -> Bool { !refused && (late || !unsent) }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            MenuBarHotKey.unregister()
            AppContext.model.store.finishWrites()
        }
        GoogleCacheFile.finish()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    /// A Dock click with the window closed or minimised brings it back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        MainActor.assumeIsolated {
            guard MainWindow.window?.isVisible != true else { return true }
            MainWindow.show()
            return false
        }
    }
}

struct AppCommands: Commands {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow
    var body: some Commands {
        // The menus are made at every start, also without a window: from here on the Dock, the menu bar and the app key can open it.
        let _ = MainWindow.openAction = { openWindow(id: "main") }
        CommandGroup(replacing: .appSettings) {
            Button("Settings\u{2026}") { model.handle(.settings) }.keyboardShortcut(",")
        }
        CommandGroup(replacing: .newItem) {
            Button("New Event") { model.handle(.createEvent) }.disabled(model.onboarding != nil)
            Button("Refresh") { model.handle(.refresh) }.keyboardShortcut("r")
        }
    }
}

/// Hidden title bar, the traffic lights in the sheet's header.
struct WindowConfigurator: NSViewRepresentable {
    let model: AppModel
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async {
            guard let w = v.window else { return }
            WindowChrome.apply(to: w)
            WindowChrome.follow(w, model: model)
            // No text field may start focused: single-key shortcuts (T, J, C ...) only work outside text fields.
            if w.firstResponder is NSText { w.makeFirstResponder(nil) }
        }
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

@MainActor
enum WindowChrome {
    static func apply(to w: NSWindow) {
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.styleMask.insert(.fullSizeContentView)
        w.isMovableByWindowBackground = false
        w.minSize = ChromeDim.minWindow
        w.animationBehavior = .none
        w.backgroundColor = NSColor(Theme.window)
        placeLights(in: w)
    }

    /// Puts the traffic lights on the header's middle line: the title bar grows to twice that line, so they stay clickable.
    /// macOS lays them out again on every resize and after full screen (`follow`).
    static func placeLights(in w: NSWindow) {
        let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { w.standardWindowButton($0) }
        guard !w.styleMask.contains(.fullScreen), buttons.count == 3, let bar = buttons[0].superview?.superview, let frame = bar.superview else { return }
        let height = 2 * ChromeDim.lightsY, pitch = buttons[1].frame.minX - buttons[0].frame.minX
        bar.frame = NSRect(x: bar.frame.minX, y: frame.bounds.height - height, width: bar.frame.width, height: height)
        for (i, b) in buttons.enumerated() {
            b.setFrameOrigin(NSPoint(x: ChromeDim.lightsX + CGFloat(i) * pitch, y: (height - b.frame.height) / 2))
        }
    }

    static func follow(_ w: NSWindow, model: AppModel) {
        model.chromeState.fullScreen = w.styleMask.contains(.fullScreen)
        func on(_ name: Notification.Name, _ act: @escaping @MainActor (NSWindow) -> Void) {
            NotificationCenter.default.addObserver(forName: name, object: w, queue: nil) { [weak w] _ in
                MainActor.assumeIsolated { if let w { act(w) } }
            }
        }
        on(NSWindow.didResizeNotification) { placeLights(in: $0) }
        on(NSWindow.didBecomeKeyNotification) { placeLights(in: $0) }
        on(NSWindow.willEnterFullScreenNotification) { _ in model.chromeState.fullScreen = true }
        on(NSWindow.didExitFullScreenNotification) { placeLights(in: $0); model.chromeState.fullScreen = false }
    }
}

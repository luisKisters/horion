import SwiftUI
import AppKit
import HorionKit

@MainActor
enum MainWindow {
    /// Set by `AppCommands`: opens the window, also when it was closed or not there since the start.
    static var openAction: (() -> Void)?
    /// The calendar window: the `Window(id: "main")` scene's, which SwiftUI keeps (and reuses) after it closes.
    /// Found by its identifier: the old lookup wanted `canBecomeMain`, which a hidden or minimised window is not, so it
    /// opened a second window next to the hidden one.
    static var window: NSWindow? { NSApp.windows.first { $0.identifier?.rawValue == "main" } }

    /// A start by a person shows the window. A start at login leaves it as it was, and Google's answer (a URL) opens none.
    static func opens(at launch: NSAppleEventDescriptor?) -> Bool {
        launch?.eventID != AEEventID(kAEGetURL)
            && launch?.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue != OSType(keyAELaunchedAsLogInItem)
    }

    static func show() {
        NSApp.unhide(nil)
        NSApp.activate(ignoringOtherApps: true)
        guard let w = window else { openAction?(); return }
        if w.isMiniaturized {
            w.deminiaturize(nil)   // also brings it forward; ordering it front during the animation closes it
        } else if w.isVisible {
            w.makeKeyAndOrderFront(nil)
        } else {
            openAction?()   // closed: SwiftUI shows its window again
        }
    }

    /// Horion is in front: its window is on screen in this Space, and Horion is active or the window is the topmost one.
    /// macOS may refuse to activate the app; going by the active state alone, the key would then never hide the window.
    static var isFront: Bool {
        guard !NSApp.isHidden, let w = window, w.isVisible, !w.isMiniaturized, w.isOnActiveSpace else { return false }
        return NSApp.isActive || topWindowNumber() == w.windowNumber
    }

    /// The frontmost normal window on a display, of any app (numbers, layers and bounds need no screen recording permission).
    private static func topWindowNumber() -> Int? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
        CGGetActiveDisplayList(16, &ids, &n)
        let displays = ids.prefix(Int(n)).map(CGDisplayBounds)
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
        return list.first { info in
            guard (info[kCGWindowLayer] as? Int) == 0, (info[kCGWindowAlpha] as? Double ?? 1) > 0,
                  let d = info[kCGWindowBounds] as? NSDictionary, let r = CGRect(dictionaryRepresentation: d) else { return false }
            return displays.contains { $0.intersects(r) }
        }?[kCGWindowNumber] as? Int
    }

    /// The app key: hides Horion when its window is in front, else brings it forward.
    static func toggle() {
        if isFront { NSApp.hide(nil) } else { show() }
    }
}

/// The menu key (`MenuBarHotKey` from anywhere, `KeyRouter` inside the app) opens the status item's menu.
/// While the menu is open the key reaches its key monitor instead, which closes it.
@MainActor
enum MenuBarControl {
    /// An open is scheduled and has not run yet.
    private static var pending = false

    /// Opens the menu on the next run loop turn: `performClick` tracks the menu until it closes, which must not
    /// happen inside a hot key handler or a main queue block.
    static func open() -> Bool {
        guard let b = MenuBarController.shared?.item.button else { return false }
        guard !pending else { return true }
        pending = true
        RunLoop.main.perform(inModes: [.default]) {
            MainActor.assumeIsolated {
                guard pending else { return }
                pending = false
                if MenuBarController.shared?.isOpen == false { b.performClick(nil) }
            }
        }
        return true
    }

    /// The menu key: opens the menu, closes it when it is open, and a second press before it opened cancels the open.
    static func toggle() {
        guard let c = MenuBarController.shared else { return }
        if pending { pending = false } else if c.isOpen { c.menu.cancelTracking() } else { _ = open() }
    }
}

// MARK: Call logos (design/mockup-v4 `meetLogo`, `zoomLogo`): brand art, so its colours stay here, not in Theme.

/// The call's logo: Google Meet, Zoom, or a video glyph for any other host. `size` is the width; Meet is 22 x 18 in its box.
struct CallLogo: View {
    let kind: CallLink.Kind
    var size: CGFloat = 16
    var glyphColor: Color = .primary

    static let meet: [(String, String)] = [
        ("#00832d", "M12.4 9 14.5 11.4 17.4 13.2 17.9 9 17.4 4.9 14.6 6.5z"),
        ("#0066da", "M0 12.8v3.6C0 17.3.7 18 1.6 18h3.6l.7-2.6-.7-2.6-2.5-.7z"),
        ("#e94235", "M5.2 0 0 5.2l2.6.7 2.6-.7.8-2.4z"),
        ("#2684fc", "M5.2 5.2H0v7.6h5.2z"),
        ("#00ac47", "M20.9 2.2 17.4 4.9v8.3l3.5 2.7c.5.4 1.3 0 1.3-.7V2.9c0-.7-.8-1.1-1.3-.7zM12.4 9v3.8H5.2V18h10.6c.9 0 1.6-.7 1.6-1.6v-3.2z"),
        ("#ffba00", "M15.8 0H5.2v5.2h7.2V9l5-4.1V1.6C17.4.7 16.7 0 15.8 0z"),
    ]
    static let zoomBlue = "#2D8CFF"
    static let zoomCamera = "M3.5 5.5h5.2c.7 0 1.3.6 1.3 1.3v3.7H4.8c-.7 0-1.3-.6-1.3-1.3zM10.5 7.2l2-1.5v4.6l-2-1.5z"

    var body: some View {
        switch kind {
        case .meet:
            Canvas { ctx, sz in
                let k = sz.width / 22
                for (hex, d) in Self.meet { ctx.fill(PanelIcon.path(d).applying(CGAffineTransform(scaleX: k, y: k)), with: .color(Color(hex: hex))) }
            }
            .frame(width: size, height: size * 18 / 22)
        case .zoom:
            Canvas { ctx, sz in
                let k = sz.width / 16
                ctx.fill(Path(roundedRect: CGRect(origin: .zero, size: sz), cornerRadius: Radius.check * k), with: .color(Color(hex: Self.zoomBlue)))
                ctx.fill(PanelIcon.path(Self.zoomCamera).applying(CGAffineTransform(scaleX: k, y: k)), with: .color(.white))
            }
            .frame(width: size, height: size)
        case .teams, .other:
            Image(systemName: "video.fill").font(.system(size: size * 0.7)).foregroundStyle(glyphColor).frame(width: size, height: size)
        }
    }
}

// MARK: Map logos (design/mockup-v4 `appleMaps`, `gMaps`): brand art for the location menu, so its colours stay here, like the call logos.

struct MapLogo: View {
    enum Kind { case apple, google }
    let kind: Kind
    var size: CGFloat = 16

    static let apple: [(String, String)] = [
        ("#93d36f", "M0 10 16 4.4v5L0 15z"), ("#f6c443", "M5.2 0h3L4.4 16h-3z"),
        ("#ff4b3e", "M8.6 3.6a2.6 2.6 0 0 1 2.6 2.6c0 1.9-2.6 4.6-2.6 4.6S6 8.1 6 6.2a2.6 2.6 0 0 1 2.6-2.6z"),
    ]
    static let appleBase = "#f4f4f1"
    static let google: [(String, String)] = [
        ("#34a853", "M8 .8A5.2 5.2 0 0 0 2.8 6c0 3.7 5.2 9.2 5.2 9.2s5.2-5.5 5.2-9.2A5.2 5.2 0 0 0 8 .8z"),
        ("#fbbc04", "M4.3 2.3 8 6 3.3 8.4A5 5 0 0 1 2.8 6c0-1.4.6-2.7 1.5-3.7z"),
        ("#ea4335", "M4.3 2.3A5.2 5.2 0 0 1 11.7 2.3L8 6z"),
        ("#4285f4", "M11.7 2.3A5.2 5.2 0 0 1 13.2 6c0 1-.3 2-.8 3L8 6z"),
    ]

    var body: some View {
        Canvas { ctx, sz in
            let k = sz.width / 16, t = CGAffineTransform(scaleX: k, y: k)
            func fill(_ d: String, _ hex: String) { ctx.fill(PanelIcon.path(d).applying(t), with: .color(Color(hex: hex))) }
            switch kind {
            case .apple:
                ctx.clip(to: Path(roundedRect: CGRect(origin: .zero, size: sz), cornerRadius: Radius.check * k))
                ctx.fill(Path(CGRect(origin: .zero, size: sz)), with: .color(Color(hex: Self.appleBase)))
                for (hex, d) in Self.apple { fill(d, hex) }
                ctx.fill(Path(ellipseIn: CGRect(x: 7.6 * k, y: 5.2 * k, width: 2 * k, height: 2 * k)), with: .color(.white))
            case .google:
                for (hex, d) in Self.google { fill(d, hex) }
                ctx.fill(Path(ellipseIn: CGRect(x: 6.1 * k, y: 4.1 * k, width: 3.8 * k, height: 3.8 * k)), with: .color(.white))
            }
        }
        .frame(width: size, height: size)
    }
}

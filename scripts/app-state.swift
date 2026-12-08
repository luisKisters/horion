// Looks at a running app from outside, for scripts/cua-check.sh. Needs no permission.
//   app-state state <pid>   prints: hidden=0 active=1 window=1 menu=0
//                           window: a normal window of the app is on screen; menu: one of its menus is open
//   app-state hide <pid>    hides the app (what ⌘H does)
//   app-state quit <pid>    asks the app to quit
//   app-state frame <pid>   prints x y width height of the app's window on screen (points, from the top left)
//   app-state at <pid> <x> <y>   prints mine=1 when the front window at that screen point (in points, top left)
//                           belongs to the app, so a real click there lands in the app; mine=0 owner=<app> if not
import AppKit

let args = CommandLine.arguments
guard args.count >= 3, let pid = pid_t(args[2]), let app = NSRunningApplication(processIdentifier: pid) else {
    print("usage: app-state state|hide|quit <pid>, app-state at <pid> <x> <y>   (or the app is not running)")
    exit(2)
}
switch args[1] {
case "at":
    guard args.count == 5, let x = Double(args[3]), let y = Double(args[4]) else { exit(2) }
    // Front to back. Clicks go through overlays: windows above the menus, and the display-sized layers of the Dock,
    // of Notification Center (always there, invisible) and of cua-driver (its cursor). A display-sized window of
    // any other app counts, so it blocks the click. Not detected: a banner or the open panel drawn inside
    // Notification Center's layer.
    let overlays = ["Dock", "Notification Center", "cua-driver"]
    let screens = NSScreen.screens.map { $0.frame.size }
    let onScreen = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
    let front = onScreen.first { w in
        guard let layer = w[kCGWindowLayer] as? Int, layer <= Int(CGWindowLevelForKey(.popUpMenuWindow)),
              (w[kCGWindowAlpha] as? Double ?? 1) > 0,
              let b = w[kCGWindowBounds] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b),
              !(screens.contains(r.size) && overlays.contains(w[kCGWindowOwnerName] as? String ?? "")) else { return false }
        return r.contains(CGPoint(x: x, y: y))
    }
    let owner = front?[kCGWindowOwnerPID] as? Int
    print(owner == Int(pid) ? "mine=1" : "mine=0 owner=\(front?[kCGWindowOwnerName] as? String ?? "none")")
case "frame":
    // x y width height of the app's first normal window on screen, in points from the top left
    let onScreen = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[CFString: Any]] ?? []
    guard let w = onScreen.first(where: { ($0[kCGWindowOwnerPID] as? Int) == Int(pid) && ($0[kCGWindowLayer] as? Int) == 0 }),
          let b = w[kCGWindowBounds] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) else { exit(1) }
    print(Int(r.minX), Int(r.minY), Int(r.width), Int(r.height))
case "hide": app.hide()
case "quit": app.terminate()
case "state":
    let onScreen = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[CFString: Any]] ?? []
    let layers = onScreen.filter { ($0[kCGWindowOwnerPID] as? Int) == Int(pid) }.compactMap { $0[kCGWindowLayer] as? Int }
    let menuLayer = Int(CGWindowLevelForKey(.popUpMenuWindow))
    func bit(_ b: Bool) -> Int { b ? 1 : 0 }
    print("hidden=\(bit(app.isHidden)) active=\(bit(app.isActive)) window=\(bit(layers.contains(0))) menu=\(bit(layers.contains(menuLayer)))")
default: exit(2)
}

// Looks at a running app from outside, for scripts/ui-check.sh. Only `record` needs a permission (Screen Recording).
//   mac state <pid>   prints: hidden=0 active=1 window=1 menu=0
//                           window: a normal window of the app is on screen; menu: one of its menus is open
//   mac quit <pid>    asks the app to quit
//   mac frame <pid>   prints x y width height of the app's window on screen (points, from the top left)
//   mac at <pid> <x> <y>   prints mine=1 when the front window at that screen point (in points, top left)
//                           belongs to the app, so a real click there lands in the app; mine=0 owner=<app> if not
//   mac cover <pid> <x> <y> prints the app that covers the menu bar there, if one does
//   mac windows <pid>       prints a line per window: number, layer, 1 when on screen, width, height
//   mac pointer <pid>       prints where the mouse pointer is: x y (points, from the top left)
//   mac record <pid> <out>  records the app's main window, and no other window, until its stdin closes
import AppKit
import ScreenCaptureKit

/// Prints when the video file is complete.
final class Recorder: NSObject, SCRecordingOutputDelegate {
    func recordingOutputDidStartRecording(_ o: SCRecordingOutput) { print("recording"); fflush(stdout) }
    func recordingOutputDidFinishRecording(_ o: SCRecordingOutput) { exit(0) }
    func recordingOutput(_ o: SCRecordingOutput, didFailWithError e: Error) { print("failed: \(e)"); exit(1) }
}
func record(_ pid: pid_t, to path: String) async throws {
    let all = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true).windows
    guard let w = all.first(where: { $0.owningApplication?.processID == pid && $0.windowLayer == 0 }) else { print("no window"); exit(1) }
    let c = SCStreamConfiguration()
    c.width = Int(w.frame.width) / 2 * 2; c.height = Int(w.frame.height) / 2 * 2
    c.minimumFrameInterval = CMTime(value: 1, timescale: 30)
    let stream = SCStream(filter: SCContentFilter(desktopIndependentWindow: w), configuration: c, delegate: nil)
    let o = SCRecordingOutputConfiguration(); o.outputURL = URL(fileURLWithPath: path); o.videoCodecType = .h264
    let recorder = Recorder()
    let output = SCRecordingOutput(configuration: o, delegate: recorder)
    try stream.addRecordingOutput(output)
    try await stream.startCapture()
    while readLine() != nil {}
    try stream.removeRecordingOutput(output)
    try await Task.sleep(for: .seconds(10))      // the delegate ends the process earlier
}

let args = CommandLine.arguments
guard args.count >= 3, let pid = pid_t(args[2]), let app = NSRunningApplication(processIdentifier: pid) else {
    print("usage: see the top of scripts/ui/mac.swift   (or the app is not running)")
    exit(2)
}
switch args[1] {
case "at":
    guard args.count == 5, let x = Double(args[3]), let y = Double(args[4]) else { exit(2) }
    // Front to back. Clicks go through overlays: windows above the menus, and display-sized layers above the normal windows
    // (Dock, Notification Center, dictation apps), and the cursor Cua draws. Not detected: a banner drawn inside such a layer.
    let screens = NSScreen.screens.map { $0.frame.size }
    let onScreen = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]] ?? []
    let front = onScreen.first { w in
        guard let layer = w[kCGWindowLayer] as? Int, layer <= Int(CGWindowLevelForKey(.popUpMenuWindow)),
              (w[kCGWindowAlpha] as? Double ?? 1) > 0,
              let b = w[kCGWindowBounds] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b),
              !(screens.contains(r.size) && layer > 0),
              !(w[kCGWindowOwnerName] as? String ?? "").lowercased().hasPrefix("cua") else { return false }
        return r.contains(CGPoint(x: x, y: y))
    }
    let owner = front?[kCGWindowOwnerPID] as? Int
    print(owner == Int(pid) ? "mine=1" : "mine=0 owner=\(front?[kCGWindowOwnerName] as? String ?? "none")")
case "cover":
    // the app whose window lies over the menu bar at this point (a notch app), and takes a click there; nothing when none does
    guard args.count == 5, let x = Double(args[3]), let y = Double(args[4]) else { exit(2) }
    let menuBar = Int(CGWindowLevelForKey(.statusWindow)), screens = NSScreen.screens.map { $0.frame.size }
    for w in CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[CFString: Any]] ?? [] {
        guard let layer = w[kCGWindowLayer] as? Int, layer > menuBar, let b = w[kCGWindowBounds] as? NSDictionary,
              let r = CGRect(dictionaryRepresentation: b), r.contains(CGPoint(x: x, y: y)), !screens.contains(r.size) else { continue }
        let owner = w[kCGWindowOwnerName] as? String ?? ""
        if owner != "Window Server" && !owner.lowercased().hasPrefix("cua") { print(owner); break }
    }
case "frame":
    // x y width height of the app's first normal window on screen, in points from the top left
    let onScreen = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[CFString: Any]] ?? []
    guard let w = onScreen.first(where: { ($0[kCGWindowOwnerPID] as? Int) == Int(pid) && ($0[kCGWindowLayer] as? Int) == 0 }),
          let b = w[kCGWindowBounds] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) else { exit(1) }
    print(Int(r.minX), Int(r.minY), Int(r.width), Int(r.height))
case "windows":
    let all = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[CFString: Any]] ?? []
    for w in all where (w[kCGWindowOwnerPID] as? Int) == Int(pid) {
        let b = w[kCGWindowBounds] as? [String: Any] ?? [:]
        print(w[kCGWindowNumber] ?? 0, w[kCGWindowLayer] ?? 0, w[kCGWindowIsOnscreen] == nil ? 0 : 1, b["Width"] ?? 0, b["Height"] ?? 0)
    }
case "pointer":
    let p = NSEvent.mouseLocation
    print(Int(p.x), Int((NSScreen.screens.first?.frame.height ?? 0) - p.y))
case "record":
    guard args.count == 4 else { exit(2) }
    _ = NSApplication.shared
    do { try await record(pid, to: args[3]) } catch { print("failed: \(error)"); exit(1) }
case "quit": app.terminate()
case "state":
    let onScreen = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[CFString: Any]] ?? []
    let layers = onScreen.filter { ($0[kCGWindowOwnerPID] as? Int) == Int(pid) }.compactMap { $0[kCGWindowLayer] as? Int }
    let menuLayer = Int(CGWindowLevelForKey(.popUpMenuWindow))
    func bit(_ b: Bool) -> Int { b ? 1 : 0 }
    print("hidden=\(bit(app.isHidden)) active=\(bit(app.isActive)) window=\(bit(layers.contains(0))) menu=\(bit(layers.contains(menuLayer)))")
default: exit(2)
}

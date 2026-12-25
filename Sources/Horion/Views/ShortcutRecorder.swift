import AppKit
import SwiftUI

/// Records a global shortcut: click the cap, press the keys (with ⌃, ⌥ or ⌘). Esc cancels.
/// "Reset" brings back the default. While it listens, the global shortcuts are suspended so the keys reach it.
struct ShortcutRecorder: View {
    let shortcut: GlobalShortcut
    /// The other global shortcuts: the same keys cannot be used twice.
    let others: [GlobalShortcut]
    let fallback: GlobalShortcut
    /// Set from outside too: the keyboard starts a recording.
    @Binding var recording: Bool
    let onChange: (GlobalShortcut) -> Void

    @State private var monitor: Any?
    @State private var hover = false

    var body: some View {
        HStack(spacing: Space.xs) {
            if !shortcut.sameKeys(fallback) && !recording {
                HButton(title: "Reset", kind: .ghost) { onChange(GlobalShortcut.reset(to: fallback, among: others)) }
            }
            Button { recording.toggle() } label: {
                Group { if recording { Text("Type a shortcut").font(.text) } else { Keycap(text: shortcut.display).opacity(shortcut.on ? 1 : 0.5) } }.frame(minWidth: 88)
                    .buttonFace(.secondary, hot: hover)
                    .focusRing(recording)
            }
            .buttonStyle(.plain)
            .onHover { hover = $0 }
            .help(recording ? "Press the new shortcut. Esc cancels."
                  : shortcut.on || shortcut.canTurnOn(among: others) ? "Click to change" : "Another shortcut uses these keys. Click to change")
        }
        .onChange(of: recording) { _, on in on ? start() : stop() }
        .onDisappear { recording = false; stop() }
    }

    private func start() {
        guard monitor == nil else { return }
        MenuBarHotKey.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            MainActor.assumeIsolated {
                if e.keyCode == 53 { recording = false; return }
                guard let s = GlobalShortcut(e), !others.contains(where: { $0.on && s.sameKeys($0) }) else { NSSound.beep(); return }
                onChange(s)
                recording = false
            }
            return nil
        }
    }

    private func stop() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        MenuBarHotKey.resume()
    }
}

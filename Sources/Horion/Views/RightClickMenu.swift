import SwiftUI
import AppKit

/// A right-click (or Control-click) menu for a surface that draws its own events: `items` gets the point, top-left origin. Lies
/// over the surface and takes only those clicks; every other event goes through to the surface.
struct RightClickMenu: NSViewRepresentable {
    let items: @MainActor (CGPoint) -> [GridMenuItem]

    func makeNSView(context: Context) -> Surface { Surface() }
    func updateNSView(_ v: Surface, context: Context) { v.items = items }

    final class Surface: NSView {
        var items: @MainActor (CGPoint) -> [GridMenuItem] = { _ in [] }
        override var isFlipped: Bool { true }

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let e = NSApp.currentEvent, e.type == .rightMouseDown || e.type == .leftMouseDown && e.modifierFlags.contains(.control) else { return nil }
            return super.hitTest(point)
        }
        // AppKit shows `menu(for:)` for a Control-click only from a view that takes the click
        override func mouseDown(with e: NSEvent) { if let m = menu(for: e) { NSMenu.popUpContextMenu(m, with: e, for: self) } }

        override func menu(for e: NSEvent) -> NSMenu? {
            let rows = items(convert(e.locationInWindow, from: nil))
            guard !rows.isEmpty else { return nil }
            let m = NSMenu()
            for r in rows {
                if r.starts && !m.items.isEmpty { m.addItem(.separator()) }
                m.addItem(Row(r))
            }
            return m
        }
    }

    private final class Row: NSMenuItem {
        let run: @MainActor () -> Void
        init(_ r: GridMenuItem) {
            run = r.run
            super.init(title: r.title, action: #selector(pick), keyEquivalent: r.key ?? "")
            keyEquivalentModifierMask = r.key?.first?.isLetter == true ? .command : []
            target = self
        }
        required init(coder: NSCoder) { fatalError("not from a nib") }
        // after the menu closed: a dialog may open
        @objc private func pick() { let run = run; DispatchQueue.main.async { MainActor.assumeIsolated { run() } } }
    }
}

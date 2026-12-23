import SwiftUI
import AppKit

/// Behind the command menu's field: gives it the keyboard through AppKit. SwiftUI's own focus went to a field of the open event, or
/// nowhere, when another field had the keyboard before.
struct FieldTakesKeyboard: NSViewRepresentable {
    @Environment(AppModel.self) private var model
    /// Asks again (`KeyWait`).
    let tick: Int

    func makeNSView(context: Context) -> Place { Place(model: model) }
    func updateNSView(_ v: Place, context: Context) { if v.tick != tick { v.tick = tick; after(0) { [weak v] in v?.take() } } }

    final class Place: NSView {
        private let model: AppModel
        var tick = -1
        init(model: AppModel) { self.model = model; super.init(frame: .zero) }
        required init?(coder: NSCoder) { nil }

        /// Not while it fades out: then the keyboard is for the title or the search.
        func take() {
            guard model.overlay == .command, let w = window, let root = w.contentView,
                  let field = Self.field(in: root, at: convert(CGPoint(x: bounds.midX, y: bounds.midY), to: nil)) else { return }
            model.keyWait?.to = ObjectIdentifier(field)
            guard AppModel.fieldWithKeyboard(in: w) != ObjectIdentifier(field) else { return }
            w.makeFirstResponder(field)
            (w.firstResponder as? NSTextView)?.moveToEndOfDocument(nil)
        }

        /// The last one is the one in front.
        private static func field(in v: NSView, at p: CGPoint) -> NSTextField? {
            for s in v.subviews.reversed() { if let f = field(in: s, at: p) { return f } }
            guard let f = v as? NSTextField, f.isEditable, f.convert(f.bounds, to: nil).contains(p) else { return nil }
            return f
        }
    }
}

import AppKit

/// A press in the header settles the draft (kept with a title, dropped without), as a press on the grid does.
/// The grid, the day header and the panel handle their own presses; sheets and the command menu keep the draft.
@MainActor
final class PanelClickAway {
    static let shared = PanelClickAway()
    private var monitor: Any?
    private weak var model: AppModel?

    func install(model: AppModel) {
        self.model = model
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { [weak self] event in
            MainActor.assumeIsolated {
                self?.model?.chromeState.pointer.down = event.type == .leftMouseDown
                guard event.type == .leftMouseDown else { return }
                if let self, let model = self.model, let w = event.window, !(w is NSPanel), let content = w.contentView,
                   Self.settles(at: event.locationInWindow, in: content.bounds.size, model: model) {
                    model.settleDraft()
                }
                if let model = self?.model, let w = event.window, !(w is NSPanel), let content = w.contentView {
                    Self.pressed(at: event.locationInWindow, in: content.bounds.size, model: model)
                }
            }
            return event
        }
    }

    /// A field's picker has no click-catcher (its field must take the press): a press outside it and outside its field closes it.
    /// A press on the field that still has the keyboard, after a pick or Esc closed the picker, opens it again.
    static func pressed(at point: CGPoint, in size: CGSize, model: AppModel) {
        let menus = model.panelMenus
        let p = CGPoint(x: point.x, y: size.height - point.y)
        if menus.open == nil, model.overlay == nil, let f = menus.stop?.focus, let m = model.fieldPicker(f), menus.frames[m]?.contains(p) == true {
            model.openFieldPicker(f)
            return
        }
        guard let m = menus.open, AppModel.fieldPickers.contains(m) else { return }
        if menus.menuFrame.contains(p) || menus.frames[m]?.contains(p) == true { return }
        model.closePanelMenu()
    }

    /// `point` in window coordinates (bottom-left origin).
    static func settles(at point: CGPoint, in size: CGSize, model: AppModel) -> Bool {
        guard model.draft != nil, model.overlay == nil else { return false }
        return point.x < size.width - PanelMetrics.width && size.height - point.y < ChromeDim.gap + ChromeDim.headerHeight
    }
}

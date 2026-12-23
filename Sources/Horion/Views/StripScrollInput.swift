import AppKit
import SwiftUI
import HorionKit

/// Two fingers on the week: sideways they move the strip of days, up and down they scroll the hours as before. Which of the two it is
/// is decided once per gesture, so a slanted swipe never does both. Also the display link that runs the strip's spring.
struct StripScrollInput: NSViewRepresentable {
    @Environment(AppModel.self) private var model
    func makeNSView(context: Context) -> StripScrollView { StripScrollView(model: model) }
    func updateNSView(_ view: StripScrollView, context: Context) {}
}

final class StripScrollView: NSView {
    private let model: AppModel
    private var monitor: Any?
    private var link: CADisplayLink?
    private var gesture: StripGesture?
    /// The first events of a gesture wait here until its direction is known; an up and down scroll then gets them after all.
    private var held: [NSEvent] = []
    private var restTick = 0

    init(model: AppModel) {
        self.model = model
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        link?.invalidate(); link = nil
        model.gridScroll.startClock = nil
        guard window != nil, !model.options.isHeadless else { return }
        let l = displayLink(target: self, selector: #selector(frame(_:)))
        l.isPaused = true
        l.add(to: .main, forMode: .common)
        link = l
        model.gridScroll.startClock = { [weak l] in l?.isPaused = false }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .leftMouseDown, .leftMouseUp]) { [weak self] e in
            MainActor.assumeIsolated { self?.handle(e) ?? false } ? nil : e
        }
    }

    @objc private func frame(_ l: CADisplayLink) {
        if !model.gridScroll.step(at: l.targetTimestamp) { l.isPaused = true }
    }

    private func covers(_ e: NSEvent) -> Bool {
        e.window === window && model.overlay == nil && bounds.contains(convert(e.locationInWindow, from: nil))
    }

    private var dayWidth: Double { max(1, Double(bounds.width - Theme.gutterWidth) / Double(model.dayCount)) }

    /// True: the event is ours, nothing else sees it.
    func handle(_ e: NSEvent) -> Bool {
        let scroll = model.gridScroll
        if e.type == .leftMouseDown {
            // A click while the strip still moves goes to the day that is about to stand there.
            if scroll.springing, covers(e) { scroll.finish() }
            return false
        }
        if e.type == .leftMouseUp {
            // A drag whose view went away never hears of the release: nothing may stay in the air.
            after(0.2) { [weak model] in if let model, model.press != nil, NSEvent.pressedMouseButtons & 1 == 0 { model.endDrag() } }
            return false
        }
        guard e.hasPreciseScrollingDeltas else { return wheel(e) }
        if !e.momentumPhase.isEmpty {
            // Our own spring takes over from the fingers, so the system's glide is dropped.
            let ours = gesture?.axis == .sideways
            if e.momentumPhase.contains(.ended) || e.momentumPhase.contains(.cancelled) { gesture = nil }
            return ours
        }
        if e.phase.contains(.mayBegin) {
            if covers(e), scroll.springing { scroll.grab() }
            return false
        }
        if e.phase.contains(.began) { gesture = covers(e) ? StripGesture() : nil; held = [] }
        if e.phase.isEmpty { return smoothWheel(e) }
        let ended = e.phase.contains(.ended) || e.phase.contains(.cancelled)
        guard var g = gesture else {
            if ended { scroll.resume() }
            return false
        }
        let known = g.axis
        g.add(dx: e.scrollingDeltaX, dy: e.scrollingDeltaY, at: e.timestamp)
        gesture = g
        switch g.axis {
        case .undecided:
            if ended { gesture = nil; letGo(); scroll.resume(); return false }
            held.append(e)
            return true
        case .vertical:
            if known == .undecided {
                letGo()
                scroll.resume()
            }
            return false
        case .sideways:
            held = []
            restTick += 1
            // The points spent on finding the direction count too: the day stays under the fingers.
            scroll.drag(by: (known == .undecided ? g.travel : e.scrollingDeltaX) / dayWidth)
            if ended { scroll.release(v: -g.speed / dayWidth) }
            return true
        }
    }

    /// Hands the waiting events to the scroll view under them (`sendEvent` on the window does not come back to this monitor).
    private func letGo() {
        let list = held
        held = []
        for e in list { window?.sendEvent(e) }
    }

    /// A wheel says no end: once it has been quiet for a moment the strip settles on the nearest day.
    private func restSoon() {
        restTick += 1
        let tick = restTick
        after(0.4) { [weak self] in
            guard let self, self.restTick == tick, self.model.gridScroll.moving, !self.model.gridScroll.springing else { return }
            self.model.gridScroll.release(v: 0)
        }
    }

    /// A mouse wheel, turned sideways with Shift: one notch, one day.
    private func wheel(_ e: NSEvent) -> Bool {
        guard covers(e), abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) else { return false }
        model.gridScroll.nudge(by: e.scrollingDeltaX > 0 ? -1 : 1)
        return true
    }

    /// A smooth wheel without begin and end.
    private func smoothWheel(_ e: NSEvent) -> Bool {
        guard covers(e), abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY) else { return false }
        model.gridScroll.drag(by: e.scrollingDeltaX / dayWidth)
        restSoon()
        return true
    }
}

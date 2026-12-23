import AppKit
import SwiftUI
import HorionKit

/// Two fingers on the calendar. In month view up and down moves the weeks. In the week sideways moves the days, and up and down
/// scrolls the hours as before. Which of the two it is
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
    /// Where the strip stood when a smooth wheel began to turn, and how far the wheel turned since.
    private var wheel: (from: Int, turned: Double)?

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
        // The view of the other mode may be in charge by now: SwiftUI takes the old one away after the new one is in.
        if model.gridScroll.clockOwner === self { model.gridScroll.startClock = nil }
        guard window != nil, !model.options.isHeadless else { return }
        let l = displayLink(target: self, selector: #selector(frame(_:)))
        l.isPaused = true
        l.add(to: .main, forMode: .common)
        link = l
        model.gridScroll.clockOwner = self
        model.gridScroll.startClock = { [weak l] in l?.isPaused = false }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .leftMouseDown, .leftMouseUp]) { [weak self] e in
            MainActor.assumeIsolated { self?.handle(e) ?? false } ? nil : e
        }
    }

    @objc private func frame(_ l: CADisplayLink) {
        if !model.gridScroll.step(at: l.targetTimestamp) { l.isPaused = true }
    }

    private func covers(_ e: NSEvent) -> Bool {
        let p = e.locationInWindow, size = window?.contentView?.bounds.size ?? bounds.size
        return e.window === window && model.overlay == nil && !(month && model.visibleDayList != nil) && bounds.contains(convert(p, from: nil))
            && !model.liesOverGrid(CGPoint(x: p.x, y: size.height - p.y), windowWidth: size.width)
    }

    private var month: Bool { model.viewMode == .month }

    /// Points per column of the strip: the width of a day, or the height of a week.
    private var length: Double {
        month ? max(1, Double(bounds.height) / Double(MonthLayout.rows)) : max(1, Double(bounds.width - model.gutterWidth) / Double(model.dayCount))
    }

    /// The movement along the strip and across it.
    private func delta(_ e: NSEvent) -> (along: Double, across: Double) {
        // Shift turns a mouse wheel sideways. The system swaps the two for most mice, not for all.
        if !month, e.phase.isEmpty, e.momentumPhase.isEmpty, e.modifierFlags.contains(.shift), e.scrollingDeltaX == 0 { return (e.scrollingDeltaY, 0) }
        return month ? (e.scrollingDeltaY, e.scrollingDeltaX) : (e.scrollingDeltaX, e.scrollingDeltaY)
    }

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
        guard e.hasPreciseScrollingDeltas else { return notch(e) }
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
        if e.phase.contains(.began) { gesture = covers(e) ? StripGesture(ratio: month ? 0.7 : 1.5) : nil; held = [] }
        if e.phase.isEmpty { return smoothWheel(e) }
        let ended = e.phase.contains(.ended) || e.phase.contains(.cancelled)
        guard var g = gesture else {
            if ended { scroll.resume() }
            return false
        }
        let known = g.axis
        g.add(dx: delta(e).along, dy: delta(e).across, at: e.timestamp)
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
            restTick += 1; wheel = nil
            // The points spent on finding the direction count too: the day stays under the fingers.
            scroll.drag(by: (known == .undecided ? g.travel : delta(e).along) / length)
            if ended { scroll.release(v: -g.speed / length) }
            return true
        }
    }

    /// Hands the waiting events to the scroll view under them (`sendEvent` on the window does not come back to this monitor).
    private func letGo() {
        let list = held
        held = []
        for e in list { window?.sendEvent(e) }
    }

    /// A wheel says no end: once it has been quiet for a moment the strip settles on the nearest day. A single notch can be less than
    /// half a day: it still goes one on, never back to where it was.
    private func restSoon() {
        restTick += 1
        let tick = restTick
        after(0.4) { [weak self] in
            guard let self, self.restTick == tick else { return }
            let scroll = self.model.gridScroll
            defer { self.wheel = nil }
            guard let w = self.wheel, scroll.moving, !scroll.springing else { return }
            let n = w.turned == 0 ? 0 : abs(w.turned) < 1 ? (w.turned > 0 ? 1 : -1) : Int(w.turned.rounded())
            scroll.nudge(by: w.from + n - scroll.lead)
        }
    }

    /// A mouse wheel, turned sideways with Shift: one notch, one day.
    private func notch(_ e: NSEvent) -> Bool {
        guard covers(e), abs(delta(e).along) > abs(delta(e).across) else { return false }
        model.gridScroll.nudge(by: delta(e).along > 0 ? -1 : 1)
        return true
    }

    /// A smooth wheel without begin and end.
    private func smoothWheel(_ e: NSEvent) -> Bool {
        guard covers(e), abs(delta(e).along) > abs(delta(e).across) else { return false }
        let scroll = model.gridScroll, by = delta(e).along / length
        wheel = (wheel?.from ?? (scroll.springing ? scroll.target : scroll.lead), (wheel?.turned ?? 0) - by)
        scroll.drag(by: by)
        restSoon()
        return true
    }
}

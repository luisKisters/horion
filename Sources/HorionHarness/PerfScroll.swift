import AppKit
import SwiftUI
import HorionKit
@testable import Horion

/// The sideways scroll part of `--perf`: a dense week (300 and more events) pushed along at the speed of a brisk swipe, then flicked,
/// then stepped with J. Every frame is measured from the change of the offset to the drawn window.
@MainActor
enum PerfScroll {
    static let budget = 8.0

    static func run(_ m: AppModel, _ w: OffscreenWindow) -> Bool {
        let scroll = m.gridScroll
        scroll.startClock = {}
        Motion.forcedInstant = false
        defer { Motion.forcedInstant = true; scroll.startClock = nil }
        var all: [Double] = [], crossing: [Double] = [], crossingModel: [Double] = []
        func frame(_ change: () -> Void) {
            let lead = scroll.lead, t = CFAbsoluteTimeGetCurrent()
            change()
            let model = (CFAbsoluteTimeGetCurrent() - t) * 1000
            RunLoop.main.run(until: Date())
            w.host.layoutSubtreeIfNeeded()
            w.window.displayIfNeeded()
            CATransaction.flush()
            let ms = (CFAbsoluteTimeGetCurrent() - t) * 1000
            all.append(ms)
            if scroll.lead != lead { crossing.append(ms); crossingModel.append(model) }
        }
        func settle() { var t = 0.0; while scroll.springing { frame { _ = scroll.step(at: t) }; t += 1.0 / 120 } }
        if let v = ProcessInfo.processInfo.environment["HORION_PERF_LOOP"] { if v.contains("c") { m.rightColumnVisible = false }; if v.contains("d") { m.gridState.allDayExpanded = true }; w.settle(4) }
        for _ in 0..<20 { frame { scroll.drag(by: -0.06) } }      // warm-up
        all = []; crossing = []; crossingModel = []
        let pictures = DayTile.picturesDrawn, from = scroll.lead
        for _ in 0..<300 { frame { scroll.drag(by: -0.06) } }
        scroll.release(v: 12); settle()
        for _ in 0..<150 { frame { scroll.drag(by: 0.06) } }
        scroll.release(v: -12); settle()
        let drawn = DayTile.picturesDrawn - pictures, crossed = crossing.count
        let swipe = all; all = []
        for i in 0..<4 { frame { i < 2 ? m.next() : m.previous() }; settle() }
        let p95 = Perf.percentile(swipe, 0.95)
        print(String(format: "%@ scroll, %d frames, %d new rows or columns (now %d on): p50 %.1f ms, p95 %.1f ms, max %.1f ms; frames with a new one p50 %.1f ms (model %.1f); %d pictures drawn",
                     m.viewMode == .month ? "month" : "sideways", swipe.count, crossed, scroll.lead - from, Perf.percentile(swipe, 0.5), p95, swipe.max() ?? 0, crossing.isEmpty ? 0 : Perf.percentile(crossing, 0.5), crossingModel.isEmpty ? 0 : Perf.percentile(crossingModel, 0.5), drawn))
        print(String(format: "a step with J or K, %d frames: p50 %.1f ms, p95 %.1f ms", all.count, Perf.percentile(all, 0.5), Perf.percentile(all, 0.95)))
        return p95 < budget
    }
}

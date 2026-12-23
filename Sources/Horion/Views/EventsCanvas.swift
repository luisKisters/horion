import SwiftUI
import AppKit
import CoreText
import HorionKit

/// Draws every timed event of the visible range in one Canvas with CoreGraphics/CoreText. A week has 300+ events; a SwiftUI view per
/// event costs ~0.6 ms of graph work each on navigation and `GraphicsContext.resolve(Text)` ~50 us per string. Here a cached CTLine
/// draws in ~5 us. Hit testing is done by the model (`AppModel.hitTest`), so nothing here needs to be a view.
struct EventsCanvas: View {
    let events: [PlacedEvent]
    let geometry: GridGeometry
    let dark: Bool
    let fmt: Fmt
    let dayView: Bool
    /// The block being created, moved or resized, at its preview position (`AppModel.gridPreviewLayout`); `events` leaves it out.
    let preview: PlacedEvent?
    let creating: Bool
    let rank: (PlacedEvent) -> Int
    let styles: (PlacedEvent) -> EventStyle
    /// Read once: `ProcessInfo.environment` builds a dictionary per call, and this ran on every draw.
    private static let profiling = ProcessInfo.processInfo.environment["HORION_PROF"] != nil

    var body: some View {
        let g = geometry
        Canvas(opaque: false, rendersAsynchronously: false) { ctx, size in
            let t0 = CFAbsoluteTimeGetCurrent(); defer { if Self.profiling { print(String(format: "canvas %.1f ms (%d events)", (CFAbsoluteTimeGetCurrent() - t0) * 1000, events.count)) } }
            ctx.withCGContext { cg in
                // Ranks once per event: `rank` reads observable model state, and calling it inside the comparator cost ~1 ms a week.
                let ranks = events.map(rank)
                let order = events.indices.sorted { ranks[$0] != ranks[$1] ? ranks[$0] < ranks[$1] : $0 < $1 }
                var top: [Int] = []
                for i in order {
                    if ranks[i] >= 100_000 { top.append(i); continue }     // the selected block and the draft go on top
                    let p = events[i]
                    EventPainter.draw(cg, event: p, rect: g.rect(for: p), style: styles(p), fmt: fmt, dayView: dayView)
                }
                for i in top {
                    let p = events[i]
                    EventPainter.draw(cg, event: p, rect: g.rect(for: p), style: styles(p), fmt: fmt, dayView: dayView)
                }
                if let p = preview {
                    if creating {
                        var s = EventStyle(palette: Palettes.palette(barHex: InkRGB.neutralHex, fillHex: nil, dark: dark), past: false, selected: false, overlapping: false)
                        s.draft = true; s.isDark = dark
                        EventPainter.draw(cg, event: p, rect: g.rect(for: p), style: s, fmt: fmt, dayView: dayView)
                    } else {
                        var s = styles(p)
                        s.selected = true; s.over = false; s.past = false
                        cg.saveGState(); cg.setAlpha(0.92)
                        EventPainter.draw(cg, event: p, rect: g.rect(for: p), style: s, fmt: fmt, dayView: dayView)
                        cg.restoreGState()
                    }
                }
            }
        }
        .frame(width: CGFloat(g.dayWidth) * CGFloat(g.dayCount), height: CGFloat(g.totalHeight))
        .allowsHitTesting(false)
    }
}

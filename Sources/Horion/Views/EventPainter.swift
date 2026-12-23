import AppKit
import CoreText
import HorionKit

enum EventPainter {
    /// Where the baseline sits in a line box of height `box`, as the browser places it (the mockup is the reference): Blink rounds
    /// the font's ascent and descent to whole points and floors the half-leading. Geist 12 in a 15.5 box: ascent 12.06 → 12,
    /// descent 3.54 → 4, half-leading -0.25 → -1, so the baseline is 11 pt down (CoreText's exact metrics would put it at 12).
    static func baselineOffset(box: CGFloat, ascent: CGFloat, descent: CGFloat) -> CGFloat {
        let a = ascent.rounded(), d = descent.rounded()
        return ((box - (a + d)) / 2).rounded(.down) + a
    }

    /// Draws `line` with its line box top at `top` (CSS-style half leading inside `box` height).
    @MainActor @discardableResult
    static func text(_ cg: CGContext, _ s: String, _ kind: TextCache.Kind, x: CGFloat, top: CGFloat, box: CGFloat = 14, color: CGColor, strike: Bool = false, kern: CGFloat = 0) -> CGFloat {
        let l = TextCache.line(s, kind)
        draw(cg, l.line, width: l.width, ascent: l.ascent, descent: l.descent, x: x, top: top, box: box, color: color, strike: strike)
        return l.width
    }

    @MainActor
    private static func draw(_ cg: CGContext, _ line: CTLine, width: CGFloat, ascent: CGFloat, descent: CGFloat, x: CGFloat, top: CGFloat, box: CGFloat, color: CGColor, strike: Bool) {
        let baseline = top + baselineOffset(box: box, ascent: ascent, descent: descent)
        cg.saveGState()
        cg.setFillColor(color)
        cg.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        cg.textPosition = CGPoint(x: x, y: baseline)
        CTLineDraw(line, cg)
        if strike {
            cg.setStrokeColor(color); cg.setLineWidth(1)
            let y = baseline - ascent * 0.3
            cg.move(to: CGPoint(x: x, y: y)); cg.addLine(to: CGPoint(x: x + width, y: y)); cg.strokePath()
        }
        cg.restoreGState()
    }

    /// Like `text` but ends with an ellipsis when wider than `maxWidth` (returns the drawn width).
    @MainActor @discardableResult
    /// `clipped`: when not even an ellipsis fits, draw the whole line and let the caller's clip cut it (CSS `overflow: hidden`).
    static func truncated(_ cg: CGContext, _ s: String, _ kind: TextCache.Kind, x: CGFloat, top: CGFloat, box: CGFloat = 14, color: CGColor, maxWidth: CGFloat, strike: Bool = false, clipped: Bool = false) -> CGFloat {
        let l = TextCache.line(s, kind)
        if l.width <= maxWidth { return text(cg, s, kind, x: x, top: top, box: box, color: color, strike: strike) }
        let token = TextCache.line("\u{2026}", kind).width
        guard maxWidth > max(4, token), let cut = TextCache.truncated(s, kind, width: maxWidth) else {
            return clipped ? text(cg, s, kind, x: x, top: top, box: box, color: color, strike: strike) : 0
        }
        let cw = CGFloat(CTLineGetTypographicBounds(cut, nil, nil, nil))
        draw(cg, cut, width: cw, ascent: l.ascent, descent: l.descent, x: x, top: top, box: box, color: color, strike: strike)
        return cw
    }

    /// Wraps `s` to at most `maxLines` lines of `lineHeight` inside `width`; returns the number of lines drawn.
    @MainActor
    static func wrapped(_ cg: CGContext, _ s: String, _ kind: TextCache.Kind, x: CGFloat, top: CGFloat, width: CGFloat, maxLines: Int, lineHeight: CGFloat, color: CGColor, strike: Bool = false, hyphenate: Bool = false) -> Int {
        let l = TextCache.line(s, kind)
        if l.width <= width || maxLines == 1 { truncated(cg, s, kind, x: x, top: top, box: lineHeight, color: color, maxWidth: width, strike: strike, clipped: true); return 1 }
        let lines = TextCache.wrapped(s, kind, width: width, maxLines: maxLines, hyphenate: hyphenate)
        for (n, ln) in lines.enumerated() {
            let w = CGFloat(CTLineGetTypographicBounds(ln.line, nil, nil, nil))
            draw(cg, ln.line, width: w, ascent: ln.ascent, descent: ln.descent, x: x, top: top + CGFloat(n) * lineHeight, box: lineHeight, color: color, strike: strike)
        }
        return max(1, lines.count)
    }

    static func roundedPath(_ r: CGRect, _ radius: CGFloat) -> CGPath {
        let rad = max(0, min(radius, r.height / 2, r.width / 2))
        return CGPath(roundedRect: r, cornerWidth: rad, cornerHeight: rad, transform: nil)
    }

    /// A rounded rect whose left and/or right corners are square (all-day chips that continue past the visible range).
    static func chipPath(_ r: CGRect, _ radius: CGFloat, squareLeft: Bool, squareRight: Bool) -> CGPath {
        let rad = max(0, min(radius, r.height / 2))
        let p = CGMutablePath()
        let l = squareLeft ? 0 : rad, rr = squareRight ? 0 : rad
        p.move(to: CGPoint(x: r.minX + l, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - rr, y: r.minY))
        if rr > 0 { p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.maxY), radius: rr) } else { p.addLine(to: CGPoint(x: r.maxX, y: r.minY)) }
        if rr > 0 { p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY), radius: rr) } else { p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)) }
        if l > 0 { p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.minY), radius: l) } else { p.addLine(to: CGPoint(x: r.minX, y: r.maxY)) }
        if l > 0 { p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY), radius: l) } else { p.addLine(to: CGPoint(x: r.minX, y: r.minY)) }
        p.closeSubpath()
        return p
    }

    /// CoreGraphics forms of the ink tokens for the current appearance (from `InkRGB`, like `Theme`).
    struct Ink {
        let dark: Bool
        let bg, rail, bg1, bg2, bg3, fg, fg2, fg3, act, onAct, actWash, ring, hair, hair2, hover, live, pastTitle, liftShadow: CGColor
        /// Hour line, day divider, today column, hour labels.
        let hourLine, dayDivider, todayTint, hourLabel, onLive: CGColor
        // v2 names still used by the sidebar.
        var paper: CGColor { fg }
        var haze: CGColor { fg2 }
        var hazeDim: CGColor { fg3 }
        private init(build dark: Bool) {
            self.dark = dark
            let t = InkRGB.of(dark)
            fg = t.fg.cg; fg2 = t.fg2.cg; fg3 = t.fg3.cg
            bg = t.bg.cg; rail = t.rail.cg; bg1 = t.bg1.cg; bg2 = t.bg2.cg; bg3 = t.bg3.cg
            hourLine = t.grid.cg; dayDivider = t.gridV.cg; todayTint = t.todayTint.cg; hourLabel = t.hourLabel.cg; onLive = t.onLive.cg
            act = fg; onAct = bg
            actWash = fg.copy(alpha: 0.09) ?? fg
            ring = fg.copy(alpha: 0.82) ?? fg
            hair2 = t.hairStrong.cg
            hair = t.hair.cg
            hover = t.hover.cg
            live = t.live.cg
            // `.is-past .ev__t`: fg2 78 percent over the window colour.
            pastTitle = t.fg2.mixed(with: t.bg, 0.22).cg
            liftShadow = dark ? InkRGB.black.cg.copy(alpha: 0.45)! : InkRGB.paperShadow.cg.copy(alpha: 0.10)!
        }
        private static let darkInk = Ink(build: true)
        private static let lightInk = Ink(build: false)
        static func of(_ dark: Bool) -> Ink { dark ? darkInk : lightInk }
    }

    /// The 135 degree hatch of a maybe block (`repeating-linear-gradient(135deg, fillh 0 5px, transparent 5px 10px)` over the fill):
    /// the band at distance d = (x + y) / sqrt 2 from the top-left corner is `color` when d mod 10 < 5. One path, under the clip.
    static func stripes(_ cg: CGContext, _ r: CGRect, color: CGColor) {
        let w = Double(EventShape.hatch), step = 2 * w * 2.0.squareRoot(), band = w * 2.0.squareRoot(), h = r.height
        let p = CGMutablePath()
        var a = 0.0
        while a < r.width + h {
            let b = a + band
            p.move(to: CGPoint(x: r.minX + a, y: r.minY)); p.addLine(to: CGPoint(x: r.minX + b, y: r.minY))
            p.addLine(to: CGPoint(x: r.minX + b - h, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX + a - h, y: r.maxY)); p.closeSubpath()
            a += step
        }
        cg.addPath(p); cg.setFillColor(color); cg.fillPath()
    }

    /// The rings outside a block: cascaded (`.ev.stk`: `0 0 0 1px bg`) and selected (`0 0 0 1.5px bg, 0 0 0 3px bar`).
    static func rings(_ cg: CGContext, _ path: (CGFloat) -> CGPath, selected: Bool, cut: Bool, ink: Ink, ring: CGColor? = nil) {
        if selected {
            cg.addPath(path(-2.25)); cg.setStrokeColor(ring ?? ink.fg); cg.setLineWidth(1.5); cg.strokePath()
        }
        if selected {
            cg.addPath(path(-0.75)); cg.setStrokeColor(ink.bg); cg.setLineWidth(1.5); cg.strokePath()
        } else if cut {
            cg.addPath(path(-0.5)); cg.setStrokeColor(ink.bg); cg.setLineWidth(1); cg.strokePath()
        }
    }

    /// Line box of event titles (12 / 15.5); event times use `BlockText.timeLine` (11 / 14).
    static let lineHeight: CGFloat = CGFloat(BlockText.titleLine)

    /// The text plan of a placed block as it is drawn (the painter and the tours use the same call).
    static func plan(_ p: PlacedEvent, rect r: CGRect, style: EventStyle) -> BlockTextPlan {
        let minutes = max(p.endMinute, p.placement.drawEndMinute ?? 0) - p.startMinute
        // The part above the first block drawn over it, in points (the block spans `minutes`).
        let shown = p.placement.visibleMinutes.map { Double(r.height) * Double($0) / Double(max(minutes, 1)) }
        return BlockText.plan(height: Double(r.height), width: Double(r.width), minutes: minutes,
                              isShort: style.isShort, visibleHeight: shown, continuesFromPrevious: p.continuesFromPrevious)
    }

    /// The left edge of event text inside a block: the bar, then 6 pt (2 pt when thin). All-day chips start 1 pt further in.
    static func textInset(dark: Bool, thin: Bool = false) -> CGFloat { EventShape.bar(dark: dark) + (thin ? 2 : CGFloat(BlockText.padX)) }

    @MainActor
    static func draw(_ cg: CGContext, event p: PlacedEvent, rect r: CGRect, style: EventStyle, fmt: Fmt, dayView: Bool) {
        draw(cg, event: p.event, start: p.startMinute, end: p.endMinute, rect: r, style: style, fmt: fmt, dayView: dayView, plan: plan(p, rect: r, style: style))
    }

    /// One event block (mockup-v11 `.ev`, look R · R10): fill in its reply state, the flush bar, title and time as `BlockText.plan`
    /// lays them out. Rings: selected 1.5 pt bg + 1.5 pt bar outside with a soft shadow; a cascaded block (`over`) 1 pt bg.
    @MainActor
    static func draw(_ cg: CGContext, event e: CalendarEvent, start: Int, end: Int, rect r: CGRect, style: EventStyle, fmt: Fmt, dayView: Bool,
                     plan: BlockTextPlan? = nil) {
        let ink = Ink.of(style.isDark)
        let radius = Radius.event
        let shape = roundedPath(r, radius)
        let c = style.colors
        let plan = plan ?? BlockText.plan(height: Double(r.height), width: Double(r.width), minutes: end - start, isShort: style.isShort)
        cg.saveGState()
        defer { cg.restoreGState() }

        let selected = style.selected && !style.draft
        if selected {
            // `0 2px 6px rgba(0,0,0,.16)` under the rings.
            cg.saveGState()
            cg.setShadow(offset: CGSize(width: 0, height: 2), blur: 6, color: InkRGB.black.cg.copy(alpha: 0.16))
            cg.addPath(roundedPath(r.insetBy(dx: -3, dy: -3), radius + 3)); cg.setFillColor(ink.bg); cg.fillPath()
            cg.restoreGState()
        }
        // `.ev.stk.st-none` keeps only its inset outline: no window-coloured ring around an unanswered block.
        rings(cg, { roundedPath(r.insetBy(dx: $0, dy: $0), radius - $0) }, selected: selected, cut: style.over && c.outline == nil, ink: ink, ring: c.bar.cg)
        if style.draft {
            cg.addPath(shape); cg.setFillColor(ink.actWash); cg.fillPath()
            cg.saveGState()
            cg.addPath(roundedPath(r.insetBy(dx: 0.75, dy: 0.75), radius - 0.75))
            cg.setStrokeColor(ink.ring); cg.setLineWidth(1.5); cg.setLineDash(phase: 0, lengths: [4.5, 3]); cg.strokePath()
            cg.restoreGState()
        } else {
            cg.addPath(shape); cg.setFillColor(c.fill.cg); cg.fillPath()
        }
        cg.addPath(shape); cg.clip()
        let barW = EventShape.bar(dark: style.isDark)
        if !style.draft {
            if let h = c.stripe { stripes(cg, r, color: h.cg) }
            if let o = c.outline {
                cg.addPath(roundedPath(r.insetBy(dx: 0.5, dy: 0.5), radius - 0.5)); cg.setStrokeColor(o.cg); cg.setLineWidth(1); cg.strokePath()
            } else {
                // The bar: flush left, full height, clipped by the block's corners (`.ev::before { left 0; top 0; bottom 0 }`).
                cg.setFillColor(c.bar.cg.copy(alpha: c.barAlpha) ?? c.bar.cg); cg.fill(CGRect(x: r.minX, y: r.minY, width: barW, height: r.height))
            }
        }

        if style.unsent && r.width >= 20 {
            cg.addEllipse(in: CGRect(x: r.maxX - 10, y: r.minY + 4, width: 6, height: 6)); cg.setFillColor(ink.fg); cg.fillPath()
        }

        // Text.
        let title = e.title.isEmpty ? (style.draft || e.id.isEmpty ? "New event" : "(No title)") : e.title
        let titleColor = style.draft ? ink.fg : c.title.cg, timeColor = style.draft ? ink.fg2 : c.time.cg
        let strike = c.strike && !style.draft
        let x = r.minX + textInset(dark: style.isDark, thin: plan.thin)
        let right = r.maxX - (plan.thin ? 2 : CGFloat(BlockText.padX))
        let w = max(1, right - x)
        let kind: TextCache.Kind = plan.thin ? .titleSmall : .title
        let timeText: String? = switch plan.time {
        case .range: TextCache.range(fmt, start, end)
        case .start: TextCache.time(fmt, minutes: start)
        case .until: "\u{2192} " + TextCache.time(fmt, minutes: end)
        case .none: nil
        }
        if plan.narrow {
            // `.ev.narrow .t` / `.ev.squeezed .t`: one line, cut at the content edge (no ellipsis), no time.
            let box = plan.lines == .one ? CGFloat(BlockText.oneLineBox(height: Double(r.height))) : lineHeight
            let top = plan.lines == .one && plan.centered ? r.minY + (r.height - box) / 2 : r.minY + CGFloat(BlockText.padTop)
            cg.saveGState(); cg.clip(to: CGRect(x: x, y: r.minY, width: w, height: r.height))
            text(cg, title, kind, x: x, top: top, box: box, color: titleColor, strike: strike)
            cg.restoreGState()
        } else if plan.lines == .one {
            // `.ev.one`: title and time share one line box; the box shrinks to a short block, which centres it.
            let box = CGFloat(BlockText.oneLineBox(height: Double(r.height)))
            let top = plan.centered ? r.minY + (r.height - box) / 2 : r.minY + CGFloat(BlockText.padTop)
            let tw = timeText.map { TextCache.line($0, .time).width } ?? 0
            let gap: CGFloat = 5
            let titleMax = max(1, w - (tw > 0 ? tw + gap : 0))
            let drawn = truncated(cg, title, kind, x: x, top: top, box: box, color: titleColor, maxWidth: titleMax, strike: strike, clipped: true)
            if let t = timeText { text(cg, t, .time, x: x + drawn + gap, top: top, box: box, color: timeColor, strike: strike) }
        } else {
            let top = r.minY + CGFloat(BlockText.padTop)
            let lines = wrapped(cg, title, kind, x: x, top: top, width: w, maxLines: plan.maxTitleLines, lineHeight: lineHeight, color: titleColor,
                                strike: strike, hyphenate: plan.hyphenate)
            let y = top + CGFloat(lines) * lineHeight + CGFloat(BlockText.timeGap)
            if let t = timeText { truncated(cg, t, .time, x: x, top: y, box: CGFloat(BlockText.timeLine), color: timeColor, maxWidth: w, strike: strike) }
        }
    }
}

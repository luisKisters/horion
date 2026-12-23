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
    static func text(_ cg: CGContext, _ s: String, _ kind: TextCache.Kind, x: CGFloat, top: CGFloat, box: CGFloat = 14, color: CGColor, strike: Bool = false) -> CGFloat {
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

    /// CoreGraphics forms of the tokens for one look (from `InkRGB`, like `Theme`).
    struct Ink {
        let bg, bg3, fg, fg2, fg3, act, onAct, actWash, ring, hair, hover, live, onLive, hourLine, todayTint, hourLabel: CGColor
        /// Where a month begins.
        let monthLine: CGColor
        private init(_ t: InkRGB) {
            bg = t.sheet.cg; bg3 = t.chip.cg
            fg = t.fg.cg; fg2 = t.fg2.cg; fg3 = t.fg3.cg; hourLabel = fg2
            hair = t.hair.cg; hourLine = hair; todayTint = t.todayTint.cg
            hover = t.hover.cg; live = t.live.cg; onLive = t.onLive.cg
            act = fg; onAct = bg
            monthLine = fg3.copy(alpha: 0.6) ?? fg3
            actWash = fg.copy(alpha: 0.09) ?? fg
            ring = fg.copy(alpha: 0.82) ?? fg
        }
        private static let darkInk = Ink(.of(true, strong: false)), lightInk = Ink(.of(false, strong: false))
        private static let darkStrong = Ink(.of(true, strong: true)), lightStrong = Ink(.of(false, strong: true))
        static func of(_ dark: Bool) -> Ink { InkRGB.strongContrast ? (dark ? darkStrong : lightStrong) : dark ? darkInk : lightInk }
    }

    /// The 135 degree hatch of a maybe block (5 pt on, 5 pt off, over the fill):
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

    /// Line box of event titles (12 / 15.5); event times use `BlockText.timeLine` (11 / 14).
    static let lineHeight: CGFloat = CGFloat(BlockText.titleLine)

    /// The part of a placed block its text may use: left of a block beside the title, above the first block drawn over it.
    /// A selected block is on top of both (a new event is see-through, so it keeps clear of them too).
    static func textRect(_ p: PlacedEvent, rect r: CGRect, style: EventStyle) -> CGRect {
        var t = r
        guard !style.selected || style.draft else { return t }
        if let right = p.placement.textRight, p.placement.width > 0 {
            let column = (Double(r.width) + GridGeometry.gapRight) / p.placement.width
            t.size.width = min(r.width, CGFloat((right - p.placement.left) * column))
        }
        if let shown = p.placement.visibleMinutes {
            let minutes = max(p.endMinute, p.placement.drawEndMinute ?? 0) - p.startMinute
            t.size.height = min(r.height, r.height * CGFloat(shown) / CGFloat(max(minutes, 1)))
        }
        return t
    }

    /// The text plan of a placed block as it is drawn; `r` is its `textRect`.
    static func plan(_ p: PlacedEvent, rect r: CGRect, style: EventStyle, fmt: Fmt) -> BlockTextPlan {
        BlockText.plan(height: Double(r.height), width: Double(r.width), isShort: style.isShort, continuesFromPrevious: p.continuesFromPrevious, use24h: fmt.use24h)
    }

    /// Space left and right of the text inside a block.
    static func textInset(width: CGFloat) -> CGFloat { CGFloat(BlockText.padX(width: Double(width))) }

    @MainActor
    static func draw(_ cg: CGContext, event p: PlacedEvent, rect r: CGRect, style: EventStyle, fmt: Fmt) {
        let t = textRect(p, rect: r, style: style)
        draw(cg, event: p.event, start: p.startMinute, end: p.endMinute, rect: r, style: style, fmt: fmt, plan: plan(p, rect: t, style: style, fmt: fmt), textIn: t)
    }

    /// One event block: its fill (solid when selected), title and time as `BlockText.plan` lays them out. A block that lies on
    /// another one is cut out of it by 1.5 pt in the sheet colour.
    @MainActor
    static func draw(_ cg: CGContext, event e: CalendarEvent, start: Int, end: Int, rect r: CGRect, style: EventStyle, fmt: Fmt,
                     plan: BlockTextPlan? = nil, textIn: CGRect? = nil) {
        let ink = Ink.of(style.isDark)
        let radius = Radius.event
        let shape = roundedPath(r, radius)
        let c = style.colors
        let plan = plan ?? BlockText.plan(height: Double(r.height), width: Double(r.width), isShort: style.isShort, use24h: fmt.use24h)
        cg.saveGState()
        defer { cg.restoreGState() }

        if style.over && !style.selected {
            cg.addPath(roundedPath(r.insetBy(dx: -0.75, dy: -0.75), radius + 0.75)); cg.setStrokeColor(ink.bg); cg.setLineWidth(1.5); cg.strokePath()
        }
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
        if !style.draft {
            if let h = c.stripe { stripes(cg, r, color: h.cg) }
            if let o = c.outline {
                cg.addPath(roundedPath(r.insetBy(dx: 0.5, dy: 0.5), radius - 0.5)); cg.setStrokeColor(o.cg); cg.setLineWidth(1); cg.strokePath()
            }
        }

        if style.unsent && r.width >= 20 {
            cg.addEllipse(in: CGRect(x: r.maxX - 10, y: r.minY + 4, width: 6, height: 6)); cg.setFillColor(style.draft ? ink.fg : c.title.cg); cg.fillPath()
        }

        // Text.
        let title = e.title.isEmpty ? (style.draft || e.id.isEmpty ? "New event" : "(No title)") : e.title
        let titleColor = style.draft ? ink.fg : c.title.cg, timeColor = style.draft ? ink.fg2 : c.time.cg
        let strike = c.strike && !style.draft
        let room = textIn ?? r
        let x = room.minX + textInset(width: room.width)
        let dot: CGFloat = style.unsent && r.width >= 20 && room.maxX > r.maxX - 12 ? 6 : 0      // the text ends before the "not sent" dot
        let w = max(1, room.width - 2 * textInset(width: room.width) - dot)
        let kind: TextCache.Kind = plan.thin ? .titleSmall : .title
        let timeText: String? = switch plan.time {
        case .range: TextCache.range(fmt, start, end)
        case .start: TextCache.time(fmt, minutes: start)
        case .until: "\u{2192} " + TextCache.time(fmt, minutes: end)
        case .none: nil
        }
        if plan.lines == .one {
            // `.ev.one`: title and time share one line box; the box shrinks to a short block, which centres it.
            let box = CGFloat(BlockText.oneLineBox(height: Double(room.height)))
            let top = plan.centered ? r.minY + (room.height - box) / 2 : r.minY + CGFloat(BlockText.padTop)
            let tw = timeText.map { TextCache.line($0, .time).width } ?? 0
            let gap: CGFloat = 5
            let titleMax = max(1, w - (tw > 0 ? tw + gap : 0))
            let drawn = truncated(cg, title, kind, x: x, top: top, box: box, color: titleColor, maxWidth: titleMax, strike: strike, clipped: true)
            if let t = timeText { text(cg, t, .time, x: x + drawn + gap, top: top, box: box, color: timeColor, strike: strike) }
        } else {
            let top = r.minY + CGFloat(BlockText.padTop)
            let lines = wrapped(cg, title, kind, x: x, top: top, width: w, maxLines: plan.titleLinesWithoutTime, lineHeight: lineHeight, color: titleColor,
                                strike: strike, hyphenate: plan.hyphenate)
            let y = top + CGFloat(lines) * lineHeight
            if let t = timeText, lines <= plan.maxTitleLines { truncated(cg, t, .time, x: x, top: y, box: CGFloat(BlockText.timeLine), color: timeColor, maxWidth: w, strike: strike) }
        }
    }
}

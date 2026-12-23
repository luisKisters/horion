import Testing
import Foundation
import AppKit
import HorionKit
@testable import Horion

/// The look (design/design-system/foundations.md): every text is readable on every surface it is drawn on, in both looks.
@MainActor
@Suite("Look: contrast and event states")
struct LookTests {
    /// Calendar colours of every hue, the greys, and the demo calendars.
    static let hexes = stride(from: 0.0, to: 360, by: 15).map { ColorMath.fromOklch(0.65, 0.15, $0 * .pi / 180).hex } + ["#888888", "#B9B9B9", "#000000", "#FFFFFF", "#8E9AAF", "#F2C94C", "#E5674F"]

    private func check(_ what: String, _ text: RGB, _ ground: RGB, _ least: Double, _ dark: Bool) {
        let r = ColorMath.contrast(text, ground)
        #expect(r >= least, "\(dark ? "Dark" : "Light") \(what): \(text.hex) on \(ground.hex) is \(String(format: "%.2f", r)):1")
    }

    @Test(arguments: [true, false]) func everyTextIsReadableOnItsSurface(dark: Bool) {
        let t = InkRGB.of(dark)
        let grounds: [(String, RGB)] = [("window", t.window), ("sheet", t.sheet), ("raised", t.raised), ("group", t.group), ("today", t.todayTint), ("hover", t.hover), ("hoverWindow", t.hoverWindow),
                                        ("hoverRaised", t.hoverRaised), ("selected", t.selected), ("selectedRaised", t.selectedRaised), ("selectedHover", t.selectedHover)]
        for (n, g) in grounds { for (i, f) in [t.fg, t.fg2, t.fg3].enumerated() { check("text \(i + 1) on \(n)", f, g, 4.5, dark) } }
        for (n, g) in grounds.prefix(4) {
            for (m, c) in [("live", t.live), ("ok", t.ok), ("warn", t.warn), ("danger", t.danger)] { check("\(m) on \(n)", c, g, 4.5, dark) }
            check("focus ring on \(n)", t.focus, g, 3, dark)
        }
        for (m, c) in [("ok", t.ok), ("warn", t.warn), ("danger", t.danger)] { check("\(m) mark on a hovered guest", c, t.hoverWindow, 3, dark) }
        check("danger on a hovered menu row", t.danger, t.hoverRaised, 4.5, dark)
        check("chosen segment", t.fg, t.thumb, 4.5, dark)
        check("chip", t.fg, t.hairStrong, 4.5, dark)
        check("now pill", t.onLive, t.live, 4.5, dark)
        check("today's date", t.sheet, t.fg, 4.5, dark)
        for b in [t.button, t.buttonHover, t.buttonRaised, t.buttonRaisedHover] { check("neutral button", t.fg, b, 4.5, dark) }
        for b in [t.keyTop, t.keyBottom, t.keyHover] {
            check("primary button", t.onKey, b, 4.5, dark)
            // The keycap on it: 75 % of the label on a 10 % tint of it.
            check("primary button's keycap", b.mixed(with: t.onKey, 0.75), b.mixed(with: t.onKey, 0.1), 4.5, dark)
        }
        for b in [InkRGB.dangerFill, InkRGB.dangerHover] { check("Delete button", InkRGB.white, b, 4.5, dark) }
    }

    /// "Increase contrast" of macOS: secondary text 7:1, the edges of what is raised 3:1.
    @Test(arguments: [true, false]) func increaseContrastMakesTextAndEdgesStronger(dark: Bool) {
        let t = InkRGB.of(dark, strong: true), usual = InkRGB.of(dark, strong: false)
        for (n, g) in [("window", t.window), ("sheet", t.sheet), ("raised", t.raised), ("group", t.group), ("selected", t.selected), ("chip", t.chip)] {
            for f in [t.fg, t.fg2] { check("strong text on \(n)", f, g, 7, dark) }
            if n != "chip" { check("strong text 3 on \(n)", t.fg3, g, 7, dark) }
        }
        for g in [t.window, t.sheet, t.raised] { check("strong edge", t.hairStrong, g, 3, dark) }
        #expect(ColorMath.contrast(t.hair, t.sheet) > 1.4 * ColorMath.contrast(usual.hair, usual.sheet))
    }

    /// Every time of both clocks fits where it is drawn.
    @Test(arguments: [true, false]) func everyTimeFitsItsColumn(use24h: Bool) {
        let fmt = Fmt(math: DemoDataV4.math, use24h: use24h)
        func width(_ s: String, _ size: CGFloat, _ weight: Int = 400) -> CGFloat {
            NSAttributedString(string: s, attributes: [.font: Typeface.ctFont(size, weight: weight, tabular: true)]).size().width
        }
        for m in stride(from: 0, to: 1440, by: 5) {
            #expect(width(fmt.time(minutes: m), 11) <= fmt.timeColumn)
            #expect(width(fmt.time(minutes: m), 12) <= PanelMenuLayer.width(.startTime, use24h: use24h) - 2 * (Space.xs + Space.s))
            // the now pill: 5 either side, 4 from the days
            #expect(width(fmt.gutter(minutes: m), 11, 600) + 10 <= Dim.hourGutter - 4, "\(fmt.gutter(minutes: m))")
        }
        #expect(width("all day", 11) <= fmt.timeColumn)
        // an event block shows its range only where all of it fits
        for w in stride(from: 44.0, to: 200, by: 1) where BlockText.plan(height: 60, width: w, use24h: use24h).time == .range {
            #expect(width(fmt.time(minutes: 630) + "\u{2013}" + fmt.time(minutes: 750), 11) <= w - 2 * BlockText.padX(width: w), "\(w)")
        }
        #expect(Fmt(math: DemoDataV4.math, use24h: false).gutter(minutes: 0) == "12 AM" && Fmt(math: DemoDataV4.math, use24h: false).gutter(minutes: 13 * 60 + 5) == "1:05")
    }

    @Test(arguments: [true, false]) func everyEventStateIsReadableInEveryHue(dark: Bool) {
        let t = InkRGB.of(dark)
        for hex in Self.hexes {
            let p = Palettes.palette(barHex: hex, fillHex: nil, dark: dark)
            for reply in [EventReply.accepted, .maybe, .notAnswered, .declined] {
                for (past, selected, hovered) in [(false, false, false), (true, false, false), (false, true, false), (true, true, false), (false, false, true)] {
                    var s = EventStyle(palette: p, past: past, selected: selected, overlapping: false)
                    s.reply = reply; s.hovered = hovered; s.isDark = dark
                    let c = s.colors, what = "\(hex) \(reply) past \(past) selected \(selected) hover \(hovered)"
                    for g in [c.fill] + (c.stripe.map { [$0] } ?? []) { check("title " + what, c.title, g, 4.5, dark); check("time " + what, c.time, g, 4.5, dark) }
                }
            }
            for g in [t.window, t.sheet, t.raised] { check("dot \(hex)", p.mark, g, 3, dark) }
            check("selected block \(hex)", p.solid, t.sheet, 3, dark)
        }
    }

    /// A selected block is the one loud thing: the solid colour, whatever its reply, and past or not.
    @Test func statesPickTheirColours() {
        let p = Palettes.palette(barHex: "#5B8DEF", fillHex: nil, dark: true), ink = InkRGB.dark
        func colors(_ r: EventReply, past: Bool = false, selected: Bool = false, hovered: Bool = false) -> BlockColors {
            var s = EventStyle(palette: p, past: past, selected: selected, overlapping: false)
            s.reply = r; s.hovered = hovered
            return s.colors
        }
        for r in [EventReply.accepted, .maybe, .notAnswered, .declined] {
            let c = colors(r, past: true, selected: true)
            #expect(c.fill == p.solid && c.title == p.onSolid && c.stripe == nil && c.outline == nil && c.strike == (r == .declined))
        }
        #expect(colors(.accepted).fill == p.fill && colors(.accepted, hovered: true).fill == p.hover && colors(.accepted, past: true).fill == p.past)
        #expect(colors(.maybe).stripe == p.hatch && colors(.maybe, past: true).stripe == nil)
        #expect(colors(.notAnswered).fill == ink.sheet && colors(.notAnswered).outline == p.solid)
        #expect(colors(.declined).fill == ink.sheet && colors(.declined).outline == p.edge && colors(.declined).title == ink.fg3)
    }

    @Test func aGreyCalendarStaysGreyAndAnEventColourWins() {
        let grey = Palettes.palette(barHex: "#888888", fillHex: nil, dark: true)
        #expect(ColorMath.oklch(grey.fill).C < 0.015 && ColorMath.oklch(grey.solid).C < 0.02)
        #expect(Palettes.palette(barHex: "#5B8DEF", fillHex: "#5FB97E", dark: true) == Palettes.palette(barHex: "#5FB97E", fillHex: nil, dark: true))
    }

    @Test func fixtureRepliesMapToStates() {
        let m = makeModelV4()
        func reply(_ id: String) -> EventReply { EventReply(m.event(id: "v4.\(id)")!) }
        #expect(reply("w5") == .notAnswered && reply("w3") == .declined && reply("w2") == .maybe && reply("w1") == .accepted)
        #expect(reply("wg") == .accepted)              // Sam organises Flat dinner
    }

    /// A shape inside another with a gap keeps parallel corners.
    @Test func nestedCornersAreConcentric() {
        #expect(Radius.sheet == Radius.window - Dim.sheetGap && Radius.inner == Radius.surface - Space.xs && Radius.small == Radius.control - 2)
        #expect(Dim.segment + 4 == Dim.button)
    }

    // MARK: The painted block

    /// Paints one block at 1x at (10, 10) and returns a pixel reader (top-left origin).
    func paint(_ hex: String, _ reply: EventReply, selected: Bool = false, size: CGSize = CGSize(width: 113, height: 75)) -> (EventStyle, (Int, Int) -> String) {
        var s = EventStyle(palette: Palettes.palette(barHex: hex, fillHex: nil, dark: true), past: false, selected: selected, overlapping: false)
        s.reply = reply
        let w = Int(size.width) + 20, h = Int(size.height) + 20
        let cg = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                           bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        cg.translateBy(x: 0, y: CGFloat(h)); cg.scaleBy(x: 1, y: -1)
        cg.setFillColor(InkRGB.dark.sheet.cg); cg.fill(CGRect(x: 0, y: 0, width: w, height: h))
        let math = DemoDataV4.math, day = math.date(year: 2026, month: 11, day: 4)
        let e = CalendarEvent(id: "t", calendarID: "c", title: "Block", start: math.date(on: day, minutes: 600), end: math.date(on: day, minutes: 660))
        EventPainter.draw(cg, event: e, start: 600, end: 660, rect: CGRect(x: 10, y: 10, width: size.width, height: size.height), style: s, fmt: Fmt(math: math))
        let data = cg.data!.assumingMemoryBound(to: UInt8.self)
        return (s, { x, y in withExtendedLifetime(cg) { let o = (y * w + x) * 4; return String(format: "#%02X%02X%02X", data[o], data[o + 1], data[o + 2]) } })
    }

    @Test func aBlockIsOneFillUpToItsEdges() {
        for selected in [false, true] {
            let (s, px) = paint("#A9A6F5", .accepted, selected: selected)
            for x in [10, 14, 122] { #expect(px(x, 60) == s.colors.fill.hex, "x \(x)") }
            #expect(px(8, 60) == InkRGB.dark.sheet.hex && px(124, 60) == InkRGB.dark.sheet.hex, "no ring around it")
        }
    }

    @Test func aMaybeBlockIsHatchedAndAnUnansweredOneIsHollow() {
        let (s, px) = paint("#5B8DEF", .maybe)
        // d = ((x − 10) + (y − 10)) / √2 from the top-left corner: d mod 10 < 5 is the hatch.
        #expect(px(34, 60) == s.colors.stripe!.hex && px(41, 60) == s.colors.fill.hex && px(48, 60) == s.colors.stripe!.hex)
        let (n, hollow) = paint("#E9B949", .notAnswered)
        #expect(hollow(10, 60) == n.colors.outline!.hex && hollow(12, 60) == InkRGB.dark.sheet.hex)
    }

    @Test func titlesBreakAtSpacesFirstAndLongWordsHyphenate() {
        let w = TextCache.line("interviews", .title).width + 1
        #expect(TextCache.wrapTexts("Research interviews", .title, width: w, maxLines: 2, hyphenate: true) == ["Research", "interviews"])
        let narrow = TextCache.line("Confer-", .title).width + 1
        let lines = TextCache.wrapTexts("Conference", .title, width: narrow, maxLines: 2, hyphenate: true)
        #expect(lines.count == 2 && lines[0].hasSuffix("-"), "\(lines)")
    }
}

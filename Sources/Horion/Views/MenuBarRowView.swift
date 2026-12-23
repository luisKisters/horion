import AppKit
import SwiftUI
import HorionKit

// How the menu bar draws: the rows of its menu, the events' dots and the ring glyph. The menu itself is `MenuBarController`.

/// An event row or a fold row of the menu, drawn like a native item: calendar bar, start time, title cut at 220 pt,
/// and a grey camera or people icon when the row has a menu. A fold row shows its count and an arrow.
final class MenuBarRowView: NSView {
    enum Content { case event(MenuBarMenuModel.Row), fold(title: String, detail: String?) }

    static let font = NSFont.menuFont(ofSize: 0)
    static let timeFont = NSFont.monospacedDigitSystemFont(ofSize: font.pointSize, weight: .regular)
    static let smallFont = NSFont.monospacedDigitSystemFont(ofSize: font.pointSize - 1, weight: .regular)
    /// Titles longer than this end in an ellipsis (design/menubar-v2: "Where long titles are cut").
    static let maxTitle: CGFloat = 220
    /// The menu's highlight inset and the text start, matching the native items around the rows.
    static let inset: CGFloat = 5, dotX: CGFloat = 14, timeX: CGFloat = 30, trailing: CGFloat = 14
    private static let timeWidth24 = max(width("all day", timeFont), width("00:00", timeFont)), timeWidth12 = max(timeWidth24, width("12:00 PM", timeFont))
    static func timeWidth(_ use24h: Bool) -> CGFloat { use24h ? timeWidth24 : timeWidth12 }
    static func titleX(_ use24h: Bool) -> CGFloat { timeX + timeWidth(use24h) + 8 }

    let content: Content
    let use24h: Bool
    var onClick: (() -> Void)?
    /// The Join pill on a row of today with a call (design/mockup-v4 "Call logo and Join"); clicking it joins.
    var onJoin: (() -> Void)?
    private let logo: NSImage?
    private var pill: NSRect = .zero

    static let pillFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
    static let pillHeight: CGFloat = 18, logoSize: CGFloat = 13
    static var pillWidth: CGFloat { 7 + logoSize + 4 + width("Join", pillFont) + 8 }

    init(content: Content, width: CGFloat, use24h: Bool) {
        self.content = content; self.use24h = use24h
        if case .event(let r) = content, r.join, let call = r.call {
            let render = ImageRenderer(content: CallLogo(kind: call.kind, size: Self.logoSize, glyphColor: .black))
            render.scale = NSScreen.main?.backingScaleFactor ?? 2
            logo = render.nsImage
        } else { logo = nil }
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: MenuBarMenu.rowHeight))
        autoresizingMask = [.width]
        setAccessibilityElement(true)
        setAccessibilityRole(.menuItem)
        switch content {
        case .event(let r): setAccessibilityLabel("\(r.start), \(r.title)")
        case .fold(let t, let d): setAccessibilityLabel([t, d].compactMap { $0 }.joined(separator: ", "))
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    static func width(_ s: String, _ f: NSFont) -> CGFloat { ceil((s as NSString).size(withAttributes: [.font: f]).width) }

    /// One width for every row of a menu: the widest title (cut at `maxTitle`) plus its icon.
    static func width(for lines: [MenuBarLine], use24h: Bool) -> CGFloat {
        let widest = lines.map { l -> CGFloat in
            switch l {
            case .row(let r): return min(width(r.title, font), maxTitle) + (r.join && r.call != nil ? 12 + pillWidth : r.hint == nil ? 0 : 6 + 15) + chevronWidth + chevronGap
            case .fold(let t, let d, _): return width(t, font) - (timeWidth(use24h) + 8) + (d.map { 24 + width($0, smallFont) } ?? 0) + 20
            default: return 0
            }
        }.max() ?? 0
        return ceil(titleX(use24h) + max(widest, 120) + trailing)
    }

    /// The submenu arrow at the right edge, like a native item with a submenu. Returns its width.
    private func drawChevron(_ c: NSColor, mid: CGFloat) -> CGFloat {
        guard let chev = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))?.tinted(c) else { return 0 }
        chev.draw(in: NSRect(x: bounds.width - Self.trailing - chev.size.width, y: mid - chev.size.height / 2, width: chev.size.width, height: chev.size.height))
        return chev.size.width
    }
    static let chevronWidth: CGFloat = 8, chevronGap: CGFloat = 10

    override var isFlipped: Bool { true }
    override func mouseUp(with event: NSEvent) {
        guard case .event = content else { return }
        if logo != nil, pill.insetBy(dx: -3, dy: -2).contains(convert(event.locationInWindow, from: nil)) { onJoin?() } else { onClick?() }
    }

    override func draw(_ dirty: NSRect) {
        let hl = enclosingMenuItem?.isHighlighted == true
        if hl {
            NSColor.selectedContentBackgroundColor.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: Self.inset, dy: 0), xRadius: 5, yRadius: 5).fill()
        }
        let on = NSColor.selectedMenuItemTextColor
        let fg = hl ? on : NSColor.labelColor, dim = hl ? on.withAlphaComponent(0.86) : NSColor.secondaryLabelColor
        let mid = bounds.midY
        func text(_ s: String, _ f: NSFont, _ c: NSColor, x: CGFloat, maxWidth: CGFloat = .greatestFiniteMagnitude) -> CGFloat {
            let p = NSMutableParagraphStyle(); p.lineBreakMode = .byTruncatingTail
            let a = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: c, .paragraphStyle: p])
            let w = min(ceil(a.size().width), maxWidth), h = ceil(a.size().height)
            a.draw(with: NSRect(x: x, y: mid - h / 2, width: w, height: h), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            return w
        }
        switch content {
        case .event(let r):
            let dot = NSRect(x: Self.dotX, y: mid - Dim.dot / 2, width: Dim.dot, height: Dim.dot)
            MenuBarArt.drawDot(in: dot, color: hl ? on : MenuBarArt.calendar(r.colorHex), second: hl ? nil : r.secondColorHex.map(MenuBarArt.calendar), tentative: r.tentative)
            _ = text(r.start, Self.timeFont, dim, x: Self.timeX)
            let joins = logo != nil
            let right = bounds.width - Self.trailing - drawChevron(dim, mid: mid) - Self.chevronGap
            let titleX = Self.titleX(use24h), room = right - titleX - (joins ? 12 + Self.pillWidth : r.hint == nil ? 0 : 21)
            let w = text(r.title, Self.font, fg, x: titleX, maxWidth: min(Self.maxTitle, room))
            if let logo {
                pill = NSRect(x: right - Self.pillWidth, y: mid - Self.pillHeight / 2, width: Self.pillWidth, height: Self.pillHeight)
                NSColor.white.withAlphaComponent(hl ? 1 : 0.92).setFill()
                NSBezierPath(roundedRect: pill, xRadius: Radius.small, yRadius: Radius.small).fill()
                logo.draw(in: NSRect(x: pill.minX + 7, y: mid - logo.size.height / 2, width: logo.size.width, height: logo.size.height))
                let a = NSAttributedString(string: "Join", attributes: [.font: Self.pillFont, .foregroundColor: NSColor.black])
                let h = ceil(a.size().height)
                a.draw(at: NSPoint(x: pill.minX + 7 + Self.logoSize + 4, y: mid - h / 2))
            } else if let hint = r.hint, let img = NSImage(systemSymbolName: hint == .call ? "video" : "person.2", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 10, weight: .regular)) {
                let tinted = img.tinted(dim)
                tinted.draw(in: NSRect(x: titleX + w + 6, y: mid - tinted.size.height / 2, width: tinted.size.width, height: tinted.size.height))
            }
        case .fold(let title, let detail):
            _ = text(title, Self.font, detail == nil ? dim : fg, x: Self.timeX)
            let x = bounds.width - Self.trailing - drawChevron(dim, mid: mid)
            if let detail {
                let w = Self.width(detail, Self.smallFont)
                _ = text(detail, Self.smallFont, dim, x: x - 8 - w)
            }
        }
    }
}

private extension NSImage {
    func tinted(_ c: NSColor) -> NSImage {
        let img = NSImage(size: size, flipped: false) { r in
            self.draw(in: r)
            c.set()
            r.fill(using: .sourceAtop)
            return true
        }
        return img
    }
}

/// Images for the item and the rows: the event's dot (a ring when tentative) and the ring glyph.
enum MenuBarArt {
    /// The ring glyph's red dot when an event is close (menubar.html #FF6B61). Text is never red.
    static let soon = NSColor(srgbRed: 1, green: 0x6B / 255, blue: 0x61 / 255, alpha: 1)

    /// A calendar's colour, resolved for the appearance the menu bar or its menu draws in.
    static func calendar(_ hex: String) -> NSColor {
        NSColor(name: nil) { ap in NSColor(Palettes.cc(hex, dark: ap.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua).color) }
    }

    static func dot(color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: Dim.dot, height: Dim.dot), flipped: true) { r in drawDot(in: r, color: color, second: nil, tentative: false); return true }
    }

    /// The calendar's dot: a ring when tentative; two halves in two colours when the event is in two calendars.
    static func drawDot(in r: NSRect, color: NSColor, second: NSColor?, tentative: Bool) {
        NSGraphicsContext.saveGraphicsState()
        color.set()
        if tentative {
            let ring = NSBezierPath(ovalIn: r.insetBy(dx: 0.75, dy: 0.75))
            ring.lineWidth = 1.5
            ring.stroke()
        } else {
            NSBezierPath(ovalIn: r).addClip()
            r.fill()
            if let second {
                second.setFill()
                NSRect(x: r.midX, y: r.minY, width: r.width / 2, height: r.height).fill()
            }
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    /// The app's ring with its dot (design/icon/menubar.svg). A template image, unless the dot is red.
    static func glyph(soon: Bool) -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            let k: CGFloat = 18 / 1024
            let ink = soon ? NSColor.labelColor : NSColor.black
            NSGraphicsContext.saveGraphicsState()
            let clip = NSBezierPath(rect: NSRect(x: 0, y: 0, width: 18, height: 18))
            clip.appendOval(in: NSRect(x: (753 - 190) * k, y: (271 - 190) * k, width: 380 * k, height: 380 * k))
            clip.windingRule = .evenOdd
            clip.addClip()
            let ring = NSBezierPath(ovalIn: NSRect(x: (512 - 360) * k, y: (512 - 360) * k, width: 720 * k, height: 720 * k))
            ring.lineWidth = 112 * k
            ink.setStroke()
            ring.stroke()
            NSGraphicsContext.restoreGraphicsState()
            (soon ? Self.soon : ink).setFill()
            NSBezierPath(ovalIn: NSRect(x: (753 - 125) * k, y: (271 - 125) * k, width: 250 * k, height: 250 * k)).fill()
            return true
        }
        img.isTemplate = !soon
        return img
    }
}

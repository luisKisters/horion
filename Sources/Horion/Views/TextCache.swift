import AppKit
import CoreText
import HorionKit

/// Cached CoreText lines. Colors come from the graphics context, so one line serves every appearance and state.
@MainActor
enum TextCache {
    enum Kind: Int {
        case title, titleMedium, titleSmall, time, hour, hourBold, header, headerLight, headerToday, headerNum, headerNumToday, headerPast, allDayLabel, more, monthTitle, monthNum, monthNumToday, micro, dayNum
    }
    struct Key: Hashable { var text: String; var kind: Int }
    private static var lines: [Key: (CTLine, CGFloat, CGFloat, CGFloat)] = [:]   // line, width, ascent, descent

    static func font(_ k: Kind) -> CTFont {
        // Geist throughout (v11); sizes are the type tokens.
        func f(_ size: CGFloat, _ w: Int, _ tab: Bool = false) -> CTFont { Typeface.ctFont(size, weight: w, tabular: tab) }
        switch k {
        case .title: return f(TypeSize.event, 500)
        case .titleMedium: return f(TypeSize.event, 500)
        case .titleSmall: return f(TypeSize.small, 500)            // `.ev.thin .t`
        case .time: return f(TypeSize.small, 400, true)
        case .hour: return f(TypeSize.small, 400, true)
        case .hourBold: return f(TypeSize.small, 600, true)          // the now pill (11 / 600 on live red)
        // Day header: weekday 12 / 500 fg3 (400 in Paper), date 12 / 500, today's date 12 / 600 (the only 600 in the grid).
        case .header: return f(TypeSize.text, 500)
        case .headerLight: return f(TypeSize.text, 400)
        case .headerToday: return f(TypeSize.text, 500)
        case .headerNum: return f(TypeSize.text, 500, true)
        case .headerNumToday: return f(TypeSize.text, 600, true)
        case .headerPast: return f(TypeSize.text, 500, true)
        case .allDayLabel: return f(TypeSize.small, 400)
        case .more: return f(TypeSize.small, 400, true)
        case .monthTitle: return f(TypeSize.small, 400)
        case .monthNum: return f(TypeSize.small, 500, true)
        case .monthNumToday: return f(TypeSize.small, 600, true)
        case .micro: return f(TypeSize.small, 500)
        case .dayNum: return f(TypeSize.small, 500, true)
        }
    }

    private static var cuts: [Key: CTLine] = [:]
    private static var wraps: [Key: [(CTLine, CGFloat, CGFloat)]] = [:]
    /// Cached word wrapping for event titles (typesetting per frame was measurable), as CSS line-clamp does it: a word wider than
    /// the line gets a line of its own and an ellipsis, and the last line ends with an ellipsis when text is left over. With
    /// `hyphenate` (`hyphens: auto`, the mockup's `lang="en"`) a word that does not fit breaks at a syllable with a hyphen.
    /// Everything is cached per (text, width, lines), so hyphenation costs nothing after the first frame.
    static func wrapped(_ text: String, _ kind: Kind, width: CGFloat, maxLines: Int, hyphenate: Bool = false) -> [(line: CTLine, ascent: CGFloat, descent: CGFloat)] {
        let key = Key(text: text + "\u{2}\(Int(width.rounded(.down)))\u{2}\(maxLines)\(hyphenate ? "h" : "")", kind: kind.rawValue)
        if let c = wraps[key] { return c.map { ($0.0, $0.1, $0.2) } }
        let texts = wrapTexts(text, kind, width: width, maxLines: maxLines, hyphenate: hyphenate)
        let out: [(CTLine, CGFloat, CGFloat)] = texts.map { t in
            let l = line(t, kind)
            return (l.width <= width ? l.line : truncated(t, kind, width: width) ?? l.line, l.ascent, l.descent)
        }
        if wraps.count > 4000 { wraps.removeAll() }
        wraps[key] = out
        return out.map { ($0.0, $0.1, $0.2) }
    }

    /// The text of each line (the last one may still be too wide: it is truncated with an ellipsis).
    static func wrapTexts(_ text: String, _ kind: Kind, width: CGFloat, maxLines: Int, hyphenate: Bool) -> [String] {
        var words = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        var texts: [String] = []
        var cur = ""
        func fits(_ t: String) -> Bool { line(t, kind).width <= width }
        while let w = words.first, texts.count < maxLines {
            let candidate = cur.isEmpty ? w : cur + " " + w
            if fits(candidate) { cur = candidate; words.removeFirst(); continue }
            if texts.count == maxLines - 1 { break }           // the last line: the rest is cut with an ellipsis below
            // As the browser does: a line breaks at a space first; only a word too wide for a line of its own breaks at a syllable.
            if hyphenate, cur.isEmpty, let (head, tail) = hyphenSplit(w, fitting: { fits($0) }) {
                texts.append(head)
                words[0] = tail
                continue
            }
            if cur.isEmpty { cur = w; words.removeFirst() }      // a word wider than the line: a line of its own
            texts.append(cur); cur = ""
        }
        if !words.isEmpty { cur = cur.isEmpty ? words.joined(separator: " ") : cur + " " + words.joined(separator: " ") }
        if !cur.isEmpty && texts.count < maxLines { texts.append(cur) }
        return texts
    }

    private static let hyphenLocale = Locale(identifier: "en_US") as CFLocale
    /// The longest syllable prefix of `word` that, with a hyphen, passes `fits`; the head ends with "-".
    static func hyphenSplit(_ word: String, fitting fits: (String) -> Bool) -> (String, String)? {
        let ns = word as NSString
        let cf = word as CFString
        var before = ns.length
        while before > 2 {
            let loc = CFStringGetHyphenationLocationBeforeIndex(cf, before, CFRange(location: 0, length: ns.length), 0, hyphenLocale, nil)
            guard loc != kCFNotFound, loc >= 2, loc < ns.length - 1 else { return nil }
            let head = ns.substring(to: loc) + "-"
            if fits(head) { return (head, ns.substring(from: loc)) }
            before = loc
        }
        return nil
    }
    private static var ranges: [Int: String] = [:]
    /// "10:10–11:50" (mockup `grid()`: no spaces around the dash).
    static func range(_ fmt: Fmt, _ a: Int, _ b: Int) -> String {
        let k = (a * 1441 + b) * 2 + (fmt.use24h ? 1 : 0)
        if let t = ranges[k] { return t }
        let t = "\(fmt.time(minutes: a))\u{2013}\(fmt.time(minutes: b))"; ranges[k] = t; return t
    }
    private static var times: [Int: String] = [:]
    static func time(_ fmt: Fmt, minutes: Int) -> String {
        let k = minutes * 2 + (fmt.use24h ? 1 : 0)
        if let t = times[k] { return t }
        let t = fmt.time(minutes: minutes); times[k] = t; return t
    }
    /// Truncated lines are cached per (text, kind, whole-point width): creating them per frame was the biggest grid cost.
    static func truncated(_ text: String, _ kind: Kind, width: CGFloat) -> CTLine? {
        let key = Key(text: text + "\u{1}\(Int(width.rounded(.down)))", kind: kind.rawValue)
        if let c = cuts[key] { return c }
        let l = line(text, kind).line
        let token = line("\u{2026}", kind).line
        guard let cut = CTLineCreateTruncatedLine(l, Double(max(1, width.rounded(.down))), .end, token) else { return nil }
        if cuts.count > 6000 { cuts.removeAll() }
        cuts[key] = cut
        return cut
    }

    static func line(_ text: String, _ kind: Kind) -> (line: CTLine, width: CGFloat, ascent: CGFloat, descent: CGFloat) {
        let key = Key(text: text, kind: kind.rawValue)
        if let hit = lines[key] { return (hit.0, hit.1, hit.2, hit.3) }
        var attrs: [NSAttributedString.Key: Any] = [.font: font(kind), NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true]
        switch kind {
        case .title, .titleMedium, .titleSmall: attrs[.kern] = TypeTrack.text
        case .time, .allDayLabel, .micro: attrs[.kern] = TypeTrack.small
        case .header, .headerLight, .headerToday: attrs[.kern] = TypeTrack.label
        case .headerNum, .headerNumToday, .headerPast: attrs[.kern] = TypeTrack.text
        default: break
        }
        let l = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
        var asc: CGFloat = 0, desc: CGFloat = 0, lead: CGFloat = 0
        let w = CGFloat(CTLineGetTypographicBounds(l, &asc, &desc, &lead))
        if lines.count > 6000 { lines.removeAll() }
        lines[key] = (l, w, asc, desc)
        return (l, w, asc, desc)
    }
}

import Foundation

/// How the text of one timed event block is laid out. Pure numbers in, a plan out; the painter only follows it.
///
/// - Title and time sit on two lines when the part of the block that shows (up to the first later block drawn over it) is at least
///   `minTwo` (34 pt) high. Otherwise the block is one line: the time goes after the title, and only when the block is 120 pt wide.
/// - A narrow block (44 to 66 pt, side by side in a crowded spot) that has room wraps its title over up to 3 lines and shows its
///   start time below. Under 44 pt, or one line, it clips its title.
/// - A one-line block with room above and below its line (23.5 pt) keeps the top padding; a shorter one centres its line, and the
///   line box shrinks to the block, so no glyph is ever clipped.
public struct BlockTextPlan: Equatable, Sendable {
    public enum Lines: Equatable, Sendable {
        /// Title and time on one line (`.ev.one`).
        case one
        /// Title lines, then the time below them.
        case stacked
    }
    public enum Time: Equatable, Sendable {
        /// "14:00–16:00"
        case range
        /// "14:00"
        case start
        /// "→ 16:00": the part of an event that began on an earlier day (`cont-top`).
        case until
        case none
    }
    public var lines: Lines
    /// 1 to 3 title lines (a one-line block has 1).
    public var maxTitleLines: Int
    public var time: Time
    /// A one-line block too short for its padding: the line is centred and its box is `min(lineHeight, height)`.
    public var centered: Bool
    /// A one-line block under 66 pt (`.ev.narrow` / `.ev.squeezed`): one title line cut at the edge, no time.
    public var narrow: Bool
    /// Thin (under 30 pt): the title at the small size.
    public var thin: Bool
    /// Long words may break at syllables (`hyphens: auto`): only a two-line title of a block that is not narrow.
    public var hyphenate: Bool { lines == .stacked && maxTitleLines > 1 }

    public init(lines: Lines, maxTitleLines: Int, time: Time, centered: Bool, narrow: Bool, thin: Bool = false) {
        self.lines = lines; self.maxTitleLines = maxTitleLines; self.time = time; self.centered = centered; self.narrow = narrow; self.thin = thin
    }
}

public enum BlockText {
    /// Top padding.
    public static let padTop = 4.0
    /// Padding left and right; a block too narrow for it gives the room to its title.
    public static func padX(width: Double) -> Double { width < thinBelow ? 2 : width < squeezedBelow ? 5 : 8 }
    /// Event title line box (12 + 3.5).
    public static let titleLine = 15.5
    /// Event time line box (11 + 3).
    public static let timeLine = 14.0
    /// Two lines need the top padding and both line boxes.
    public static let minTwo = padTop + titleLine + timeLine + 0.5      // 34
    /// A one-line block at least this tall keeps its top padding (line + 2 × padding).
    public static let tallOne = titleLine + 2 * padTop              // 23.5
    /// One-line blocks narrower than this hide the time (`notime`).
    public static let inlineTimeWidth = 120.0
    /// Narrower than this the time is the start only.
    public static let rangeWidth = 84.0
    public static let thinBelow = 30.0
    /// Narrower than this a block is squeezed: one clipped title line and no time when it is one line, else up to `narrowLines`.
    public static let squeezedBelow = 66.0
    /// Title lines of a narrow two-line block (mockup-v14 "Title lines in a narrow event: 3").
    public static let narrowLines = 3
    /// Narrower than this a block keeps one clipped title line even when tall: a wrapped title would be one letter a line.
    public static let wrapFrom = 44.0

    /// - Parameters:
    ///   - height, width: the drawn block in points.
    ///   - isShort: an event of 15 minutes or less (shows only its start).
    ///   - visibleHeight: the part that shows, when a later block is drawn over it (`Placement.visibleMinutes` in points).
    ///   - continuesFromPrevious: the event began on an earlier day.
    public static func plan(height: Double, width: Double, isShort: Bool = false, visibleHeight: Double? = nil,
                            continuesFromPrevious: Bool = false) -> BlockTextPlan {
        let h = min(height, visibleHeight ?? height)
        let one = h < minTwo || width < wrapFrom
        let squeezed = width < squeezedBelow              // narrow (< 46) is inside squeezed (< 66): same rule
        let most = squeezed ? narrowLines : 2
        let lines = one ? 1 : max(1, min(most, Int(((h - padTop - timeLine) / titleLine).rounded(.down))))
        var time: BlockTextPlan.Time = continuesFromPrevious ? .until : (one || width < rangeWidth || isShort) ? .start : .range
        if one && (squeezed || width < inlineTimeWidth) { time = .none }
        return BlockTextPlan(lines: one ? .one : .stacked, maxTitleLines: lines, time: time, centered: one && height < tallOne,
                             narrow: one && squeezed, thin: width < thinBelow)
    }

    /// The line box of a one-line block: the title line, or the block when it is shorter (rd.css `min(var(--lh-ev), var(--evh))`).
    public static func oneLineBox(height: Double) -> Double { min(titleLine, height) }
}

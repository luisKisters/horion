import Foundation

/// How the text of one timed event block is laid out. Pure numbers in, a plan out; the painter only follows it.
///
/// - Title and time sit on two lines when the part of the block that shows (up to the first later block drawn over it) is at least
///   `minTwo` (34 pt) high. Otherwise the block is one line: the time goes after the title, and only when the block is 120 pt wide.
/// - A narrow block (44 to 84 pt, side by side in a crowded spot) that has room wraps its title over up to 3 lines and shows its
///   start time below. Under 44 pt, or one line, it cuts its title with "…".
/// - A title that needs one more line than fits above the time gets it: the time goes, not the title.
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
    /// Title lines when the time gives its place up: a title that needs them comes before the time.
    public var titleLinesWithoutTime: Int
    public var time: Time
    /// A one-line block too short for its padding: the line is centred and its box is `min(lineHeight, height)`.
    public var centered: Bool
    /// Thin (under 30 pt): the title at the small size.
    public var thin: Bool
    /// Long words may break at syllables (`hyphens: auto`): only a two-line title.
    public var hyphenate: Bool { lines == .stacked && titleLinesWithoutTime > 1 }

    public init(lines: Lines, maxTitleLines: Int, titleLinesWithoutTime: Int? = nil, time: Time, centered: Bool, thin: Bool = false) {
        self.lines = lines; self.maxTitleLines = maxTitleLines; self.titleLinesWithoutTime = titleLinesWithoutTime ?? maxTitleLines; self.time = time; self.centered = centered; self.thin = thin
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
    /// The same on a 12-hour clock: "10:30 AM–12:30 PM".
    public static let rangeWidth12 = 122.0
    public static let thinBelow = 30.0
    /// Narrower than this a block is squeezed: one title line and no time when it is one line, else it wraps.
    public static let squeezedBelow = 66.0
    /// Title lines of a block narrower than `rangeWidth` (mockup-v14 "Title lines in a narrow event: 3").
    public static let narrowLines = 3
    /// Narrower than this a block keeps one title line even when tall: a wrapped title would be one letter a line.
    public static let wrapFrom = 44.0

    /// - Parameters:
    ///   - height, width: the part of the block in points that no later block is drawn over.
    ///   - isShort: an event of 15 minutes or less (shows only its start).
    ///   - continuesFromPrevious: the event began on an earlier day.
    public static func plan(height: Double, width: Double, isShort: Bool = false,
                            continuesFromPrevious: Bool = false, use24h: Bool = true) -> BlockTextPlan {
        let one = height < minTwo || width < wrapFrom
        let most = width < rangeWidth ? narrowLines : 2
        func fitting(_ room: Double) -> Int { one ? 1 : max(1, min(most, Int((room / titleLine).rounded(.down)))) }
        let lines = fitting(height - padTop - timeLine)
        var time: BlockTextPlan.Time = continuesFromPrevious ? .until : (one || width < (use24h ? rangeWidth : rangeWidth12) || isShort) ? .start : .range
        if one && width < inlineTimeWidth { time = .none }
        return BlockTextPlan(lines: one ? .one : .stacked, maxTitleLines: lines, titleLinesWithoutTime: fitting(height - padTop), time: time, centered: one && height < tallOne,
                             thin: width < thinBelow)
    }

    /// The line box of a one-line block: the title line, or the block when it is shorter (rd.css `min(var(--lh-ev), var(--evh))`).
    public static func oneLineBox(height: Double) -> Double { min(titleLine, height) }
}

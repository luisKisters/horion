import Foundation

/// The grid cursor: a stretch of time on one day, placed by a click on empty grid or by the arrow keys. The model owns it, the grid draws it.
public struct GridCursor: Equatable, Sendable {
    /// Start of the day.
    public var day: Date
    /// Minutes in that day: one slot, or more when grown with Shift.
    public var start: Int, end: Int
    public static let slot = 30

    public init(day: Date, start: Int, end: Int? = nil) { self.day = day; self.start = start; self.end = end ?? start + Self.slot }

    /// The half hour that contains `minute`.
    public static func at(day: Date, minute: Int) -> GridCursor { GridCursor(day: day, start: max(0, min(1440 - slot, minute / slot * slot))) }

    public var isGrown: Bool { end - start > Self.slot }

    /// ←→ a day, ↑↓ half an hour; at the end of a day it stays. A grown cursor becomes one slot again.
    public func moved(dx: Int, dy: Int, math: CalendarMath) -> GridCursor {
        let from = dy > 0 ? end - Self.slot : start
        return GridCursor(day: math.addDays(day, dx), start: max(0, min(1440 - Self.slot, from + dy * Self.slot)))
    }

    /// Shift with ↑↓: the end moves, never before the first slot.
    public func grown(_ dy: Int) -> GridCursor { GridCursor(day: day, start: start, end: max(start + Self.slot, min(1440, end + dy * Self.slot))) }
}

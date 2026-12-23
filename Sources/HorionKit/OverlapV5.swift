import Foundation

// The minute model of the timed-event layout (from overlap layout v5, design/mockup-v4). The v5 algorithm itself and its "+N"
// overflow groups are gone (mockup-v14: every event shows); `OverlapV11` lays the day out with these types.

/// One timed event of a day. Minutes since the start of the day; `endMinute` is the real end.
public struct V5Item: Equatable, Sendable {
    public var id: String
    public var startMinute: Int
    public var endMinute: Int
    /// 15 minutes or less (mockup `isShort`): drawn as a block `OverlapV5.shortSpan` minutes tall.
    public var isShort: Bool

    public init(id: String, startMinute: Int, endMinute: Int, isShort: Bool? = nil) {
        self.id = id; self.startMinute = startMinute; self.endMinute = max(endMinute, startMinute)
        self.isShort = isShort ?? (endMinute - startMinute <= OverlapV5.shortLimit)
    }
}

/// Where an item goes. `left` and `width` are fractions of the day column; `indent` is extra points from the left
/// (the cascade); `level` orders the drawing (higher on top); `cut` items draw a gap line on their left edge.
public struct V5Placement: Equatable, Sendable {
    public var id: String
    public var left: Double
    public var width: Double
    public var indent: Double
    public var level: Int
    public var cut: Bool
    /// The drawn span: a short item spans `OverlapV5.shortSpan` minutes.
    public var startMinute: Int
    public var endMinute: Int
    public init(id: String, left: Double, width: Double, indent: Double, level: Int, cut: Bool, startMinute: Int, endMinute: Int) {
        self.id = id; self.left = left; self.width = width; self.indent = indent; self.level = level; self.cut = cut
        self.startMinute = startMinute; self.endMinute = endMinute
    }
}

public enum OverlapV5 {
    /// An item this long or shorter is short.
    public static let shortLimit = 15
    /// A short item draws as a block this many minutes tall (mockup short "block").
    public static let shortSpan = 22
}

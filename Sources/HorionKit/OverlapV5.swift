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

public enum OverlapV5 {
    /// An item this long or shorter is short.
    public static let shortLimit = 15
    /// A short item draws as a block this many minutes tall (mockup short "block").
    public static let shortSpan = 22
}

import Foundation

/// Time as one endless row of days. Column 0 is a week start; every other column is a whole number of days away, left or right.
/// With `hidesWeekends` Saturday and Sunday have no column. All maths goes through the calendar, so clock changes do not shift a day.
public struct DayStrip: Sendable {
    public let math: CalendarMath
    public let hidesWeekends: Bool
    private let origin: Date
    /// The days of a week (0 = its first day) that have a column.
    private let shown: [Int]

    public init(math: CalendarMath, hidesWeekends: Bool = false) {
        self.math = math; self.hidesWeekends = hidesWeekends
        let start = math.startOfWeek(math.date(year: 2024, month: 1, day: 3))
        origin = start
        shown = (0..<7).filter { !hidesWeekends || !math.isWeekend(math.addDays(start, $0)) }
    }

    /// Columns per week: 7, or 5 without the weekend.
    public var week: Int { shown.count }

    /// Start of the day in column `i`.
    public func day(at i: Int) -> Date {
        let w = Self.floorDiv(i, week)
        return math.addDays(origin, w * 7 + shown[i - w * week])
    }

    /// The column of the day that contains `d`. A hidden day gives the next column that shows.
    public func index(of d: Date) -> Int {
        let n = math.daysBetween(origin, d), w = Self.floorDiv(n, 7), r = n - w * 7
        return w * week + (shown.firstIndex { $0 >= r } ?? week)
    }

    public func isHidden(_ d: Date) -> Bool { hidesWeekends && math.isWeekend(d) }

    public func days(from i: Int, count: Int) -> [Date] { (i..<(i + count)).map(day(at:)) }

    private static func floorDiv(_ a: Int, _ b: Int) -> Int { a >= 0 ? a / b : -((b - 1 - a) / b) }
}

/// How the strip moves once the fingers have left it. Positions are in columns, speeds in columns per second.
public enum StripMotion {
    /// A flick travels this many seconds at its speed; more would make one flick lose the reader's place.
    static let reach = 0.25
    public static let farthest = 14
    /// The speed (columns per second) from which a release counts as a flick and always leaves the day it started on.
    static let flick = 0.3
    /// The spring's stiffness for a step (J, Today) and for a slow release.
    public static let stiffness = 19.6

    /// The whole day a release at `x` with speed `v` comes to rest on.
    public static func landing(x: Double, v: Double) -> Int {
        var t = (x + v * reach).rounded()
        if v > flick { t = max(t, x.rounded(.up)) }
        if v < -flick { t = min(t, x.rounded(.down)) }
        return Int(min(x + Double(farthest), max(x - Double(farthest), t)).rounded())
    }

    /// The softest spring that carries on at the fingers' speed: it only ever slows down, so the hand-over is not felt.
    public static func stiffness(distance d: Double, v: Double) -> Double {
        guard d * v > 0 else { return stiffness }
        return min(stiffness, max(8, 2 * abs(v / d)))
    }

    /// A critically damped spring after `dt` seconds: no overshoot from rest. `d` is the distance past the target.
    public static func spring(d: Double, v: Double, stiffness w: Double, dt: Double) -> (d: Double, v: Double) {
        let c = v + w * d, e = exp(-w * dt)
        return ((d + c * dt) * e, (v - w * c * dt) * e)
    }
}

/// One two-finger scroll: which way it goes is decided once, in its first 4 points, and how fast it was when the fingers left.
public struct StripGesture: Sendable {
    public enum Axis: Sendable { case undecided, sideways, vertical }
    public private(set) var axis = Axis.undecided
    /// Travel so far in points.
    public private(set) var travel = 0.0
    private var dy = 0.0
    private var recent: [(t: Double, dx: Double)] = []

    /// How much more along the strip than across it a scroll has to go to move the strip.
    private let ratio: Double

    public init(ratio: Double = 1.5) { self.ratio = ratio }

    @discardableResult
    public mutating func add(dx: Double, dy: Double, at t: Double) -> Axis {
        travel += dx; self.dy += dy
        if axis == .undecided, abs(travel) + abs(self.dy) >= 4 { axis = abs(travel) > ratio * abs(self.dy) ? .sideways : .vertical }
        recent.append((t, dx))
        recent.removeAll { t - $0.t > 0.08 }
        return axis
    }

    /// Points per second over the last 80 ms; 0 when the fingers rested before they left (the last event is the one that says so).
    public var speed: Double {
        guard let first = recent.first, let last = recent.last, last.t > first.t else { return 0 }
        return recent.dropFirst().reduce(0) { $0 + $1.dx } / (last.t - first.t)
    }
}

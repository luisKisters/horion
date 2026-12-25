import Foundation
import Observation
import HorionKit

/// Where the endless strip of days stands. It is its own object because `x` changes on every frame of a scroll: only the views that
/// move a finished strip (`StripShift`) read `x`. Everything else reads `lead`, which changes when a whole day has gone by.
@MainActor @Observable
final class GridScroll {
    /// The column at the left edge, with fractions while the strip moves (`DayStrip` columns, never points).
    private(set) var x = 0.0
    /// The column nearest to the left edge.
    private(set) var lead = 0
    /// Goes up when the strip is put somewhere far away: the new days fade in.
    private(set) var epoch = 0
    /// Between the first movement and the rest on a whole day.
    private(set) var moving = false

    /// The model follows the fingers. Off while a key or button moves the strip: then the model is at the target already.
    @ObservationIgnored private(set) var follows = false
    @ObservationIgnored private var followed = false
    @ObservationIgnored private(set) var target = 0
    @ObservationIgnored private var speed = 0.0
    @ObservationIgnored private var stiffness = StripMotion.stiffness
    @ObservationIgnored private var lastTime: Double?
    /// True while the spring runs; the fingers or a rest end it.
    @ObservationIgnored private(set) var springing = false
    /// Starts the display link. Without one (tests, snapshots) every move ends at once.
    @ObservationIgnored var startClock: (() -> Void)?
    /// The view whose display link that is.
    @ObservationIgnored weak var clockOwner: AnyObject?
    /// Reduce Motion: every move ends at once and nothing fades.
    @ObservationIgnored var reducesMotion: () -> Bool = { Motion.reduced }
    /// After each change of `x`, and once more when the strip comes to rest.
    @ObservationIgnored var onMove: (() -> Void)?

    /// Cells sit relative to a column that rarely changes: small coordinates, and a scroll moves no cell.
    var base: Int { lead & ~63 }

    /// Two fingers rest on the strip: it stops where it is.
    func grab() {
        if springing { followed = follows }
        springing = false; follows = true
        if !moving { moving = true }
    }

    /// The fingers left again, or went up and down, without moving the strip: it goes on to where it was going.
    func resume() {
        guard moving, !springing else { return }
        follows = followed
        move(to: target, v: 0)
    }

    /// A key or a button sets the period now: the strip no longer leads.
    func steer() { if springing { follows = false } }

    func drag(by columns: Double) {
        if !follows || springing { grab() }
        set(x - columns, moving: true)
    }

    /// The fingers left at `v` columns per second (positive: later days).
    func release(v: Double) {
        follows = true
        move(to: StripMotion.landing(x: x, v: v), v: v)
    }

    /// Jumps to where the spring is going.
    func finish() { if springing { rest(at: target) } }

    /// A key or a button: the model already shows `column`.
    func go(to column: Int, animated: Bool) {
        follows = false
        guard animated, abs(Double(column) - x) <= Double(StripMotion.farthest) else {
            if column != lead && !reducesMotion() { epoch += 1 }
            return rest(at: column)
        }
        move(to: column, v: springing ? speed : 0)
    }

    /// A day further while something is dragged at the edge.
    func nudge(by columns: Int) {
        follows = true
        move(to: (springing ? target : lead) + columns, v: springing ? speed : 0)
    }

    private func move(to column: Int, v: Double) {
        target = column
        guard !reducesMotion(), let startClock, Double(column) != x || v != 0 else { return rest(at: column) }
        speed = v
        stiffness = StripMotion.stiffness(distance: Double(column) - x, v: v)
        if !springing { lastTime = nil }
        springing = true
        if !moving { moving = true }
        startClock()
    }

    /// One frame of the spring. False: at rest, the clock can stop.
    func step(at time: Double) -> Bool {
        guard springing else { return false }
        let dt = min(0.05, max(0, time - (lastTime ?? time - 1.0 / 120)))
        lastTime = time
        let s = StripMotion.spring(d: x - Double(target), v: speed, stiffness: stiffness, dt: dt)
        speed = s.v
        if abs(s.d) < 0.0008, abs(s.v) < 0.02 { rest(at: target); return false }
        set(Double(target) + s.d, moving: true)
        return springing
    }

    private func rest(at column: Int) {
        springing = false; target = column; speed = 0
        set(Double(column), moving: false)
        follows = false
    }

    private func set(_ v: Double, moving m: Bool) {
        if x != v { x = v }
        let l = Int(v.rounded())
        if lead != l { lead = l }
        if moving != m { moving = m }
        onMove?()
    }
}

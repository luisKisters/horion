import Testing
import AppKit
import HorionKit
@testable import Horion

/// A trackpad event as AppKit delivers it.
private final class Scroll: NSEvent {
    var p: NSEvent.Phase = [], m: NSEvent.Phase = [], dx = 0.0, dy = 0.0, t = 0.0, precise = true, flags: NSEvent.ModifierFlags = []
    override var modifierFlags: NSEvent.ModifierFlags { flags }
    override var type: NSEvent.EventType { .scrollWheel }
    override var window: NSWindow? { nil }
    override var locationInWindow: NSPoint { NSPoint(x: 600, y: 300) }
    override var phase: NSEvent.Phase { p }
    override var momentumPhase: NSEvent.Phase { m }
    override var scrollingDeltaX: CGFloat { dx }
    override var scrollingDeltaY: CGFloat { dy }
    override var hasPreciseScrollingDeltas: Bool { precise }
    override var timestamp: TimeInterval { t }
}

@MainActor
@Suite("Two fingers on the week")
struct StripScrollInputTests {
    let m = makeModel()
    let v: StripScrollView
    init() {
        m.gridScroll.startClock = {}
        m.gridScroll.reducesMotion = { false }
        v = StripScrollView(model: m)
        v.frame = NSRect(x: 0, y: 0, width: Theme.gutterWidth + 700, height: 600)      // days of 100 pt
    }
    /// True: the hours below never see the event.
    @discardableResult
    func send(_ p: NSEvent.Phase = [], momentum: NSEvent.Phase = [], dx: Double = 0, dy: Double = 0, t: Double = 0, precise: Bool = true, shift: Bool = false) -> Bool {
        let e = Scroll()
        e.p = p; e.m = momentum; e.dx = dx; e.dy = dy; e.t = t; e.precise = precise; e.flags = shift ? .shift : []
        return v.handle(e)
    }
    func settle() { var t = 0.0; while m.gridScroll.step(at: t), t < 5 { t += 1.0 / 120 } }
    var moved: Double { m.gridScroll.x - Double(m.strip.index(of: DemoDataV4.weekStart)) }

    @Test func theDayStaysUnderTheFingers() {
        #expect(send(.began, dx: -1, dy: 0, t: 0) && send(.changed, dx: -2, dy: 0.5, t: 0.01))
        #expect(moved == 0)                                              // not decided yet
        for i in 0..<20 { #expect(send(.changed, dx: -10, dy: 3, t: 0.02 + Double(i) * 0.01)) }
        #expect(abs(moved - 2.03) < 1e-9)                                // every point counts, the first ones too
        #expect(send(.ended, t: 0.6))                                    // rested: no throw
        #expect(send(momentum: .began, dx: -9, t: 0.61) && send(momentum: .ended, t: 0.7))
        settle()
        #expect(moved == 2 && m.visibleStart == m.math.addDays(DemoDataV4.weekStart, 2))
    }

    @Test func aFlickTravelsOn() {
        send(.began, dx: -5, t: 0)
        for i in 1..<10 { send(.changed, dx: -10, t: Double(i) * 0.01) }      // 1000 pt a second, 10 days
        send(.ended, t: 0.095)
        settle()
        #expect(moved == 3)
    }

    @Test func upAndDownIsLeftToTheHours() {
        #expect(send(.began, dy: 1, t: 0))                               // waits for the direction, then goes down after all
        #expect(!send(.changed, dx: 2, dy: 8, t: 0.01) && !send(.changed, dx: 30, dy: 2, t: 0.02) && !send(.ended, t: 0.03))
        #expect(!send(momentum: .began, dy: 5, t: 0.04))
        #expect(moved == 0 && !m.gridScroll.moving)
    }

    @Test func restingFingersStopTheStripAndLettingGoSettlesIt() {
        m.next()
        _ = m.gridScroll.step(at: 0); _ = m.gridScroll.step(at: 0.04)
        #expect(!send(.mayBegin) && !m.gridScroll.springing && moved > 0 && moved < 7)
        send(.cancelled)
        settle()
        #expect(moved == 7 && !m.gridScroll.moving && m.visibleStart == m.strip.day(at: m.gridScroll.lead))
    }

    @Test func scrollingTheHoursDuringAStepLetsItFinish() {
        m.next()
        _ = m.gridScroll.step(at: 0); _ = m.gridScroll.step(at: 0.04)
        send(.mayBegin); send(.began, dy: 3); send(.changed, dy: 5)
        settle()
        #expect(moved == 7)
    }

    @Test func aWheelNotchIsOneDay() {
        #expect(send(dx: -1, precise: false) && send(dx: -1, precise: false))
        settle()
        #expect(moved == 2)
        #expect(!send(dy: 1, precise: false))
    }

    @Test func shiftTurnsTheWheelSideways() {
        #expect(send(dy: -1, precise: false, shift: true) && send(dy: -12, precise: false, shift: true))
        settle()
        #expect(moved == 2)
    }

    @Test(arguments: [-12.0, 12]) func aSmallNotchOfASmoothWheelGoesOneOn(dx: Double) async throws {
        #expect(send(dx: dx))
        try await waitOnMainLoop("the wheel came to rest") { m.gridScroll.springing }
        settle()
        #expect(moved == (dx < 0 ? 1 : -1))
        // Turned further: the nearest day.
        send(dx: dx * 10); send(dx: dx * 10)
        try await waitOnMainLoop("the wheel came to rest") { m.gridScroll.springing }
        settle()
        #expect(moved == (dx < 0 ? 3 : -3))
    }

    @Test func aSecondNotchWhileTheFirstStillMovesGoesOnToo() async throws {
        send(dx: -12)
        try await waitOnMainLoop("the wheel came to rest") { m.gridScroll.springing }
        _ = m.gridScroll.step(at: 0); _ = m.gridScroll.step(at: 0.04)
        send(dx: -12)
        try await waitOnMainLoop("the wheel came to rest") { m.gridScroll.springing }
        settle()
        #expect(moved == 2)
    }

    @Test func aWheelNotchInTheMonthIsOneWeek() {
        m.setMode(.month)
        let top = m.gridScroll.x
        #expect(send(dy: -0.1, precise: false) && send(dy: -5, precise: false))
        settle()
        #expect(m.gridScroll.x == top + 2)
    }

    @Test func nothingMovesUnderASheet() {
        m.overlay = .command
        #expect(!send(.began, dx: -20) && !send(.changed, dx: -20) && moved == 0)
    }

    @Test func inMonthViewUpAndDownMovesTheWeeks() {
        m.setMode(.month)
        let top = m.gridScroll.x                        // rows of 100 pt
        #expect(send(.began, dy: -5, t: 0))
        for i in 1...15 { #expect(send(.changed, dx: 3, dy: -10, t: Double(i) * 0.01)) }
        #expect(abs(m.gridScroll.x - top - 1.55) < 1e-9)
        send(.ended, t: 0.6); settle()
        #expect(m.gridScroll.x == top + 2 && m.visibleDays.first == m.math.addDays(DemoDataV4.weekStart, 14))
        send(.began, dx: -20); send(.changed, dx: -40); send(.ended)
        #expect(m.gridScroll.x == top + 2)
    }

    @Test func theWheelOverAMenuOrTheColumnIsNotForTheDays() {
        m.select(eventID: m.flatTimed.first?.event.id)
        m.panelMenus.menuFrame = CGRect(x: 500, y: 200, width: 200, height: 200)      // the pointer is at 600, 300
        #expect(send(dx: -30))
        m.panelMenus.open = .timeZone
        #expect(!send(dx: -30))
        m.panelMenus.open = nil
        m.setNarrow(true)
        #expect(m.rightColumnVisible && !send(dx: -30), "the column covers the last 308 pt of 752")
        m.deselect()
        #expect(!m.rightColumnVisible && send(dx: -30))
    }
}

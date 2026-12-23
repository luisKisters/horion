import Testing
import Foundation
@testable import HorionKit

@Suite("The endless strip of days")
struct DayStripTests {
    let berlin = CalendarMath()

    @Test(arguments: [false, true], [1, 2, 7]) func everyColumnIsADayAndBack(hides: Bool, firstWeekday: Int) {
        let s = DayStrip(math: CalendarMath(firstWeekday: firstWeekday), hidesWeekends: hides)
        var last = s.day(at: -801)
        for i in -800...1200 {
            let d = s.day(at: i)
            #expect(d > last && s.index(of: d) == i && s.math.startOfDay(d) == d)
            #expect(!hides || !s.math.isWeekend(d))
            last = d
        }
    }

    /// Berlin 2026: 29 March has 23 hours, 25 October has 25.
    @Test func clockChangesDoNotShiftADay() {
        let s = DayStrip(math: berlin)
        for (m, d) in [(3, 29), (10, 25)] {
            let day = berlin.date(year: 2026, month: m, day: d), i = s.index(of: day)
            #expect(s.day(at: i) == day && s.day(at: i + 1) == berlin.date(year: 2026, month: m, day: d + 1))
            #expect(s.index(of: berlin.date(year: 2026, month: m, day: d, hour: 23, minute: 59)) == i)
            #expect(s.index(of: berlin.date(year: 2026, month: m, day: d + 1)) == i + 1)
        }
    }

    @Test func aHiddenWeekendGivesTheNextMonday() {
        let s = DayStrip(math: berlin, hidesWeekends: true)
        let fri = s.index(of: berlin.date(year: 2026, month: 10, day: 2))
        #expect(s.week == 5)
        #expect(s.index(of: berlin.date(year: 2026, month: 10, day: 3)) == fri + 1 && s.index(of: berlin.date(year: 2026, month: 10, day: 4)) == fri + 1)
        #expect(s.day(at: fri + 1) == berlin.date(year: 2026, month: 10, day: 5))
    }

    @Test func aReleaseLandsOnAWholeDay() {
        #expect(StripMotion.landing(x: 3.4, v: 0) == 3 && StripMotion.landing(x: 3.6, v: 0) == 4)
        #expect(StripMotion.landing(x: 3.1, v: 1) == 4)         // a small flick still leaves the day
        #expect(StripMotion.landing(x: 3.9, v: -1) == 3)
        #expect(StripMotion.landing(x: 0, v: 11) == 3 && StripMotion.landing(x: 0, v: 28) == 7)
        #expect(StripMotion.landing(x: 0, v: 500) == 14 && StripMotion.landing(x: 0, v: -500) == -14)
    }

    @Test(arguments: [(-2.75, 11.0), (-0.4, 0.0), (-7, 0), (-0.6, 2), (0.3, 0.2)]) func theSpringSlowsDownAndArrives(d0: Double, v0: Double) {
        var (d, v) = (d0, v0)
        let w = StripMotion.stiffness(distance: -d0, v: v0)
        for _ in 0..<180 {                                       // 1.5 s at 120 Hz
            (d, v) = StripMotion.spring(d: d, v: v, stiffness: w, dt: 1.0 / 120)
            if v0 > 5 { #expect(v <= v0 * 1.01 && d <= 0.001) }     // a flick never speeds up and never runs past its day
        }
        #expect(abs(d) < 0.001)
    }

    @Test func theDirectionIsDecidedOnce() {
        var g = StripGesture()
        #expect(g.add(dx: -2, dy: 0.5, at: 0) == .undecided)
        #expect(g.add(dx: -3, dy: 0.5, at: 0.01) == .sideways && g.travel == -5)
        #expect(g.add(dx: 0, dy: 40, at: 0.02) == .sideways)
        var up = StripGesture()
        #expect(up.add(dx: 3, dy: 3, at: 0) == .vertical)       // a slanted swipe scrolls the hours
    }

    @Test func fingersThatRestedLeaveNoSpeed() {
        var g = StripGesture()
        for i in 0..<10 { g.add(dx: -10, dy: 0, at: Double(i) * 0.01) }
        #expect(abs(g.speed + 1000) < 1)
        g.add(dx: 0, dy: 0, at: 0.3)
        #expect(g.speed == 0)
    }

    @Test func allDayEventsKeepTheirLaneWhileTheStripMoves() {
        let items = [AllDayItem(id: "a", firstDay: 0, lastDay: 1), AllDayItem(id: "b", firstDay: 1, lastDay: 4), AllDayItem(id: "c", firstDay: 3, lastDay: 3)]
        let first = AllDayPacker.pack(items, dayCount: 5)
        #expect(first.lanes == ["a": 0, "b": 1, "c": 0])
        // `a` is gone: packed afresh `b` would jump up, held it stays.
        #expect(AllDayPacker.pack(Array(items[1...]), dayCount: 5).lanes == ["b": 0, "c": 1])
        #expect(AllDayPacker.pack(Array(items[1...]), dayCount: 5, lanes: first.lanes).lanes == ["b": 1, "c": 0])
        let cut = first.slice(2, count: 2)
        #expect(cut.placements.count == 2 && cut.placements.first { $0.id == "b" }.map { $0.firstDay == 0 && $0.lastDay == 1 && $0.clippedLeft && $0.clippedRight } == true)
    }
}

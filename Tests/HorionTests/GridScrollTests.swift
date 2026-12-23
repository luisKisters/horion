import Testing
import Foundation
import HorionKit
@testable import Horion

@MainActor
@Suite("Sideways scrolling")
struct GridScrollTests {
    /// The demo week (Mon 28 Sep to Sun 4 Oct 2026) with a clock that the test turns by hand.
    func model() -> AppModel {
        let m = makeModel()
        m.gridGeometry = GridGeometry(dayWidth: 150, hourHeight: 46, dayCount: 7)
        m.gridScroll.startClock = {}
        m.gridScroll.reducesMotion = { false }      // not this Mac's setting: GitHub's machines have it on
        return m
    }
    func settle(_ m: AppModel) {
        var t = 0.0
        while m.gridScroll.step(at: t) { t += 1.0 / 120; if t > 5 { Issue.record("never comes to rest"); return } }
    }
    func date(_ m: AppModel, _ month: Int, _ day: Int) -> Date { m.math.date(year: 2026, month: month, day: day) }

    @Test func thePeriodFollowsTheFingersADayAtATimeWithoutAReload() {
        let m = model()
        let reloads = m.reloadCount
        m.gridScroll.drag(by: -0.4)
        #expect(m.visibleStart == date(m, 9, 28))
        m.gridScroll.drag(by: -0.2)
        #expect(m.visibleStart == date(m, 9, 29) && m.visibleDays.count == 7 && m.gridScroll.moving)
        m.gridScroll.release(v: 0)
        settle(m)
        #expect(m.gridScroll.x == Double(m.strip.index(of: date(m, 9, 29))) && !m.gridScroll.moving && m.reloadCount == reloads)
        // What is put together from single days is what a reload lays out.
        let scrolled = m.layout
        m.reload()
        #expect(m.visibleStart == date(m, 9, 29) && scrolled.timed == m.layout.timed && scrolled.allDay == m.layout.allDay)
    }

    @Test func theTitleChangesWhenMostDaysAreInTheNextMonth() {
        let m = model()
        #expect(m.chromeTitle.main == "October")                 // 3 days of September, 4 of October
        m.gridScroll.drag(by: 1)
        #expect(m.chromeTitle.main == "September")
        m.gridScroll.drag(by: -1)
        #expect(m.chromeTitle.main == "October")
    }

    @Test func aPointFindsItsDayWhileTheStripIsBetweenTwoDays() {
        let m = model()
        let y = m.gridGeometry.yPos(3 * 60)
        #expect(m.hitTest(CGPoint(x: 140, y: y))?.day == date(m, 9, 28))
        m.gridScroll.drag(by: -0.25)
        #expect(m.hitTest(CGPoint(x: 100, y: y))?.day == date(m, 9, 28) && m.hitTest(CGPoint(x: 140, y: y))?.day == date(m, 9, 29))
        #expect(m.hitTest(CGPoint(x: 7 * 150 - 10, y: y))?.day == date(m, 10, 5))      // the day that comes in on the right
    }

    @Test func stepsMoveTheSameStrip() {
        let m = model()
        m.gridScroll.drag(by: -2); m.gridScroll.release(v: 0); settle(m)
        m.next()
        #expect(m.visibleStart == date(m, 10, 7) && m.gridScroll.springing)      // the period is there at once, the strip on its way
        m.next()
        settle(m)
        #expect(m.visibleStart == date(m, 10, 14) && m.gridScroll.lead == m.strip.index(of: date(m, 10, 14)))
        let far = m.gridScroll.epoch
        m.goToToday()
        settle(m)
        #expect(m.visibleStart == date(m, 9, 28) && m.gridScroll.epoch == far + 1)      // 16 days: it fades instead of racing past
        #expect(m.gridScroll.x == Double(m.strip.index(of: m.visibleStart)))
    }

    @Test func underReduceMotionEveryMoveEndsAtOnce() {
        let m = model()
        m.gridScroll.reducesMotion = { true }
        let epoch = m.gridScroll.epoch
        m.next()
        #expect(!m.gridScroll.moving && m.gridScroll.lead == m.strip.index(of: date(m, 10, 5)))
        m.gridScroll.drag(by: -0.6); m.gridScroll.release(v: 0)
        #expect(!m.gridScroll.moving && m.gridScroll.x == Double(m.gridScroll.lead) && m.visibleStart == date(m, 10, 6))
        m.go(to: date(m, 12, 24))
        #expect(m.gridScroll.epoch == epoch && m.gridScroll.lead == m.strip.index(of: date(m, 12, 21)))
    }

    @Test func fingersTakeOverAStep() {
        let m = model()
        m.next()
        _ = m.gridScroll.step(at: 0); _ = m.gridScroll.step(at: 0.05)
        let x = m.gridScroll.x
        m.gridScroll.grab()
        m.gridScroll.drag(by: 0)
        #expect(m.gridScroll.x == x && m.visibleStart == m.strip.day(at: m.gridScroll.lead))
        m.gridScroll.release(v: 0); settle(m)
        #expect(m.visibleStart == m.strip.day(at: m.gridScroll.lead))
    }

    @Test func aSyncDuringASwipeLeavesTheStripAlone() {
        let m = model()
        m.gridScroll.drag(by: -1.3)
        let x = m.gridScroll.x
        m.storeChanged()
        #expect(m.gridScroll.x == x && m.gridScroll.moving && m.visibleStart == date(m, 9, 29))
    }

    /// Every day had the new event in its layout, hours below its end: seven of them for VoiceOver.
    @Test func aNewEventIsOnlyOnItsOwnDay() {
        let m = model()
        let day = m.visibleDays[2]
        m.createEvent(start: m.math.date(on: day, minutes: 600), end: m.math.date(on: day, minutes: 660))
        #expect(m.visibleDays.filter { d in m.dayLayout(d).timed.contains { $0.event.id == m.draftEventID } } == [day])
    }

    @Test func aDayKeepsItsPictureUntilItChanges() {
        let m = model()
        let mon = date(m, 9, 28), tue = date(m, 9, 29)
        let a = m.dayLayout(mon).generation, b = m.dayLayout(tue).generation
        var e = m.layout.timed[1].first { $0.event.title == "Standup" }!.event
        e.title = "Standup, moved"
        _ = try? m.store.update(e, span: .this)
        m.reload()
        #expect(m.dayLayout(mon).generation == a && m.dayLayout(tue).generation != b)
    }

    @Test func anEventHeldAtTheEdgeTravelsWithTheStrip() {
        let m = model()
        let pe = m.layout.timed[2].first { $0.event.title == "Lunch with Theo" }!
        let r = m.gridGeometry.rect(for: pe)
        m.gridMouseDown(CGPoint(x: r.midX, y: r.midY))
        m.gridMouseDragged(CGPoint(x: 7 * 150 - 5, y: r.midY))
        #expect(m.dragPreview?.day == date(m, 10, 4))
        for _ in 0..<3 { m.edgeTick(); settle(m) }
        #expect(m.dragPreview?.day == date(m, 10, 7) && m.visibleStart == date(m, 10, 1))      // worked out again under the resting pointer
        m.gridMouseUp(CGPoint(x: 7 * 150 - 5, y: r.midY))
        let e = m.event(id: pe.event.id)!
        #expect(m.math.isSameDay(e.start, date(m, 10, 7)) && m.math.minutesSinceMidnight(e.start) == pe.startMinute)
    }

    @Test func draggedIntoTheAllDayLaneAndBackOut() {
        let m = model()
        let pe = m.layout.timed[2].first { $0.event.title == "Reading" }!
        let r = m.gridGeometry.rect(for: pe)
        m.gridMouseDown(CGPoint(x: r.midX, y: r.midY))
        m.gridMouseDragged(CGPoint(x: r.midX + 150, y: -20))
        #expect(m.dragPreview?.allDay == true && m.gridDay(date(m, 9, 30)).events.allSatisfy { $0.event.id != pe.event.id })
        m.gridMouseUp(.zero)
        var e = m.event(id: pe.event.id)!
        #expect(e.isAllDay && e.start == date(m, 10, 1) && e.end == date(m, 10, 2))
        #expect(m.layout.allDay.placements.contains { $0.id == e.id && $0.firstDay == 3 && $0.span == 1 })
        m.laneDragBegan(id: e.id, at: CGPoint(x: 3.5 * 150, y: -20))
        m.gridMouseDragged(CGPoint(x: 1.5 * 150, y: m.gridGeometry.yPos(9 * 60)))
        m.gridMouseUp(.zero)
        e = m.event(id: pe.event.id)!
        #expect(!e.isAllDay && e.start == m.math.date(on: date(m, 9, 29), minutes: 540) && e.end.timeIntervalSince(e.start) == 75 * 60)
        m.undo()
        #expect(m.event(id: e.id)?.isAllDay == true && m.event(id: e.id)?.start == date(m, 10, 1))
        m.undo()
        #expect(m.event(id: e.id)?.isAllDay == false && m.event(id: e.id)?.start == pe.event.start)
    }

    /// Review: Esc after the strip moved under a drag left a second copy in the lane, or took an all-day event out of it.
    @Test func escAfterAnEdgeScrollLeavesEverythingWhereItWas() {
        let m = model()
        let pe = m.layout.timed[2].first { $0.event.title == "Reading" }!, lane = m.stripAllDay.events[m.layout.allDay.placements[0].id]!
        let r = m.gridGeometry.rect(for: pe)
        m.gridMouseDown(CGPoint(x: r.midX, y: r.midY))
        m.gridMouseDragged(CGPoint(x: 5, y: -20))
        m.edgeTick(); settle(m)
        #expect(m.dragPreview?.allDay == true && m.press(.escape) && !m.layout.allDay.placements.contains { $0.id == pe.event.id })
        m.laneDragBegan(id: lane.id, at: CGPoint(x: 300, y: -20))
        m.gridMouseDragged(CGPoint(x: 5, y: 300))
        m.edgeTick(); settle(m)
        #expect(m.press(.escape) && m.stripAllDay.events[lane.id] == lane)
    }

    @Test func anEventTakenAtTheEdgeAndDraggedDownStaysOnItsDay() {
        let m = model()
        let y = m.gridGeometry.rect(for: m.layout.timed[0].first { $0.event.title == "Deep work" }!).midY
        m.gridMouseDown(CGPoint(x: 10, y: y))
        m.gridMouseDragged(CGPoint(x: 8, y: y + 60))
        m.edgeTick()
        #expect(!m.gridScroll.moving && m.dragPreview?.day == date(m, 9, 28))
        m.setMode(.month)
        #expect(m.press == nil && m.dragPreview == nil)
    }

    @Test func aStepRightAfterAFlickWins() {
        let m = model()
        m.gridScroll.drag(by: -0.3)
        m.gridScroll.release(v: 12)
        m.goToToday()
        settle(m)
        #expect(m.visibleStart == date(m, 9, 28))
    }

    @Test func arrowsSkipAHiddenWeekend() {
        let m = model()
        m.settings.hideWeekends = true
        m.select(eventID: m.layout.timed[4].last!.event.id)
        for _ in 0..<4 { m.walkSelection(dx: 1, dy: 0) }
        #expect(m.settings.hideWeekends && !m.math.isWeekend(m.selectedEvent!.start))
    }

    @Test func optionDragsACopyIntoTheLane() {
        let m = model()
        let pe = m.layout.timed[2].first { $0.event.title == "Reading" }!, r = m.gridGeometry.rect(for: pe)
        m.gridMouseDown(CGPoint(x: r.midX, y: r.midY))
        m.gridMouseDragged(CGPoint(x: r.midX + 150, y: -20), option: true)
        #expect(m.gridDay(date(m, 9, 30)).events.contains { $0.event.id == pe.event.id })
        m.gridMouseUp(.zero, option: true)
        #expect(m.event(id: pe.event.id)?.start == pe.event.start)
        #expect(m.layout.allDay.placements.contains { $0.firstDay == 3 && m.layout.allDayEvents[$0.id]?.title == "Reading" })
    }

    @Test func anyNumberOfDaysAndNoWeekends() {
        let m = model()
        m.settings.hideWeekends = true
        #expect(m.visibleDays.count == 5 && m.visibleDays.last == date(m, 10, 2))
        m.next()
        #expect(m.visibleStart == date(m, 10, 5))
        m.setMode(.custom(9))
        #expect(m.visibleDays.count == 9 && !m.visibleDays.contains { m.math.isWeekend($0) } && m.visibleStart == date(m, 10, 5))
        m.previous()
        #expect(m.visibleStart == date(m, 9, 22))
        let sunday = m.store.events(in: DateInterval(start: date(m, 10, 4), end: date(m, 10, 5))).first { m.math.isSameDay($0.start, date(m, 10, 4)) }!
        m.openSearchResult(sunday)
        #expect(!m.settings.hideWeekends && m.visibleDays.contains(date(m, 10, 4)))
        m.setMode(.day)
        #expect(m.visibleDays == [date(m, 10, 4)])
    }

    @Test func arrowsPastTheEdgeScrollOnlyAsFarAsNeeded() {
        let m = model()
        m.reveal(date(m, 10, 6))
        #expect(m.visibleStart == date(m, 9, 30))
        m.reveal(date(m, 9, 29))
        #expect(m.visibleStart == date(m, 9, 29))
        m.reveal(date(m, 10, 1))
        #expect(m.visibleStart == date(m, 9, 29))
    }

    // MARK: Jumps

    /// What a jump does not need at once comes a moment later, also when the jumps go on.
    @Test(arguments: [ViewMode.week, .month]) func theMiniMonthFollowsAJump(mode: ViewMode) async throws {
        let m = makeModel()
        m.setMode(mode)
        let mini = m.miniMonth, band = m.miniBand
        for _ in 0..<6 { m.next() }
        #expect(m.miniMonth == mini && m.miniBand == band)
        try await waitOnMainLoop("the mini month followed") { m.miniMonth == m.math.startOfMonth(m.periodMonth) && m.miniBand != band }
    }

    // MARK: Month view

    func month() -> AppModel { let m = model(); m.setMode(.month); return m }

    @Test func theMonthScrollsByWeeksWithoutAReload() {
        let m = month(), reloads = m.reloadCount
        #expect(m.visibleDays.first == date(m, 9, 28) && m.visibleDays.count == 42 && m.chromeTitle.main == "October")
        m.gridScroll.drag(by: -2)
        #expect(m.visibleDays.first == date(m, 10, 12) && m.chromeTitle.main == "October")      // third row: Thu 29 October
        m.gridScroll.drag(by: -1)
        #expect(m.chromeTitle.main == "November" && m.reloadCount == reloads)                     // third row: Thu 5 November
        m.gridScroll.release(v: 0); settle(m)
        m.storeChanged()
        #expect(m.visibleDays.first == date(m, 10, 19) && m.gridScroll.lead == m.stripColumn(of: date(m, 10, 19)))
        m.next(); settle(m)
        #expect(m.visibleDays.first == date(m, 11, 30) && m.chromeTitle.main == "December")       // J: the month after the one in the title
    }

    /// The month rule must name the month whose first is in the top row, for every month and every first weekday.
    @Test(arguments: [1, 2, 7]) func aMonthOpenedAtItsFirstWeekIsTheOneInTheTitle(firstWeekday: Int) {
        let m = month()
        m.settings.firstWeekday = firstWeekday
        for i in 0..<48 {
            let first = m.math.addMonths(date(m, 1, 1), i)
            m.go(to: m.math.addDays(first, i % 28))
            #expect(m.visibleStart == first && m.visibleDays.contains(first) && m.visibleDays.first == m.math.startOfWeek(first))
        }
    }

    @Test func leavingAScrolledMonthGoesToTheMonthInTheTitle() {
        let m = month()
        m.gridScroll.drag(by: -4); m.gridScroll.release(v: 0); settle(m)
        #expect(m.chromeTitle.main == "November")
        m.setMode(.week)
        #expect(m.visibleDays.contains(date(m, 11, 1)))
    }

    // Review of the month view

    @Test func keysStartFromWhatIsOnScreenInAScrolledMonth() throws {
        let m = month()
        for d in [20, 22] { try m.store.create(CalendarEvent(calendarID: DemoDataV4.club, title: "D\(d)", start: m.math.date(on: date(m, 10, d), minutes: 600), end: m.math.date(on: date(m, 10, d), minutes: 660)), notify: false) }
        m.reload()
        m.gridScroll.drag(by: -3); m.gridScroll.release(v: 0); settle(m)      // from 19 October, titled November
        m.select(eventID: m.shownEvents(in: DateInterval(start: date(m, 10, 20), end: date(m, 10, 21))).first!.id)
        m.walkSelection(dx: 1, dy: 0)
        #expect(m.selectedEvent?.title == "D22" && m.visibleDays.first == date(m, 10, 19))
        m.deselect()
        m.showCursor()
        #expect(m.gridCursor?.day == date(m, 11, 1) && m.visibleDays.first == date(m, 10, 19))
    }

    @Test func changingTheViewStaysNearWhatIsOnScreen() {
        let m = month()
        m.gridScroll.drag(by: -2); m.gridScroll.release(v: 0); settle(m)      // from 12 October, still titled October
        m.setMode(.week)
        #expect(m.visibleStart == date(m, 10, 12))
        m.go(to: date(m, 9, 28)); m.setMode(.month)
        #expect(m.chromeTitle.main == "October")                               // as the week's title said
    }

    @Test func aHiddenWeekendComesBackForAnEventOpenedFromTheMonth() {
        let m = model()
        m.settings.hideWeekends = true
        m.setMode(.month)
        let sunday = m.shownEvents(in: DateInterval(start: date(m, 10, 4), end: date(m, 10, 5))).first { !$0.isAllDay }!
        m.openSearchResult(sunday)
        #expect(m.viewMode == .week && !m.settings.hideWeekends && m.visibleDays.contains(date(m, 10, 4)))
        m.settings.hideWeekends = true
        m.setMode(.month); m.select(eventID: sunday.id); m.setMode(.week)
        #expect(!m.settings.hideWeekends && m.visibleDays.contains(date(m, 10, 4)))
    }

    @Test func aTimedEventOverSeveralDaysIsOneBar() throws {
        let m = month()
        let start = m.math.date(on: date(m, 10, 6), minutes: 600)
        try m.store.create(CalendarEvent(calendarID: DemoDataV4.club, title: "Trip", start: start, end: m.math.addDays(start, 2)), notify: false)
        m.reload()
        let items = m.monthLayout(date(m, 10, 5), size: CGSize(width: 700, height: 120)).items.filter { $0.event?.title == "Trip" }
        #expect(items.count == 1 && items.first?.kind == .bar && items.first?.rect.width == 3 * 100 - 8)
    }

    /// 818 pt for the days: the column covers the last three of a week.
    func narrowModel() -> AppModel {
        let m = model()
        m.gridScroll.startClock = nil
        m.setGridWidth(818)
        m.setNarrow(true)
        return m
    }
    func open(_ m: AppModel, _ month: Int, _ day: Int) {
        m.select(eventID: m.dayLayout(date(m, month, day)).timed.first?.event.id)
        m.fitRoom()
    }

    @Test func inANarrowWindowTheOpenEventIsNotUnderTheColumn() {
        let m = narrowModel()
        open(m, 10, 1)
        #expect(m.selectedEventID != nil && m.visibleStart == date(m, 9, 28), "Thursday is in sight")
        open(m, 10, 2)
        #expect(m.visibleStart == date(m, 9, 29), "Friday needs one day")
        open(m, 10, 3)
        #expect(m.visibleStart == date(m, 9, 30))
        open(m, 10, 1)
        #expect(m.visibleStart == date(m, 9, 30), "it is in sight here too")
        m.deselect(); m.fitRoom()
        #expect(m.visibleStart == date(m, 9, 28) && m.gridScroll.lead == m.strip.index(of: date(m, 9, 28)))
        // another number of days fits after the window changed: the way back stays known
        m.setMode(.custom(7))
        m.lead(from: date(m, 9, 28)); m.reload()
        open(m, 10, 2)
        m.setGridWidth(500); m.setGridWidth(818)
        m.deselect(); m.fitRoom()
        #expect(m.visibleStart == date(m, 9, 28))
        m.setMode(.week)
        // gone somewhere else meanwhile: nothing brings it back
        open(m, 10, 2); m.next(); m.deselect(); m.fitRoom()
        #expect(m.visibleStart == date(m, 10, 6))
    }

    @Test func inANarrowMonthTheDaysSlideUnderTheColumn() {
        let m = narrowModel()
        m.setMode(.month)
        open(m, 9, 28)
        #expect(m.selectedEventID != nil && m.gridState.monthShift == 0)
        open(m, 10, 2)
        let friday = m.gridState.monthShift
        #expect(friday > 0 && friday < 300)
        open(m, 10, 1)
        #expect(m.gridState.monthShift == friday, "in sight already")
        m.deselect(); m.fitRoom()
        #expect(m.gridState.monthShift == 0)
    }

    @Test func aWideWindowMovesNothingForAnEvent() {
        let m = narrowModel()
        open(m, 10, 2)
        m.setNarrow(false); m.fitRoom()
        #expect(m.visibleStart == date(m, 9, 28) && m.selectedEventID != nil)
        open(m, 10, 3)
        #expect(m.visibleStart == date(m, 9, 28))
    }
}

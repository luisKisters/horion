import Testing
import Foundation
import HorionKit
@testable import Horion

@MainActor
@Suite("All-day events: ends, and days side by side")
struct AllDayDragTests {
    func model() -> AppModel {
        let m = makeModel()
        m.gridGeometry = GridGeometry(dayWidth: 150, hourHeight: 46, dayCount: 7)
        return m
    }
    func date(_ m: AppModel, _ month: Int, _ day: Int) -> Date { m.math.date(year: 2026, month: month, day: day) }
    func x(_ column: Double) -> CGPoint { CGPoint(x: column * 150, y: -20) }
    /// A one-day event of my own on Tuesday 29 September.
    func add(_ m: AppModel, _ change: (inout CalendarEvent) -> Void = { _ in }) throws -> CalendarEvent {
        var e = CalendarEvent(calendarID: m.store.defaultCalendarID ?? "", title: "Fair", start: date(m, 9, 29), end: date(m, 9, 30), isAllDay: true)
        change(&e)
        let saved = try m.store.create(e, notify: false)
        m.storeChanged()
        return saved
    }
    func pull(_ m: AppModel, _ id: String, _ edge: GridHit.Edge, from: Double, to: Double) {
        m.laneDragBegan(id: id, at: x(from), edge: edge)
        m.gridMouseDragged(x(to))
        m.gridMouseUp(.zero)
    }

    @Test func pullingTheEndMakesItLongerAndOneUndoTakesItBack() throws {
        let m = model(), e = try add(m)
        m.laneDragBegan(id: e.id, at: x(1.85), edge: .bottom)
        m.gridMouseDragged(x(3.5))
        let columns = m.stripAllDay.first..<(m.stripAllDay.first + m.stripAllDay.layout.dayCount)
        let shown = m.allDayLayout(columns, drag: m.dragPreview).layout.placements.filter { $0.id == e.id }
        #expect(shown.count == 1 && shown.first?.span == 3, "the lane shows it once, as long as it will be")
        #expect(m.event(id: e.id)?.end == e.end, "nothing is saved while it is held")
        m.gridMouseUp(.zero)
        #expect(m.event(id: e.id)?.start == e.start && m.event(id: e.id)?.end == date(m, 10, 2) && m.event(id: e.id)?.isAllDay == true)
        #expect(m.toast?.text == "Ends Thu 1 Oct" && m.toast?.undo == true)
        m.undo()
        #expect(m.event(id: e.id)?.end == e.end)
    }

    @Test func pullingTheStartMovesOnlyTheStart() throws {
        let m = model(), e = try add(m)
        pull(m, e.id, .top, from: 1.05, to: 0.5)
        #expect(m.event(id: e.id)?.start == date(m, 9, 28) && m.event(id: e.id)?.end == e.end)
        #expect(m.toast?.text == "Starts Mon 28 Sep")
    }

    @Test func anEndOnAHiddenWeekendStaysWhenItIsOnlyTouched() throws {
        let m = model(), e = try add(m) { $0.start = date(m, 10, 2); $0.end = date(m, 10, 5) }
        m.settings.hideWeekends = true
        pull(m, e.id, .bottom, from: 4.85, to: 4.6)
        #expect(m.event(id: e.id)?.end == e.end)
        pull(m, e.id, .bottom, from: 4.85, to: 3.5)
        #expect(m.event(id: e.id)?.start == e.start && m.event(id: e.id)?.end == date(m, 10, 3))
    }

    @Test func escWhilePullingChangesNothing() throws {
        let m = model(), e = try add(m)
        m.laneDragBegan(id: e.id, at: x(1.85), edge: .bottom)
        m.gridMouseDragged(x(4.5))
        #expect(m.press(.escape) && m.press == nil && m.dragPreview == nil && m.event(id: e.id)?.end == e.end)
    }

    @Test func aRepeatingEventAsksWhichOnes() throws {
        let m = model(), e = try add(m) { $0.recurrence = Recurrence(frequency: .weekly) }
        let first = m.stripAllDay.events.values.first { $0.title == e.title && $0.start == e.start }!
        let hours = CGPoint(x: 375, y: m.gridGeometry.yPos(600))
        let drags: [(edge: GridHit.Edge?, to: CGPoint)] = [(.bottom, x(2.5)), (nil, x(3.5)), (nil, hours)]
        for (edge, to) in drags {
            m.laneDragBegan(id: first.id, at: x(1.85), edge: edge)
            m.gridMouseDragged(to)
            m.gridMouseUp(.zero)
            #expect(m.overlay == .editRecurring(first.id))
            m.chooseEdit(first.id, .cancel)
            #expect(m.event(id: first.id)?.start == e.start && m.event(id: first.id)?.end == e.end && m.event(id: first.id)?.isAllDay == true)
        }
    }

    @Test func anEventWithGuestsWaitsForItsMail() {
        let m = model()
        let pe = m.layout.timed[6].first { $0.event.title == "Flat dinner" }!, r = m.gridGeometry.rect(for: pe)
        m.gridMouseDown(CGPoint(x: r.midX, y: r.maxY - 10))
        m.gridMouseDragged(CGPoint(x: r.midX, y: -20))
        m.gridMouseUp(.zero)
        #expect(m.edits.unsent[pe.event.id]?.edited.isAllDay == true && m.edits.unsent[pe.event.id]?.base.isAllDay == false)
        pull(m, pe.event.id, .bottom, from: 6.8, to: 6.8)
        pull(m, pe.event.id, .top, from: 6.05, to: 5.5)
        #expect(m.edits.unsent[pe.event.id]?.edited.start == date(m, 10, 3) && m.edits.unsent[pe.event.id]?.edited.end == date(m, 10, 5))
    }

    /// The panel shows what a drop would save, in the hours, in the lane and in the month.
    @Test func theHeldEventIsWhatTheDropSaves() throws {
        let m = model(), e = try add(m)
        let pe = m.layout.timed[2].first { $0.event.title == "Reading" }!, r = m.gridGeometry.rect(for: pe)
        func drop(_ id: String) {
            let held = m.heldEvent
            #expect(held != nil && held?.start != m.event(id: id)?.start || held?.end != m.event(id: id)?.end)
            m.gridMouseUp(.zero)
            #expect(m.event(id: id)?.start == held?.start && m.event(id: id)?.end == held?.end && m.event(id: id)?.isAllDay == held?.isAllDay)
            #expect(m.heldEvent == nil)
        }
        m.gridMouseDown(CGPoint(x: r.midX, y: r.midY)); m.gridMouseDragged(CGPoint(x: r.midX + 150, y: r.midY + 46)); drop(pe.event.id)
        m.laneDragBegan(id: e.id, at: x(1.85), edge: .bottom); m.gridMouseDragged(x(3.5)); drop(e.id)
        m.laneDragBegan(id: e.id, at: x(1.5)); m.gridMouseDragged(CGPoint(x: 600, y: 300)); drop(e.id)
    }

    @Test func anEventHeldAtTheEdgeForMonthsIsNotLost() {
        let m = model()
        let pe = m.layout.timed[2].first { $0.event.title == "Reading" }!, r = m.gridGeometry.rect(for: pe)
        m.gridMouseDown(CGPoint(x: r.midX, y: r.midY))
        m.gridMouseDragged(CGPoint(x: 6.9 * 150, y: r.midY))
        for _ in 0..<20 { m.gridScroll.nudge(by: 14); m.gridScroll.finish() }
        m.gridMouseUp(.zero)
        #expect(m.event(id: pe.event.id).map { m.math.daysBetween(pe.event.start, $0.start) } == 284)
    }

    @Test func aReadOnlyEventStays() {
        let m = model()
        guard let e = m.stripAllDay.events.values.first(where: { !m.isWritable($0) }) else { return }
        m.laneDragBegan(id: e.id, at: x(1), edge: .bottom)
        #expect(m.press == nil)
    }

    @Test func theToastSaysAllDay() throws {
        let m = model(), e = try add(m)
        var timed = e; timed.isAllDay = false; timed.start = m.math.date(on: e.start, minutes: 600); timed.end = timed.start.addingTimeInterval(3600)
        #expect(m.undoToastText(old: timed, new: e) == "Moved to Tue 29 Sep, all day")
        #expect(m.undoToastText(old: e, new: timed) == "Moved to Tue 29 Sep, 10:00")
    }

    @Test func aNumberOfDaysStartsTodayOrUnderTheCursor() {
        let m = model()
        m.setNow(m.math.date(on: date(m, 9, 30), minutes: 600))
        m.handle(.viewDays(3))
        #expect(m.visibleDays == [date(m, 9, 30), date(m, 10, 1), date(m, 10, 2)])
        m.handle(.viewWeek)
        #expect(m.visibleStart == date(m, 9, 28) && m.visibleDays.count == 7)
        m.placeCursor(day: date(m, 10, 2), minute: 600)
        m.handle(.viewDays(4))
        #expect(m.visibleStart == date(m, 10, 2) && m.visibleDays.count == 4)
        m.gridCursor = nil
        m.handle(.viewWeek); m.next()
        m.handle(.viewDays(2))
        #expect(m.visibleStart == date(m, 10, 5), "today is not on screen: the reader keeps the place")
    }

    @Test func aNarrowWindowShowsFewerAndGivesThemBack() {
        let m = model()
        m.setGridWidth(1100)
        m.setNow(m.math.date(on: date(m, 9, 28), minutes: 600))
        m.handle(.viewDays(9))
        #expect(m.visibleDays.count == 9 && m.visibleStart == date(m, 9, 28))
        m.placeCursor(day: date(m, 10, 6), minute: 600)
        m.setGridWidth(600)
        #expect(m.visibleDays.count == 7 && m.visibleDays.last == date(m, 10, 6), "the cursor's day stays in sight")
        m.setGridWidth(650)
        #expect(m.visibleDays.count == 8 && m.visibleDays.last == date(m, 10, 6), "a little wider: still in sight")
        m.gridCursor = nil
        m.setGridWidth(600)
        m.setGridWidth(1100)
        #expect(m.visibleDays.count == 9 && m.visibleStart == date(m, 9, 28))
        m.handle(.viewWeek)
        m.setGridWidth(400)
        #expect(m.visibleDays.count == 7, "the week is always the week")
    }
}

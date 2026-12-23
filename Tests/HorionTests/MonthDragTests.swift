import Testing
import Foundation
import HorionKit
@testable import Horion

@MainActor
@Suite("The month as a place to work")
struct MonthDragTests {
    let m = makeModel()
    let start = DemoDataV4.weekStart
    /// Rows of 134 pt, as at 1440 x 900.
    init() {
        m.setMode(.month)
        m.gridState.monthFrame = CGRect(x: 8, y: 90, width: 1050, height: 804)
    }
    func day(_ month: Int, _ d: Int) -> Date { DemoDataV4.day(month, d) }
    func point(_ title: String) throws -> CGPoint {
        for row in 0..<6 {
            let lay = m.monthLayout(m.math.addDays(start, row * 7), size: CGSize(width: 1050, height: 134))
            if let it = lay.items.first(where: { $0.event?.title == title }) { return CGPoint(x: it.rect.minX + 20, y: it.rect.midY + CGFloat(row) * 134) }
        }
        throw Missing()
    }
    struct Missing: Error {}
    /// The middle of a day: row, column.
    func cell(_ row: Int, _ col: Int) -> CGPoint { CGPoint(x: 150 * Double(col) + 75, y: 134 * Double(row) + 120) }
    func drag(_ title: String, to p: CGPoint, option: Bool = false) throws -> String {
        let from = try point(title)
        _ = m.monthDragBegan(from)
        let id = try #require(m.press.flatMap { if case .event(let id, _, _, _, _) = $0.hit { id } else { nil } })
        m.monthDragged(p, option: option)
        return id
    }

    @Test func aDayUsesItsHeight() {
        let lay = m.monthLayout(start, size: CGSize(width: 1050, height: 134))
        let rows = Set(lay.items.filter { $0.kind != .number }.map(\.rect.minY)).sorted()
        #expect(rows.count == 5 && lay.items.allSatisfy { $0.rect.maxY <= 132 })
        #expect(zip(rows, rows.dropFirst()).allSatisfy { $1 - $0 >= 20 })
        #expect(m.monthLayout(start, size: CGSize(width: 1050, height: 113)).items.allSatisfy { $0.rect.maxY <= 111 })
    }

    @Test func aDraggedEventKeepsItsTimeAndOneUndoTakesItBack() throws {
        let id = try drag("Standup", to: cell(1, 3)), old = m.event(id: id)!
        #expect(m.monthLayout(m.math.addDays(start, 7), size: CGSize(width: 1050, height: 134)).items.contains { $0.event?.id == id && $0.day == day(10, 8) })
        #expect(!m.monthLayout(start, size: CGSize(width: 1050, height: 134)).items.contains { $0.event?.id == id })
        #expect(m.event(id: id)!.start == old.start)                     // not saved before it is let go
        m.gridMouseUp(cell(1, 3), option: false)
        let e = m.event(id: id)!
        #expect(e.start == m.math.date(on: day(10, 8), minutes: 600) && e.end == m.math.date(on: day(10, 8), minutes: 630) && m.dragPreview == nil)
        m.undo()
        #expect(m.event(id: id)!.start == old.start && m.event(id: id)!.end == old.end)
    }

    @Test func theTimeStaysWhenTheClocksChange() throws {
        let id = try drag("Standup", to: cell(4, 0))                     // 26 October, the day after
        m.gridMouseUp(.zero, option: false)
        #expect(m.event(id: id)!.start == m.math.date(on: day(10, 26), minutes: 600))
    }

    @Test func aBarMovesFromTheDayItWasTakenBy() throws {
        let from = try point("Alex away")                                // Fri 2 to Sun 4
        _ = m.monthDragBegan(CGPoint(x: from.x + 150, y: from.y))            // taken by the Saturday
        m.monthDragged(cell(1, 5), option: false)
        m.gridMouseUp(.zero, option: false)
        let e = m.selectedEvent!
        #expect(e.title == "Alex away" && e.isAllDay && e.start == day(10, 9) && e.end == day(10, 12))
    }

    @Test func escPutsItBackAndTheRestOfTheDragDoesNothing() throws {
        let id = try drag("Standup", to: cell(2, 2)), old = m.event(id: id)!
        #expect(m.press(.escape) && m.dragPreview == nil)
        m.monthDragged(cell(3, 3), option: false); m.gridMouseUp(.zero, option: false)
        #expect(m.event(id: id)!.start == old.start && m.dragPreview == nil)
    }

    @Test func aRepeatingEventAsksWhichOnes() throws {
        let m = AppModel(store: DemoStore(around: true), options: LaunchOptions.parse(["Horion", "--demo", "--freeze-clock"]), persist: false)
        m.setMode(.month)
        m.gridState.monthFrame = CGRect(x: 8, y: 90, width: 1050, height: 804)
        let it = try #require(m.monthLayout(m.math.addDays(start, 7), size: CGSize(width: 1050, height: 134)).items.first { $0.event?.title == "Long run" })
        _ = m.monthDragBegan(CGPoint(x: it.rect.midX, y: it.rect.midY + 134)); m.monthDragged(cell(1, 5), option: false)
        m.gridMouseUp(.zero, option: false)
        let id = it.event!.id
        #expect(m.overlay == .editRecurring(id))
        m.chooseEdit(id, .this)
        #expect(m.event(id: id)!.start == m.math.date(on: day(10, 10), minutes: 585))
    }

    @Test func anEventWithGuestsWaitsForSend() throws {
        m.gridState.monthFrame.size.height = 3000
        let it = try #require(m.monthLayout(start, size: CGSize(width: 1050, height: 500)).items.first { $0.event?.title == "Pitch rehearsal" })
        _ = m.monthDragBegan(CGPoint(x: it.rect.midX, y: it.rect.midY)); m.monthDragged(CGPoint(x: 75, y: 750), option: false)
        m.gridMouseUp(.zero, option: false)
        #expect(m.panelState.unsent[it.event!.id]?.edited.start == m.math.date(on: day(10, 5), minutes: 900))
    }

    @Test func optionLeavesTheEventAndMakesACopy() throws {
        let id = try drag("Standup", to: cell(1, 3), option: true), old = m.event(id: id)!
        m.gridMouseUp(.zero, option: true)
        #expect(m.event(id: id)!.start == old.start && m.selectedEvent!.id != id && m.selectedEvent!.start == m.math.date(on: day(10, 8), minutes: 600))
    }

    @Test func whatIsDraggedShowsOnAFullDay() throws {
        let id = try drag("Standup", to: cell(0, 2))
        #expect(m.monthLayout(start, size: CGSize(width: 1050, height: 134)).items.contains { $0.event?.id == id && $0.day == day(9, 30) })
    }

    @Test func aBarIsInSightOnADayFullOfBars() throws {
        let id = try drag("Quarterly check-in", to: cell(0, 5))          // 3 October has 8 bars
        let items = m.monthLayout(start, size: CGSize(width: 1050, height: 134)).items
        #expect(items.contains { $0.kind == .bar && $0.event?.id == id && $0.day == day(10, 3) })
        let bars = items.filter { $0.kind == .bar }
        for (i, a) in bars.enumerated() { for b in bars[(i + 1)...] { #expect(!a.rect.intersects(b.rect)) } }
    }

    @Test func anUnsavedEventWithGuestsAsksBeforeAnotherOneIsDragged() throws {
        m.createAllDay(on: day(10, 8))
        m.updateSelected { $0.title = "Party"; $0.attendees = [Attendee(email: "lea.brandt@example.org", name: nil, isOrganizer: false, isMe: false, status: .needsAction)] }
        let from = try point("Standup")
        #expect(m.monthDragBegan(from) && m.overlay != nil && m.press == nil)
    }

    @Test func nothingToDragOnFreeSpace() {
        #expect(!m.monthDragBegan(cell(3, 3)) && m.press == nil)
    }

    @Test func allEventsMadeAllDayKeepWholeDays() throws {
        let store = DemoStore(around: true), all = store.events(in: DateInterval(start: start, end: day(11, 9))).filter { $0.title == "Long run" }
        var e = all[0]
        e.isAllDay = true; e.start = day(10, 4); e.end = day(10, 5)
        try store.update(e, span: .all)
        let after = store.events(in: DateInterval(start: start, end: day(11, 9))).filter { $0.title == "Long run" }
        #expect(after.count == all.count && after.map(\.start) == [day(10, 4), day(10, 11), day(10, 18), day(10, 25), day(11, 1), day(11, 8)])
        #expect(after.allSatisfy { $0.end == m.math.addDays($0.start, 1) })
    }

    @Test func heldAtTheBottomTheWeeksGoBy() throws {
        let id = try drag("Standup", to: CGPoint(x: 75, y: 800))
        #expect(m.gridState.pointer.edge == 1 && m.dragPreview?.day == day(11, 2))
        m.edgeTick()
        #expect(m.visibleDays[0] == day(10, 5) && m.dragPreview?.day == day(11, 9))
        m.gridMouseUp(.zero, option: false)
        #expect(m.event(id: id)!.start == m.math.date(on: day(11, 9), minutes: 600) && m.gridState.pointer.edge == 0)
    }

    @Test func anEventCarriedMonthsAwayIsNotLost() throws {
        let id = try drag("Standup", to: CGPoint(x: 75, y: 800))
        for _ in 0..<25 { m.edgeTick() }
        m.gridMouseUp(.zero, option: false)
        #expect(m.event(id: id)?.start == m.math.date(on: m.math.addDays(day(11, 2), 175), minutes: 600))
    }

    @Test func everyDayOfTheDemoMonthHasSomethingToSee() {
        let events = DemoStore(around: true).events(in: DateInterval(start: start, end: day(11, 1)))
        #expect(Set(events.map(\.id)).count == events.count)
        for i in 0..<34 { let d = m.math.addDays(start, i); #expect(events.contains { $0.touches(DateInterval(start: d, end: m.math.addDays(d, 1))) }, "\(d)") }
    }
}

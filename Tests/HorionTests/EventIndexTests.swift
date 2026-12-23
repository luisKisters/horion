import Testing
import Foundation
@testable import Horion
@testable import HorionKit

/// A store that reads in the background, like EventKit: a read answers when the test lets it (`release`).
@MainActor
final class SlowStore: CalendarStore {
    var list: [CalendarEvent] = []
    var readsInBackground: Bool { true }
    private(set) var direct: [DateInterval] = [], background: [DateInterval] = []
    private var waiting: [CheckedContinuation<Void, Never>] = []
    var holds = true

    let accounts = [CalendarAccount(id: "a", name: "a", calendars: [CalendarInfo(id: "c", accountID: "a", title: "c", colorHex: "#5B8DEF")])]
    var teammates: [Teammate] { [] }
    var authorization: StoreAuthorization { .authorized }
    var defaultCalendarID: String? { "c" }
    var canEditParticipants: Bool { false }
    var onChange: (() -> Void)?
    func requestAccess() async {}
    func refresh() {}
    func events(in range: DateInterval) -> [CalendarEvent] { direct.append(range); return list.filter { $0.touches(range) } }
    func loadEvents(in range: DateInterval) async -> [CalendarEvent] {
        background.append(range)
        let found = list.filter { $0.touches(range) }      // as the store is when the read begins
        // endless reading must fail its test, not hang the run
        if holds || background.count > 100 { await withCheckedContinuation { waiting.append($0) } }
        return found
    }
    func teammateEvents(_ email: String, in range: DateInterval) -> [CalendarEvent] { [] }
    func create(_ event: CalendarEvent, notify: Bool) throws -> CalendarEvent { list.append(event); return event }
    func update(_ event: CalendarEvent, base: CalendarEvent?, span: EditSpan, notify: Bool, done: (@MainActor (String?) -> Void)?) throws -> CalendarEvent { list = list.map { $0.id == event.id ? event : $0 }; return event }
    func delete(_ event: CalendarEvent, span: EditSpan, notify: Bool) throws { list.removeAll { span.covers($0, of: event) } }
    func occurrence(of event: CalendarEvent, after: Bool) -> CalendarEvent? { list.occurrence(of: event, after: after) }
    func restoreDeletedSeries(_ event: CalendarEvent) {}

    /// Lets every read answer, also the ones that start because of an answer.
    func settle() async {
        holds = false
        for _ in 0..<200 {
            let w = waiting; waiting = []
            for c in w { c.resume() }
            await Task.yield()
        }
    }
}

@MainActor
@Suite("Event index")
struct EventIndexTests {
    let math = DemoDataV4.math
    var monday: Date { math.startOfWeek(DemoDataV4.now) }
    func event(_ id: String, day: Int, days: Int = 0, hour: Int = 9) -> CalendarEvent {
        let start = math.date(on: math.addDays(monday, day), minutes: hour * 60)
        return CalendarEvent(id: id, calendarID: "c", title: id, start: start, end: math.addDays(start, days).addingTimeInterval(3600))
    }
    func week(_ n: Int = 0) -> DateInterval { DateInterval(start: math.addDays(monday, 7 * n), end: math.addDays(monday, 7 * n + 7)) }
    func index(_ list: [CalendarEvent]) async -> (EventIndex, SlowStore) {
        let s = SlowStore(); s.list = list
        let i = EventIndex(store: s, math: math)
        i.show(week())
        await s.settle()
        return (i, s)
    }

    @Test func theFirstDaysAreReadAtOnceAndTheRestAhead() async {
        let s = SlowStore(); s.list = [event("now", day: 2), event("later", day: 30)]
        let i = EventIndex(store: s, math: math)
        i.show(week())
        #expect(s.direct == [week()] && i.events(on: math.addDays(monday, 2)).map(\.id) == ["now"])
        #expect(!i.isLoaded(math.addDays(monday, 30)))
        await s.settle()
        #expect(i.isLoaded(math.addDays(monday, 48)) && !i.isLoaded(math.addDays(monday, 49)) && i.event(id: "later") != nil)
        // a week on: nothing to read. Near the edge: only the missing days
        let reads = s.background.count
        i.show(week(1)); await s.settle()
        #expect(s.background.count == reads && s.direct.count == 1)
        i.show(week(5)); await s.settle()
        #expect(s.background.dropFirst(reads).map(\.start) == [math.addDays(monday, 49)])
        // far away: the first days go
        i.show(week(20)); await s.settle()
        #expect(i.isLoaded(monday), "not during the jump")
        i.dropFar()
        #expect(!i.isLoaded(monday) && i.event(id: "now") == nil)
    }

    /// Its first days are let go, its last ones stay.
    @Test func aLongEventStaysKnownWhileOneOfItsDaysDoes() async {
        let (i, s) = await index([event("now", day: 1), event("term", day: 1, days: 60)])
        i.show(week(18)); await s.settle()
        i.dropFar()
        #expect(!i.isLoaded(math.addDays(monday, 1)) && i.isLoaded(math.addDays(monday, 40)))
        #expect(i.event(id: "now") == nil && i.event(id: "term") != nil)
        i.show(week(40)); await s.settle()
        i.dropFar()
        #expect(i.event(id: "term") == nil)
    }

    /// Review of HORION-64: the far first days had not heard of the deletion yet, and brought the event back when they were let go.
    @Test func aLongEventDeletedElsewhereDoesNotComeBack() async {
        let (i, s) = await index([event("term", day: 1, days: 60)])
        i.show(week(8)); await s.settle()
        s.list = []
        i.storeChanged(); await s.settle()
        i.show(week(16)); await s.settle()
        i.dropFar()
        #expect(!i.isLoaded(math.addDays(monday, 1)) && i.event(id: "term") == nil)
    }

    @Test func anEventOverSeveralDaysIsOnEachAndOnceInARange() async {
        let (i, _) = await index([event("trip", day: 1, days: 2)])
        #expect((0...4).map { i.events(on: math.addDays(monday, $0)).count } == [0, 1, 1, 1, 0])
        #expect(i.events(in: week()).map(\.id) == ["trip"])
        #expect(i.events(in: DateInterval(start: math.addDays(monday, 2), end: math.addDays(monday, 7))).map(\.id) == ["trip"])
    }

    @Test func aChangeKeepsTheOldDaysAndTouchesOnlyTheChangedOnes() async {
        let (i, s) = await index([event("a", day: 1), event("b", day: 3)])
        let a = i.generation(of: math.addDays(monday, 1)), b = i.generation(of: math.addDays(monday, 3))
        var told = 0
        i.onChange = { told += 1 }
        s.holds = true
        s.list[0].title = "a, renamed"
        i.storeChanged()
        await Task.yield()
        #expect(i.event(id: "a")?.title == "a", "the old day stays until the new one is there")
        await s.settle()
        #expect(i.event(id: "a")?.title == "a, renamed" && told == 1)
        #expect(i.generation(of: math.addDays(monday, 1)) != a && i.generation(of: math.addDays(monday, 3)) == b)
        // a notice that brought nothing: nobody is told
        i.storeChanged(); await s.settle()
        #expect(told == 1)
        // deleted: also gone by id
        s.list.removeFirst()
        i.storeChanged(); await s.settle()
        #expect(i.event(id: "a") == nil && told == 2)
    }

    /// A read that began before our own write and ends after it must not show the old state again.
    @Test func aReadFromBeforeAWriteDoesNotBringTheOldStateBack() async {
        let (i, s) = await index([event("a", day: 1)])
        s.holds = true
        i.storeChanged()
        for _ in 0..<5 { await Task.yield() }      // the read has begun
        s.list[0].title = "written"
        i.written()
        #expect(i.event(id: "a")?.title == "written")
        var seen: Set<String> = []
        i.onChange = { seen.insert(i.event(id: "a")?.title ?? "gone") }
        await s.settle()
        #expect(i.event(id: "a")?.title == "written" && !seen.contains("a"))
    }

    @Test func aSearchReadsAYearOnceAndIsPatched() async {
        let (i, s) = await index([event("far", day: 300)])
        let now = math.addDays(monday, 2)
        #expect(i.searchable(around: now).isEmpty)
        await s.settle()
        #expect(i.searchable(around: now).map(\.id) == ["far"])
        let reads = s.background.count
        _ = i.searchable(around: now); await s.settle()
        #expect(s.background.count == reads)
        s.list.append(event("new", day: 200))
        i.storeChanged()
        #expect(i.searchable(around: now).map(\.id) == ["far"], "the old corpus stays in use")
        await s.settle()
        #expect(i.searchable(around: now).map(\.id) == ["new", "far"])
    }

    /// Review of HORION-67: Google keeps an event's id when it moves. Its new day is read first, its old day later.
    @Test func anEventMovedFromAnotherWeekKeepsItsId() async {
        let (i, s) = await index([event("a", day: 20)])
        s.list = [event("a", day: 2)]
        i.storeChanged(); await s.settle()
        #expect(i.events(in: week()).map(\.id) == ["a"] && i.event(id: "a")?.start == s.list[0].start)
    }

    /// Review of HORION-67: a click on a result far away does not wait for the rest of the search.
    @Test func theViewComesBeforeTheRestOfASearch() async {
        let (i, s) = await index([])
        s.holds = true
        let reads = s.background.count
        _ = i.searchable(around: monday)
        for _ in 0..<5 { await Task.yield() }
        i.show(week(40))
        await s.settle()
        #expect(s.background.dropFirst(reads).dropFirst().first == week(40), "right after the piece that was on its way")
    }

    /// Santiago: on 6 September 2026 the clock goes from 00:00 to 01:00, so that day has no midnight.
    @Test func aDayWithoutMidnightIsReadOnce() async {
        let zone = CalendarMath(timeZone: TimeZone(identifier: "America/Santiago")!)
        let s = SlowStore(), i = EventIndex(store: s, math: zone)
        let start = zone.startOfWeek(zone.date(year: 2026, month: 8, day: 26))
        for n in 0..<8 { i.show(DateInterval(start: zone.addDays(start, 7 * n), end: zone.addDays(start, 7 * n + 7))); await s.settle() }
        #expect(s.background.count < 12 && i.isLoaded(zone.date(year: 2026, month: 9, day: 6, hour: 12)), "\(s.background.count) reads")
    }

    /// A trip that began on a day that is not loaded yet still shows on the loaded days.
    @Test func anEventFromAnUnloadedDayShowsOnTheLoadedOnes() {
        let s = SlowStore(); s.list = [event("trip", day: -1, days: 3)]
        let i = EventIndex(store: s, math: math)
        i.show(week())
        #expect(i.events(in: DateInterval(start: math.addDays(monday, -1), end: math.addDays(monday, 7))).map(\.id) == ["trip"])
    }

    func model(_ list: [CalendarEvent]) async -> (AppModel, SlowStore) {
        let s = SlowStore(); s.list = list
        let m = AppModel(store: s, options: LaunchOptions.parse(["Horion", "--demo", "--freeze-clock"]), persist: false)
        await s.settle()
        return (m, s)
    }
    /// A sync sends many notices: one read for all of them, no reload until something is new, and then one.
    @Test func manyNoticesAreOneReload() async throws {
        let (m, s) = await model([event("a", day: 1)])
        let reloads = m.reloadCount, reads = s.background.count, direct = s.direct.count, version = m.storeVersion
        for _ in 0..<20 { s.onChange?() }
        try await waitOnMainLoop("the notices start a read") { s.background.count > reads }
        await s.settle()
        let one = s.background.count - reads
        #expect(m.reloadCount == reloads && s.direct.count == direct && (1...3).contains(one), "\(one) reads")
        #expect(m.storeVersion == version + 1, "an invitation far ahead is not in the loaded days, but it shows")
        s.list[0].title = "from the sync"
        for _ in 0..<20 { s.onChange?() }
        try await waitOnMainLoop("the notices start a read") { s.background.count > reads + one }
        await s.settle()
        #expect(m.reloadCount == reloads + 1 && m.layout.timed[1].first?.event.title == "from the sync")
    }

    /// Review of HORION-64: the days far from the view are let go only after the view moved, or the event would be gone.
    @Test func anEventMovedMonthsAwayStaysKnown() async throws {
        let (m, s) = await model([event("a", day: 1)])
        s.holds = true
        var a = try #require(m.event(id: "a"))
        a.start = math.addDays(a.start, 120); a.end = math.addDays(a.end, 120)
        m.commit(a, base: a, span: .this, old: nil)
        #expect(m.event(id: "a")?.start == a.start)
        m.go(to: a.start)
        #expect(m.flatTimed.map(\.event.id) == ["a"])
        await s.settle()
    }

    /// Our own change is on the grid at once, before any background read has answered.
    @Test func anOwnWriteShowsAtOnce() async throws {
        let (m, s) = await model([event("a", day: 1), event("b", day: 1, hour: 12)])
        s.holds = true
        var a = try #require(m.event(id: "a"))
        a.start = a.start.addingTimeInterval(86400); a.end = a.end.addingTimeInterval(86400)
        m.commit(a, base: a, span: .this, old: nil)
        #expect(m.layout.timed[1].map(\.event.id) == ["b"] && m.layout.timed[2].map(\.event.id) == ["a"])
        m.delete(try #require(m.event(id: "b")), span: .this)
        #expect(m.layout.timed[1].isEmpty)
        m.undo()
        #expect(m.layout.timed[1].map(\.event.title) == ["b"] && m.selectedEvent?.title == "b")
        await s.settle()
        #expect(m.layout.timed[1].count == 1 && m.layout.timed[2].count == 1)
    }

    /// The week start and a hidden calendar are on the grid at once, before any background read has answered.
    @Test func theWeekStartAndAHiddenCalendarShowAtOnce() async throws {
        let (m, s) = await model([event("sunday", day: -1), event("a", day: 1), event("next", day: 3)])
        m.setNow(monday); m.go(to: math.addDays(monday, 2)); await s.settle()
        s.holds = true
        let direct = s.direct.count, next = m.upcoming.next?.id
        m.settings.firstWeekday = 1
        #expect(m.visibleDays.first == math.addDays(monday, -1) && m.layout.timed[0].map(\.event.id) == ["sunday"] && m.layout.timed[2].map(\.event.id) == ["a"])
        #expect(s.direct.count == direct && m.upcoming.next?.id == next && m.index.isLoaded(math.addDays(monday, 30)), "the loaded days stay")
        m.toggleCalendar("c")
        #expect(m.layout.timed.allSatisfy(\.isEmpty) && m.upcoming.next == nil)
        m.toggleCalendar("c")
        #expect(m.layout.timed[2].map(\.event.id) == ["a"])
        await s.settle()
    }

    /// After a trip the grid is in the new zone at once. All-day events and the open day stay on their day, timed ones keep their moment.
    @Test(arguments: ["Asia/Tokyo", "America/New_York"]) func anotherTimeZoneShowsAtOnce(_ name: String) async throws {
        let s = SlowStore(), old = DemoDataV4.math, new = CalendarMath(timeZone: TimeZone(identifier: name)!)
        let m = AppModel(store: CompositeStore(base: s), options: LaunchOptions.parse(["Horion", "--fixture", "v4", "--freeze-clock"]), persist: false)
        let g = try await m.connectDemoGoogleAndWait()
        await s.settle()
        let day = old.addDays(DemoDataV4.weekStart, 2), cal = try #require(g.defaultCalendarID)
        m.go(to: day)
        let fair = try g.create(CalendarEvent(id: "", calendarID: cal, title: "Fair", start: day, end: old.addDays(day, 1), isAllDay: true), notify: false)
        let call = try g.create(CalendarEvent(id: "", calendarID: cal, title: "Call", start: day.addingTimeInterval(12 * 3600), end: day.addingTimeInterval(13 * 3600)), notify: false)
        try await waitOnMainLoop("Google took both") { g.inFlight == 0 }
        m.storeChanged()
        // a change that waits for "Send update"
        var held = try #require(m.event(id: fair.id)); let base = held; held.title = "Fair, day two"
        m.edits.unsent[fair.id] = UnsentEdit(base: base, edited: held)
        s.holds = true
        m.use(new)
        func date(_ d: Date) -> [Int] { let c = new.calendar.dateComponents([.year, .month, .day, .hour], from: d); return [c.year!, c.month!, c.day!, c.hour!] }
        #expect(m.visibleDays.map(date) == (0..<7).map { [2026, 9, 28 + $0, 0] }.map { $0[2] > 30 ? [2026, 10, $0[2] - 30, 0] : $0 })
        #expect(date(m.anchor) == [2026, 9, 30, 0])
        let e = try #require(m.event(id: fair.id)), stored = try #require(m.index.event(id: fair.id))
        #expect(e.title == "Fair, day two" && date(e.start) == [2026, 9, 30, 0] && date(e.end) == [2026, 10, 1, 0] && stored.start == e.start && stored.end == e.end)
        #expect(m.event(id: call.id)?.start == call.start)
        await s.settle()
    }

    /// An answered invitation, while the view is elsewhere and this Mac's calendars are still being read.
    @Test func anAnswerShowsAtOnce() async throws {
        let s = SlowStore()
        let m = AppModel(store: CompositeStore(base: s), options: LaunchOptions.parse(["Horion", "--fixture", "v4", "--freeze-clock"]), persist: false)
        _ = try await m.connectDemoGoogleAndWait()
        m.setNow(DemoDataV4.weekStart.addingTimeInterval(34 * 3600))
        await s.settle()
        let e = try #require(m.openInvitations.last)
        m.go(to: math.addDays(e.start, -21)); m.setNow(math.addDays(e.start, -21)); await s.settle()
        #expect(m.event(id: e.id)?.status == .needsAction)
        s.holds = true
        m.answerInvitation(e, .confirmed)
        #expect(m.event(id: e.id)?.status == .confirmed && !m.openInvitations.contains { $0.id == e.id })
        await s.settle()
    }

    @Test func aDayLayoutKeepsItsGenerationUntilTheDayChanges() throws {
        let m = makeModel()
        let one = m.dayLayout(m.visibleDays[3]), other = m.dayLayout(m.visibleDays[4])
        #expect(m.dayLayout(m.visibleDays[3]) == one && one.timed.map(\.id).count == m.layout.timed[3].count)
        var e = try #require(one.timed.first?.event)
        e.title = "Changed"
        try m.store.update(e, span: .this)
        #expect(m.dayLayout(m.visibleDays[3]) != one && m.dayLayout(m.visibleDays[4]) == other)
    }

    /// Sideways scrolling asks for its days on every frame.
    @Test func readingLoadedDaysIsCheap() async {
        let (i, _) = await index((0..<49).flatMap { d in (0..<12).map { event("\(d).\($0)", day: d, hour: 8 + $0 % 12) } })
        let t = ContinuousClock.now
        for _ in 0..<100 { for d in 0..<15 { _ = i.events(on: math.addDays(monday, d)) } }
        let perFrame = (ContinuousClock.now - t) / 100
        #expect(perFrame < .milliseconds(1), "\(perFrame)")
    }
}

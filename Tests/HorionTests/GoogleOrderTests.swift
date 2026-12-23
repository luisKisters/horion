import Testing
import Foundation
import HorionKit
@testable import Horion

/// HORION-88: writes to one event keep their order, an event is never made twice, and a change from elsewhere stays.
@MainActor
@Suite("Google writes in order")
struct GoogleOrderTests {
    let zone = DemoDataV4.math.timeZone, cal = DemoDataV4.personal
    let server = DemoGoogleServer()

    func store(_ wrap: @escaping @Sendable (FakeHTTPClient.Sent, DemoGoogleServer) -> (Data, Int)?) async -> (GoogleStore, FakeHTTPClient) {
        let server = server, http = FakeHTTPClient { r in wrap(r, server) ?? server.handle(r) }
        let s = GoogleStore(email: DemoGoogleServer.email, api: GoogleCalendarAPI(http: http, token: { "t" }), zone: zone)
        s.deliver = GoogleStore.taskDeliver
        s.sync(); await s.idle()
        return (s, http)
    }
    func event(_ s: GoogleStore, _ gid: String) throws -> CalendarEvent { try #require(s.searchCorpus(around: .now).first { $0.id.hasSuffix("/\(gid)") }) }
    func start(_ gid: String) async throws -> Date? { try await GoogleCalendarAPI(http: server.client, token: { "t" }).get(calendarID: DemoDataV4.club, eventID: gid).start.flatMap { GoogleMapping.date($0, zone: zone) } }
    func draft(_ title: String = "Planning", rule: Recurrence? = nil) -> CalendarEvent {
        let start = DemoDataV4.now.addingTimeInterval(3600)
        return CalendarEvent(calendarID: "google:\(DemoGoogleServer.email)/\(cal)", title: title, start: start, end: start.addingTimeInterval(1800), recurrence: rule)
    }
    func all(_ s: GoogleStore, _ title: String) async -> Int { s.sync(); await s.idle(); return s.searchCorpus(around: .now).filter { $0.title == title }.count }

    /// Two quick moves of one event: the first is slow on its way and would arrive last.
    @Test func theLastOfTwoQuickMovesWins() async throws {
        let gate = Gate(), n = Counter()
        let (s, http) = await store { r, _ in if r.method == "PATCH", n.next() == 0 { gate.wait() }; return nil }
        var e = try event(s, "g1"), other = try event(s, "a5")
        let first = e.start
        for step in 1...2 {
            let base = e
            e.start = first.addingTimeInterval(Double(step) * 900); e.end.addTimeInterval(900)
            try s.update(e, base: base, span: .this, notify: false, done: nil)
        }
        other.title = "Late walk"
        try s.update(other, span: .this)      // another event does not wait
        try await waitOnMainLoop("the other event is written") { http.sent.contains { $0.method == "PATCH" && $0.path.hasSuffix("/a5") } }
        try await Task.sleep(nanoseconds: 50_000_000)
        gate.open()
        await s.idle()
        #expect(try await start("g1") == first.addingTimeInterval(1800))
        #expect(try event(s, "g1").start == first.addingTimeInterval(1800))
    }

    /// Google makes what is inserted, but the answer never comes. `then`: "online", or "offline" until the test says so.
    func losing(_ mode: Box, then: String) async -> (GoogleStore, FakeHTTPClient) {
        let master = GEvent(id: "g1", summary: "Long run", start: GDateTime(dateTime: "2026-09-06T09:45:00+02:00", timeZone: zone.identifier),
                            end: GDateTime(dateTime: "2026-09-06T11:30:00+02:00", timeZone: zone.identifier), recurrence: ["RRULE:FREQ=WEEKLY;BYDAY=SU"])
        let r = await store { r, server in
            if mode.get() == "offline" { return (Data(), 0) }
            if mode.get() == "lose", r.method == "POST", r.path.hasSuffix("/events") { _ = server.handle(r); mode.set(then); return (Data(), 0) }
            return r.method == "GET" && r.path.hasSuffix("/events/g1") ? ((try? JSONEncoder().encode(master)) ?? Data(), 200) : nil
        }
        mode.set("lose")
        return r
    }

    @Test func aLostAnswerToANewEventIsLookedUp() async throws {
        let (s, _) = await losing(Box(), then: "online")
        var back: CalendarEvent?
        s.onInsertFailed = { e, _ in back = e }
        _ = try s.create(draft(), notify: false)
        await s.idle()
        #expect(back == nil)
        #expect(await all(s, "Planning") == 1)
    }

    /// Offline after the lost answer: the draft comes back, and saved again it is the same event, as it is now.
    @Test func theSameDraftSavedAgainIsTheSameEvent() async throws {
        let mode = Box(), (s, http) = await losing(mode, then: "offline")
        var back: CalendarEvent?
        s.onInsertFailed = { e, _ in back = e }
        _ = try s.create(draft(), notify: false)
        await s.idle()
        var again = try #require(back)
        again.location = "Room B"
        mode.set("online")
        _ = try s.create(again, notify: false)
        await s.idle()
        #expect(http.sent.last?.method == "PATCH" && s.searchCorpus(around: .now).first { $0.title == "Planning" }?.location == "Room B")
        #expect(await all(s, "Planning") == 1)
    }

    @Test func thisAndFollowingSentAgainMakesNoThirdSeries() async throws {
        let mode = Box(), (s, http) = await losing(mode, then: "offline")
        s.onError = { _ in }
        let base = try event(s, "g1")
        var e = base
        e.title = "Trail run"
        for _ in 0..<2 {
            try s.update(e, base: base, span: .future, notify: false, done: nil)
            await s.idle()
            mode.set("online")
        }
        #expect(http.sent.last?.method == "PATCH" && (http.sent.last?.json?["recurrence"] as? [String])?.first?.contains("UNTIL=") == true, "the old series ended")
        #expect(await all(s, "Trail run") == 1)
    }

    /// Three Mondays, 5 to 19 October; the second was moved alone to Wednesday 14.
    func mondays() async -> (GoogleStore, FakeHTTPClient) {
        let berlin = zone.identifier
        func at(_ d: Int, _ h: Int = 10) -> GDateTime { GDateTime(dateTime: String(format: "2026-10-%02dT%02d:00:00+02:00", d, h), timeZone: berlin) }
        let main = GEvent(id: "club", status: "confirmed", summary: "Club", start: at(5), end: at(5, 11), recurrence: ["RRULE:FREQ=WEEKLY;BYDAY=MO"])
        let items = [(5, 5), (12, 14), (19, 19)].map { place, day in
            var g = GEvent(id: "club_\(place)", status: "confirmed", summary: "Club", start: at(day), end: at(day, 11), recurringEventId: "club")
            g.originalStartTime = at(place)
            return g
        }
        let mine = cal
        return await store { r, _ in
            func json<T: Encodable>(_ v: T) -> (Data, Int) { ((try? JSONEncoder().encode(v)) ?? Data(), 200) }
            if r.path.hasSuffix("/events/club") || r.path.hasSuffix("/events/club/move") { return json(main) }
            return r.method == "GET" && r.path.contains("/\(mine)/events") && r.query["syncToken"] == nil ? json(GEventsPage(items: items, nextSyncToken: "t")) : nil
        }
    }

    @Test func deleteFromAMovedOccurrenceOnCutsAtItsPlace() async throws {
        let (s, http) = await mondays()
        try s.delete(try event(s, "club_12"), span: .future, notify: false)
        #expect(s.searchCorpus(around: .now).filter { $0.title == "Club" }.map(\.id).allSatisfy { $0.hasSuffix("club_5") })
        await s.idle()
        let rule = try #require((http.sent.last { $0.method == "PATCH" }?.json?["recurrence"] as? [String])?.first.flatMap(RRule.parse))
        #expect(rule.until == RFC3339.date("2026-10-12T09:59:59+02:00"), "before its Monday, not before the Wednesday it was moved to")
    }

    @Test func aSeriesGoesToAnotherCalendarAsAWhole() async throws {
        let (s, http) = await mondays()
        var e = try event(s, "club_19")
        e.calendarID = "google:\(DemoGoogleServer.email)/\(DemoDataV4.family)"
        try s.update(e, span: .this)
        await s.idle()
        #expect(http.sent.contains { $0.method == "POST" && $0.path.hasSuffix("/events/club/move") } && !http.sent.contains { $0.path.contains("club_19") })
        #expect(s.searchCorpus(around: .now).filter { $0.title == "Club" }.map(\.calendarID) == Array(repeating: e.calendarID, count: 3))
    }

    /// While a title is typed here, the phone moves the event: the new time stays.
    @Test func aSyncWhileTypingIsNotOverwritten() async throws {
        let (s, http) = await store { _, _ in nil }
        let m = AppModel(store: CompositeStore(base: DemoStore(), google: [s]), options: LaunchOptions.parse(["Horion", "--fixture", "v4", "--freeze-clock"]), persist: false)
        let e = try event(s, "g1"), later = e.start.addingTimeInterval(7200)
        m.select(eventID: e.id)
        m.setSelectedTitle("Long r")
        let phone = GoogleCalendarAPI(http: server.client, token: { "t" })
        _ = try await phone.patch(calendarID: DemoDataV4.club, eventID: "g1", GEvent(start: GDateTime(dateTime: RFC3339.string(later, zone: zone)), end: GDateTime(dateTime: RFC3339.string(later.addingTimeInterval(3600), zone: zone))), notify: false, conference: false)
        s.sync(); await s.idle()
        m.setSelectedTitle("Long run, slow")
        m.flushPendingEdit()
        await s.idle()
        let p = try #require(http.sent.last { $0.method == "PATCH" })
        #expect(p.json?["summary"] as? String == "Long run, slow" && p.json?["start"] == nil)
        #expect(try event(s, "g1").start == later && event(s, "g1").title == "Long run, slow")
    }

    /// Our answer came during a round that had already read a guest's later reply: that one stays.
    @Test func aLaterVersionFromTheRoundStays() {
        var s = GoogleCalendarSync()
        _ = s.nextRequest()
        _ = s.apply(GEventsPage(items: [GEvent(id: "a", summary: "theirs", updated: "2026-10-04T10:00:05.000Z"), GEvent(id: "b", summary: "old", updated: "2026-10-04T10:00:00.000Z")], nextSyncToken: "t"))
        let r = s.applying([("a", GEvent(id: "a", summary: "ours", updated: "2026-10-04T10:00:01.000Z")), ("b", GEvent(id: "b", summary: "ours", updated: "2026-10-04T10:00:01.000Z"))])
        #expect(r.items["a"]?.summary == "theirs" && r.items["b"]?.summary == "ours")
    }
}

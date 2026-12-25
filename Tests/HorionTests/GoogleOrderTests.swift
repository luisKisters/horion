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

    /// Many quick moves of one event: the first is slow on its way and would arrive last.
    @Test func theLastOfManyQuickMovesWins() async throws {
        let gate = Gate(), n = Counter()
        let (s, http) = await store { r, _ in if r.method == "PATCH", n.next() == 0 { gate.wait() }; return nil }
        var e = try event(s, "g1"), other = try event(s, "a5")
        let first = e.start
        for step in 1...20 {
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
        #expect(try await start("g1") == first.addingTimeInterval(18000))
        #expect(try event(s, "g1").start == first.addingTimeInterval(18000))
        #expect(http.sent.filter { $0.method == "PATCH" && $0.path.hasSuffix("/g1") }.count == 2, "a key held down is not a request per step")
    }

    /// Google makes what is inserted, but the answer never comes. `then`: "online", or "offline" until the test says so.
    func losing(_ mode: Box, then: String) async -> (GoogleStore, FakeHTTPClient) {
        let master = GEvent(id: "g1", summary: "Long run", start: GDateTime(dateTime: "2026-09-06T09:45:00+02:00", timeZone: zone.identifier),
                            end: GDateTime(dateTime: "2026-09-06T11:30:00+02:00", timeZone: zone.identifier), recurrence: ["RRULE:FREQ=WEEKLY;BYDAY=SU"])
        let ended = Box()
        let r = await store { r, server in
            if mode.get() == "offline" || mode.get() == "deaf" && r.method == "POST" { return (Data(), 0) }
            if mode.get() == "lose the end", r.method == "PATCH", r.path.hasSuffix("/events/g1") { ended.set((r.json?["recurrence"] as? [String])?.first ?? ""); mode.set("offline"); return (Data(), 0) }
            var master = master
            if let rule = ended.get() { master.recurrence = [rule] }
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
    /// "deaf": the new try does not arrive either, but Google can be read.
    @Test(arguments: ["online", "deaf"]) func theSameDraftSavedAgainIsTheSameEvent(then: String) async throws {
        let mode = Box(), (s, http) = await losing(mode, then: "offline")
        var back: CalendarEvent?
        s.onInsertFailed = { e, _ in back = e }
        _ = try s.create(draft(), notify: false)
        await s.idle()
        var again = try #require(back)
        again.location = "Room B"
        mode.set(then)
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

    /// The new series is there and the old one ended, but Horion does not know: sent again, the new series does not end with the old.
    @Test func aLostAnswerToTheEndOfASeriesKeepsTheNewOne() async throws {
        let mode = Box(), (s, http) = await losing(mode, then: "offline")
        s.onError = { _ in }
        mode.set("lose the end")
        let base = try event(s, "g1")
        var e = base
        e.title = "Trail run"
        try s.update(e, base: base, span: .future, notify: false, done: nil)
        await s.idle()
        let made = try #require(http.sent.last { $0.method == "POST" }?.json?["id"] as? String)
        mode.set("online")
        e.title = "Trail run, slow"
        try s.update(e, base: base, span: .future, notify: false, done: nil)
        await s.idle()
        let now = try await GoogleCalendarAPI(http: server.client, token: { "t" }).get(calendarID: DemoDataV4.club, eventID: made)
        #expect(now.summary == "Trail run, slow" && now.recurrence == ["RRULE:FREQ=WEEKLY;BYDAY=SU"])
        #expect(await all(s, "Trail run, slow") == 1)
    }

    /// What the second try of an insert changes: only what is different. A guest's yes stays, and what was cleared is cleared.
    @Test func aSecondTryKeepsRepliesAndClears() throws {
        let at = GDateTime(dateTime: "2026-10-05T10:00:00+02:00", timeZone: zone.identifier)
        let there = GEvent(id: "x", summary: "Fair", location: "Hall", start: at, end: at,
                           attendees: [GAttendee(email: "me@example.com", organizer: true, isSelf: true, responseStatus: "accepted"), GAttendee(email: "guest@example.org", responseStatus: "accepted")], colorId: "5")
        var body = GEvent(id: "x", summary: "Fair", location: "Hall", start: at, end: at, attendees: [GAttendee(email: "guest@example.org", responseStatus: "needsAction")], colorId: "5")
        #expect(GoogleMapping.change(from: there, to: body) == nil)
        body.colorId = nil; body.location = ""
        body.attendees?.append(GAttendee(email: "new@example.org", responseStatus: "needsAction"))
        let c = try #require(GoogleMapping.change(from: there, to: body))
        #expect(c.colorId == "" && c.location == "" && c.summary == nil && c.start == nil)
        #expect(c.attendees?.first { $0.email == "guest@example.org" }?.responseStatus == "accepted" && c.attendees?.count == 3)
    }

    /// Moved to another calendar and renamed before Google answered, then moved back.
    @Test func anEditDuringACalendarMoveWaits() async throws {
        let gate = Gate()
        let (s, http) = await store { r, _ in if r.path.hasSuffix("/move") { gate.wait() }; return nil }
        let e = try event(s, "a5")
        var family = e, named = e
        family.calendarID = "google:\(DemoGoogleServer.email)/\(DemoDataV4.family)"
        try s.update(family, base: e, span: .this, notify: false, done: nil)
        named = family; named.title = "Night walk"
        try s.update(named, base: family, span: .this, notify: false, done: nil)
        #expect(try event(s, "a5").title == "Night walk")
        gate.open()
        await s.idle()
        #expect(try event(s, "a5").title == "Night walk" && event(s, "a5").calendarID == family.calendarID)
        #expect(http.sent.filter { $0.path.hasSuffix("/move") }.count == 1)
        gate.close()
        try s.update(e, base: named, span: .this, notify: false, done: nil)
        try s.update(family, base: e, span: .this, notify: false, done: nil)
        gate.open()
        await s.idle()
        #expect(try event(s, "a5").calendarID == family.calendarID && http.sent.filter { $0.path.hasSuffix("/move") }.count == 3)
    }

    /// Moved twice, deleted, and all of it undone while Google is slow: it is there, at its first time.
    @Test func undoOfADeleteAndAMoveInOneGo() async throws {
        let gate = Gate(), n = Counter()
        let (s, _) = await store { r, _ in if r.method == "PATCH", n.next() == 0 { gate.wait() }; return nil }
        let m = AppModel(store: CompositeStore(base: DemoStore(), google: [s]), options: LaunchOptions.parse(["Horion", "--fixture", "v4", "--freeze-clock"]), persist: false)
        let e = try event(s, "a5")
        var was = e
        for _ in 0..<2 {
            var now = was
            now.start.addTimeInterval(900); now.end.addTimeInterval(900)
            m.commit(now, base: was, span: .this, old: was)
            was = now
        }
        #expect(m.delete(was, span: .this))
        m.undo()
        #expect(try event(s, "a5").start == was.start)
        m.undo(); m.undo()
        gate.open()
        await s.idle(); await s.idle()
        #expect(try event(s, "a5").start == e.start)
        s.sync(); await s.idle()
        #expect(try event(s, "a5").start == e.start, "at Google too")
    }

    /// Three Mondays, 5 to 19 October; the second was moved alone to Wednesday 14.
    func mondays(beforeMove: @escaping @Sendable () -> Void = {}) async -> (GoogleStore, FakeHTTPClient) {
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
            if r.path.hasSuffix("/move") { beforeMove() }
            if r.path.contains("/events/club") { return json(r.path.contains("club_") ? items.first { r.path.hasSuffix($0.id!) } : main) }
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

    /// The same rule for macOS calendars (`EventKitStore.update`).
    @Test func anEditTakesOverOnlyWhatItChanged() {
        let base = draft(rule: Recurrence(frequency: .weekly))
        var edited = base, now = base
        edited.title = "Plans"; edited.reminders = [5]
        now.start.addTimeInterval(3600); now.end.addTimeInterval(3600); now.location = "Room B"
        let e = edited.rebased(from: base, onto: now)
        #expect(e.title == "Plans" && e.reminders == [5] && e.location == "Room B" && e.start == now.start && e.recurrence == base.recurrence)
    }

    /// The series is on its way to another calendar, and everything else is done to it meanwhile.
    func moving(_ gate: Gate) async throws -> (GoogleStore, FakeHTTPClient, CalendarEvent) {
        let (s, http) = await mondays { gate.wait() }
        var e = try event(s, "club_19")
        let was = e
        e.calendarID = "google:\(DemoGoogleServer.email)/\(DemoDataV4.family)"
        try s.update(e, base: was, span: .all, notify: false, done: nil)
        return (s, http, e)
    }

    @Test func editsOfASeriesOnItsWayAreAllSent() async throws {
        let gate = Gate(), (s, http, e) = try await moving(gate)
        var all = e; all.title = "Chess club"
        try s.update(all, base: e, span: .all, notify: false, done: nil)
        var one = try event(s, "club_5"); let was = one; one.location = "Room B"
        try s.update(one, base: was, span: .this, notify: false, done: nil)
        try s.delete(try event(s, "club_12"), span: .this, notify: false)
        #expect(s.searchCorpus(around: .now).filter { $0.id.contains("/club_") }.count == 2)
        gate.open()
        await s.idle()
        let sent = http.sent.filter { $0.path.contains("/\(DemoDataV4.family)/") && ["PATCH", "DELETE"].contains($0.method) }
        #expect(sent.contains { $0.path.hasSuffix("/club") && $0.json?["summary"] as? String == "Chess club" }, "all events, not one")
        #expect(sent.contains { $0.path.hasSuffix("/club_5") && $0.json?["location"] as? String == "Room B" })
        #expect(sent.contains { $0.method == "DELETE" && $0.path.hasSuffix("/club_12") })
        #expect(!http.sent.contains { $0.method == "DELETE" && $0.path.contains("/\(cal)/") }, "nothing goes to the old calendar")
    }

    @Test func undoOfADeleteThatWaitsSendsNothing() async throws {
        let gate = Gate(), (s, http, e) = try await moving(gate)
        try s.delete(e, span: .all, notify: false)
        #expect(!s.searchCorpus(around: .now).contains { $0.title == "Club" })
        let change = try #require(s.seriesChange)
        #expect(s.undoSeries(change))
        #expect(s.searchCorpus(around: .now).filter { $0.title == "Club" }.count == 3)
        gate.open()
        await s.idle()
        #expect(!http.sent.contains { $0.method == "DELETE" } && s.searchCorpus(around: .now).filter { $0.title == "Club" }.count == 3)
    }

    /// Renamed, moved to another calendar, answered and deleted while the first request is slow: in this order, at the right place.
    @Test func manyKindsOfStepsKeepTheirOrder() async throws {
        let gate = Gate(), n = Counter()
        let (s, http) = await store { r, _ in if r.method == "PATCH", n.next() == 0 { gate.wait() }; return nil }
        var e = try event(s, "a5"); let first = e
        e.title = "Night walk"; try s.update(e, base: first, span: .this, notify: false, done: nil)
        var moved = e; moved.calendarID = "google:\(DemoGoogleServer.email)/\(DemoDataV4.family)"
        try s.update(moved, base: e, span: .this, notify: false, done: nil)
        try s.delete(moved, span: .this, notify: false)
        gate.open()
        await s.idle()
        let writes = http.sent.filter { $0.path.contains("/a5") }
        #expect(writes.map(\.method) == ["PATCH", "POST", "DELETE"] && writes.last?.path.contains("/\(DemoDataV4.family)/") == true)
        #expect(!s.searchCorpus(around: .now).contains { $0.id == e.id })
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
        // our answer comes after the round
        s.upsert(GEvent(id: "a", summary: "ours", updated: "2026-10-04T10:00:01.000Z"))
        #expect(s.items["a"]?.summary == "theirs")
    }
}

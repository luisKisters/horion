import Testing
import Foundation
import HorionKit
@testable import Horion

/// HORION-76: events from before the synced window, and calendars that share only busy times. Against a fake Google.
@MainActor
@Suite("Google: older events and busy times")
struct GoogleOlderTests {
    static let zone = DemoDataV4.math.timeZone
    let cal = "work"
    /// The calendars and events of the account; an event list keeps to `timeMin` and `timeMax`, as Google does.
    final class Server: @unchecked Sendable {
        private let lock = NSLock(), writing = NSLock()
        private var _calendars = [GCalendarListEntry(id: "work", summary: "Work", accessRole: "owner", primary: true, selected: true)]
        private var _events: [String: [GEvent]] = [:]
        private var _status = 200, _news: [GEvent] = []
        var calendars: [GCalendarListEntry] { get { lock.withLock { _calendars } } set { lock.withLock { _calendars = newValue } } }
        var events: [String: [GEvent]] { get { lock.withLock { _events } } set { lock.withLock { _events = newValue } } }
        /// The answer to a read with a window.
        var status: Int { get { lock.withLock { _status } } set { lock.withLock { _status = newValue } } }
        private var _refuses: String?
        /// This calendar's reads fail.
        var refuses: String? { get { lock.withLock { _refuses } } set { lock.withLock { _refuses = newValue } } }
        /// What the next rounds bring as changed.
        var news: [GEvent] { get { lock.withLock { _news } } set { lock.withLock { _news = newValue } } }

        /// While set, reads with a window wait with their answer.
        private var _gate: DispatchSemaphore?
        var gate: DispatchSemaphore? { get { lock.withLock { _gate } } set { lock.withLock { _gate = newValue } } }

        func handle(_ r: FakeHTTPClient.Sent) -> (Data, Int) {
            func json<T: Encodable>(_ v: T) -> (Data, Int) { (try! JSONEncoder().encode(v), 200) }
            let path = r.path.split(separator: "/").map(String.init)
            if path.last == "calendarList" { return json(GCalendarList(items: calendars)) }
            let id = path[path.firstIndex(of: "calendars")! + 1]
            // two writes at once: one after the other
            if r.method != "GET" { writing.lock() }
            defer { if r.method != "GET" { writing.unlock() } }
            let all = events[id] ?? []
            if r.method == "DELETE" { events[id] = all.filter { $0.id != path.last }; return (Data(), 204) }
            if r.method == "PATCH" {
                var g = all.first { $0.id == path.last }!
                let p = try! JSONDecoder().decode(GEvent.self, from: r.body!)
                g.summary = p.summary ?? g.summary; g.start = p.start ?? g.start; g.end = p.end ?? g.end
                events[id] = all.map { $0.id == g.id ? g : $0 }
                return json(g)
            }
            let token = "t"
            if refuses == id { return (Data(), 500) }
            if r.query["syncToken"] != nil { return json(GEventsPage(items: news, nextSyncToken: token)) }
            if status != 200 { return (Data(), status) }
            func date(_ s: String?) -> Date { GoogleMapping.date(GDateTime(dateTime: s!), zone: GoogleOlderTests.zone)! }
            let from = date(r.query["timeMin"]), to = date(r.query["timeMax"])
            gate?.wait()
            return json(GEventsPage(items: all.filter { date($0.end!.dateTime) > from && date($0.start!.dateTime) < to }, nextSyncToken: token))
        }
    }
    let server = Server()
    let http: FakeHTTPClient
    let cache = FileManager.default.temporaryDirectory.appendingPathComponent("google-older-\(UUID().uuidString).json")
    init() { let s = server; http = FakeHTTPClient { s.handle($0) } }

    func at(_ days: Double) -> Date { Date(timeIntervalSince1970: (Date().timeIntervalSince1970 / 3600).rounded(.down) * 3600 + days * 86400) }
    func g(_ id: String, _ days: Double, _ title: String? = nil) -> GEvent {
        GEvent(id: id, status: "confirmed", summary: title ?? id, start: GDateTime(dateTime: RFC3339.string(at(days), zone: Self.zone)), end: GDateTime(dateTime: RFC3339.string(at(days).addingTimeInterval(3600), zone: Self.zone)))
    }
    func store(cached: Bool = false) async -> GoogleStore {
        let s = GoogleStore(email: "sam@example.com", api: GoogleCalendarAPI(http: http, token: { "t" }), zone: Self.zone, cacheURL: cached ? cache : nil)
        s.deliver = GoogleStore.taskDeliver
        s.sync(); await s.idle()
        return s
    }
    func around(_ days: Double) -> DateInterval { DateInterval(start: at(days - 10), end: at(days + 10)) }
    func titles(_ s: CalendarStore, _ days: Double) -> [String] { s.events(in: around(days)).map(\.title) }
    func look(_ s: GoogleStore, _ days: Double) async { s.shows(around(days)); await s.idle() }
    /// The reads of a time window.
    var reads: Int { http.sent.count { $0.query["timeMin"] != nil } }

    @Test func goingBackLoadsThatTimeOnceAndOnlyThen() async {
        server.events = [cal: [g("now", 0), g("old", -700), g("older", -1500)]]
        let s = await store()
        #expect(reads == 1 && titles(s, -700) == [])
        var changes = 0
        s.onChange = { changes += 1 }
        // a search, a delete or a look at its series asks for far times too: that reads nothing
        _ = s.events(in: DateInterval(start: at(-2000), end: at(0)))
        await look(s, -300)
        #expect(reads == 1)
        await look(s, -700)
        #expect(titles(s, -700) == ["old"] && titles(s, 0) == ["now"] && titles(s, -1500) == [] && changes == 1)
        let n = reads
        #expect((2...3).contains(n))
        await look(s, -701); s.sync(); await s.idle()
        #expect(reads == n && changes == 1 && titles(s, -700) == ["old"], "a round keeps it and reads nothing again")
    }

    @Test func onlyAFewPiecesStayAndNoneIsInTheFile() async throws {
        server.events = [cal: [g("now", 0)] + (0..<60).map { g("e\($0)", -420 - Double($0) * 40) }]
        let s = await store(cached: true)
        for d in stride(from: -450.0, through: -2700, by: -60) { await look(s, d) }
        #expect(s.older.pieces.count <= GoogleOlder.most && s.events(in: DateInterval(start: at(-4000), end: at(1))).count < 12)
        #expect(!titles(s, -2700).isEmpty)
        try s.delete(s.events(in: around(0))[0], span: .this, notify: false); await s.idle()      // writes the file
        let file = try JSONDecoder().decode(GoogleStore.Cache.self, from: Data(contentsOf: cache))
        #expect(file.syncs[cal]?.items.isEmpty == true && file.syncs[cal]?.syncToken == "t")
        // back in the present: the next round lets them go
        await look(s, 0); s.sync(); await s.idle()
        #expect(s.syncs[cal]?.items.isEmpty == true && s.older.pieces.isEmpty)
        try FileManager.default.removeItem(at: cache)
    }

    @Test func anOlderEventIsChangedAndDeletedLikeAnyOther() async throws {
        server.events = [cal: [g("a", -700), g("b", -701)]]
        let s = await store()
        await look(s, -700)
        var a = try #require(s.events(in: around(-700)).first { $0.title == "a" })
        a.title = "renamed"
        try s.update(a, span: .this)
        try s.delete(try #require(s.events(in: around(-700)).first { $0.title == "b" }), span: .this, notify: false)
        await s.idle()
        #expect(titles(s, -700) == ["renamed"])
        s.older.readAt = [:]
        await look(s, -702)
        #expect(titles(s, -700) == ["renamed"])
    }

    /// The piece was asked for before the delete and answers after it.
    @Test func aReadFromBeforeADeleteDoesNotBringTheEventBack() async throws {
        server.events = [cal: [g("a", -700)]]
        let s = await store()
        await look(s, -700)
        let gate = DispatchSemaphore(value: 0), a = try #require(s.events(in: around(-700)).first)
        server.gate = gate
        s.older.readAt = [:]
        let n = reads
        s.shows(around(-701))
        try await waitOnMainLoop("the read is on its way") { reads > n }
        try s.delete(a, span: .this, notify: false)
        try await waitOnMainLoop("the delete is answered") { s.inFlight == 1 }
        server.gate = nil
        gate.signal()
        await s.idle()
        #expect(titles(s, -700) == [])
    }

    /// Moved on another device into the synced window: letting the old piece go must not take it away.
    @Test func anOlderEventMovedToTodayStays() async {
        server.events = [cal: [g("a", -700)]]
        let s = await store()
        await look(s, -700)
        server.events = [cal: [g("a", 1)]]; server.news = [g("a", 1)]
        s.sync(); await s.idle()
        #expect(titles(s, 0) == ["a"] && titles(s, -700) == [])
        server.news = []
        await look(s, 0); s.sync(); await s.idle()
        #expect(titles(s, 0) == ["a"])
    }

    @Test func offlineItIsTriedAgainWithTheNextRound() async {
        server.events = [cal: [g("a", -700)]]
        let s = await store()
        server.status = 500
        await look(s, -700)
        let n = reads
        #expect(titles(s, -700) == [] && n == 2, "one try, no loop")
        server.status = 200
        s.sync(); await s.idle()
        #expect(titles(s, -700) == ["a"])
    }

    /// Google answers a new series with its main event, and the piece brings the occurrences.
    @Test func aSeriesMadeInAnOldWeekIsThereOnce() async throws {
        let s = await store()
        await look(s, -700)
        var main = g("s", -700); main.recurrence = ["RRULE:FREQ=WEEKLY;COUNT=2"]
        s.upsert(cal, main); s.rebuild()
        server.events = [cal: [("s_1", -700.0), ("s_2", -693)].map { var o = g($0.0, $0.1, "s"); o.recurringEventId = "s"; return o }]
        s.older.expire()
        await look(s, -701)
        #expect(titles(s, -700) == ["s", "s"])
    }

    /// Back in the present while a calendar fails: its old events do not stay for good.
    @Test func aFailingCalendarDoesNotKeepItsOldEvents() async {
        server.calendars.append(GCalendarListEntry(id: "x", summary: "X", accessRole: "owner", selected: true))
        server.events = ["x": [g("a", -700)]]
        let s = await store()
        await look(s, -700)
        #expect(titles(s, -700) == ["a"])
        await look(s, 0)
        server.refuses = "x"
        s.sync(); await s.idle()
        #expect(s.lastError != nil && s.syncs["x"]?.items.isEmpty == true)
    }

    /// An event reopened after its piece was let go is deleted at Google too.
    @Test func anEventWhosePieceIsGoneIsStillDeleted() async throws {
        server.events = [cal: [g("a", -700)]]
        let s = await store()
        await look(s, -700)
        let a = try #require(s.events(in: around(-700)).first)
        await look(s, 0); s.sync(); await s.idle()
        try s.delete(a, span: .this, notify: false); await s.idle()
        #expect(server.events[cal]?.isEmpty == true)
    }

    /// Through the app: the calendar on screen asks for it, and the event shows.
    @Test func theCalendarOnScreenAsksForIt() async throws {
        server.events = [cal: [g("a", -700)]]
        let s = await store()
        let m = AppModel(store: CompositeStore(base: DemoStore(), google: [s]), options: LaunchOptions.parse(["Horion", "--demo", "--freeze-clock"]), persist: false)
        m.go(to: at(-700))
        try await waitOnMainLoop("the older event shows") { m.flatTimed.contains { $0.event.title == "a" } }
    }

    // MARK: Busy times only

    static let pia = GCalendarListEntry(id: "pia@example.com", summary: "Pia", accessRole: "freeBusyReader", selected: true, defaultReminders: [GReminder(minutes: 10)])
    func busy(_ days: Double) -> GEvent { var e = g("b", days); e.summary = nil; e.iCalUID = "u"; return e }

    @Test func aCalendarWithBusyTimesOnlyShowsQuietBlocks() async throws {
        server.calendars.append(Self.pia)
        server.events = [Self.pia.id: [busy(1)]]
        let s = await store()
        let e = try #require(s.events(in: around(0)).first)
        #expect(e.title == "Busy" && e.colorHex == GoogleEvents.busyHex && e.reminders.isEmpty && !s.has(externalID: "u", hiding: []))
        let info = try #require(s.accounts[0].calendars.first { $0.title == "Pia" })
        #expect(!info.isWritable && info.isVisibleByDefault && s.isComplete)
        let m = AppModel(store: CompositeStore(base: DemoStore(), google: [s]), options: LaunchOptions.parse(["Horion", "--demo", "--freeze-clock"]), persist: false)
        #expect(!m.isWritable(e) && m.notMine.contains(e.calendarID))
    }

    @Test func withMoreAccessTheTitlesCome() async {
        server.calendars.append(Self.pia)
        server.events = [Self.pia.id: [busy(1)]]
        let s = await store()
        server.calendars[1].accessRole = "reader"
        server.events = [Self.pia.id: [g("b", 1, "Yoga")]]
        // the round that brings the new access fails: the next one still knows that the titles are missing
        server.status = 500
        s.sync(); await s.idle()
        #expect(titles(s, 0) == ["Busy"])
        server.status = 200
        s.sync(); await s.idle()
        #expect(titles(s, 0) == ["Yoga"] && s.events(in: around(0))[0].colorHex == nil)
    }

    /// The same calendar in two accounts: the one with titles shows.
    @Test func theCopyWithTitlesWins() async {
        server.calendars.append(Self.pia)
        server.events = [Self.pia.id: [busy(1)]]
        let a = await store(), other = Server()
        other.calendars = [GCalendarListEntry(id: Self.pia.id, summary: "Pia", accessRole: "reader", selected: true)]
        other.events = [Self.pia.id: [g("b", 1, "Yoga")]]
        let b = GoogleStore(email: "sam@work.example", api: GoogleCalendarAPI(http: FakeHTTPClient { other.handle($0) }, token: { "t" }), zone: Self.zone)
        b.deliver = GoogleStore.taskDeliver
        b.sync(); await b.idle()
        let c = CompositeStore(base: DemoStore(), google: [a, b])
        c.showsBase = false
        #expect(titles(c, 0) == ["Yoga"])
    }
}

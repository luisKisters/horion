import Testing
import Foundation
import HorionKit
@testable import Horion

/// HORION-23: Google writes report what really happened (audit G3, G4, G14). Fake HTTP client, no network.
@MainActor
@Suite("Google write results")
struct GoogleWriteResultTests {
    let zone = DemoDataV4.math.timeZone
    let cal = "v4.personal"

    func store(_ http: FakeHTTPClient) async -> GoogleStore {
        let s = GoogleStore(email: DemoGoogleServer.email, api: GoogleCalendarAPI(http: http, token: { "t" }), zone: zone)
        s.deliver = GoogleStore.taskDeliver
        s.sync()
        await s.idle()
        return s
    }
    func event(_ s: GoogleStore, _ gid: String) -> CalendarEvent? { s.searchCorpus(around: .now).first { $0.id.hasSuffix("/\(gid)") } }

    /// G3: "Update sent" and the cleared hold only after Google took the change; a refused change stays held and says why.
    @Test func sendUpdateWaitsForGoogleAndARefusalKeepsTheHeldChange() async throws {
        let server = DemoGoogleServer()
        let mode = Box()
        mode.set("refuse")
        let s = await store(FakeHTTPClient { r in r.method == "PATCH" && mode.get() == "refuse" ? (Data(), 500) : server.handle(r) })
        let o = LaunchOptions.parse(["Horion", "--fixture", "v4", "--freeze-clock"])
        let m = AppModel(store: CompositeStore(base: DemoStore(), google: [s]), options: o, persist: false)
        let e = try #require(event(s, "wg"))
        m.select(eventID: e.id)
        m.setSelectedTitle("Flat dinner and games")
        #expect(m.selectedUnsent != nil)
        m.sendUnsent(notify: true)
        #expect(m.selectedUnsent != nil && m.toast?.text != "Update sent")     // Google has not answered yet
        await s.idle()
        #expect(m.selectedUnsent?.edited.title == "Flat dinner and games" && event(s, "wg")?.title == "Flat dinner")
        #expect(m.toast?.text == "Google did not take the change (error 500). Your changes are kept.")
        mode.set("take")
        m.sendUnsent(notify: true)
        await s.idle()
        #expect(m.selectedUnsent == nil && m.toast?.text == "Update sent" && event(s, "wg")?.title == "Flat dinner and games")
    }

    /// G4: a held change writes only what the editor changed; a place moved, a guest added and a reply given meanwhile stay.
    @Test func aHeldChangeKeepsWhatOthersChangedMeanwhile() async throws {
        let server = DemoGoogleServer()
        let http = FakeHTTPClient { server.handle($0) }
        let s = await store(http)
        let base = try #require(event(s, "wg"))
        var edited = base
        edited.title = "Flat dinner and games"
        edited.attendees.append(Attendee(email: "new.guest@example.org"))
        // meanwhile, from another app: a co-organiser moves the place and adds a guest, a guest declines
        var g = try await s.api.get(calendarID: cal, eventID: "wg")
        let guest = try #require(g.attendees?.first { $0.isSelf != true && $0.resource != true && $0.responseStatus != "declined" }?.email)
        g.attendees = g.attendees?.map { a in var a = a; if a.email == guest { a.responseStatus = "declined" }; return a }
        g.attendees?.append(GAttendee(email: "co.added@example.org", responseStatus: "needsAction"))
        _ = try await s.api.patch(calendarID: cal, eventID: "wg", GEvent(location: "Room B", attendees: g.attendees), notify: false, conference: false)
        s.sync()
        await s.idle()
        #expect(event(s, "wg")?.location == "Room B")
        var answer: String?? = .none
        try s.update(edited, base: base, span: .this, notify: true) { answer = .some($0) }
        await s.idle()
        let p = try #require(http.sent.last { $0.method == "PATCH" })
        #expect(p.json?["summary"] as? String == "Flat dinner and games" && p.json?["location"] == nil)
        let atts = try #require(p.json?["attendees"] as? [[String: Any]])
        #expect(atts.first { $0["email"] as? String == guest }?["responseStatus"] as? String == "declined")
        #expect(atts.contains { $0["email"] as? String == "co.added@example.org" } && atts.contains { $0["email"] as? String == "new.guest@example.org" })
        #expect(answer == .some(nil) && event(s, "wg")?.location == "Room B")
    }

    /// An own field changed while the send is on the way is written alone: it does not put the old title back.
    @Test func aChangeDuringTheSendKeepsWhatWasSent() async throws {
        let gate = Gate()
        let server = DemoGoogleServer()
        let s = await store(FakeHTTPClient { r in
            if r.method == "PATCH" { gate.wait() }
            return server.handle(r)
        })
        let o = LaunchOptions.parse(["Horion", "--fixture", "v4", "--freeze-clock"])
        let m = AppModel(store: CompositeStore(base: DemoStore(), google: [s]), options: o, persist: false)
        let e = try #require(event(s, "wg"))
        m.select(eventID: e.id)
        m.setSelectedTitle("Flat dinner and games")
        m.sendUnsent(notify: true)
        m.toggleReminder(60)
        gate.open()
        await s.idle()
        let g = try await s.api.get(calendarID: cal, eventID: "wg")
        #expect(g.summary == "Flat dinner and games" && g.reminders?.overrides?.contains { $0.minutes == 60 } == true)
        #expect(m.selectedUnsent == nil && m.toast?.text == "Update sent")
    }

    /// CodeRabbit: an edit back to the old value while the send is on the way stays held; the sent value does not win.
    @Test func anEditBackDuringTheSendStaysHeld() async throws {
        let gate = Gate()
        let server = DemoGoogleServer()
        let s = await store(FakeHTTPClient { r in
            if r.method == "PATCH" { gate.wait() }
            return server.handle(r)
        })
        let o = LaunchOptions.parse(["Horion", "--fixture", "v4", "--freeze-clock"])
        let m = AppModel(store: CompositeStore(base: DemoStore(), google: [s]), options: o, persist: false)
        let e = try #require(event(s, "wg"))
        m.select(eventID: e.id)
        m.setSelectedTitle("Flat dinner and games")
        m.sendUnsent(notify: true)
        m.setSelectedTitle("Flat dinner")
        gate.open()
        await s.idle()
        #expect(m.selectedUnsent?.edited.title == "Flat dinner" && m.selectedUnsent?.base.title == "Flat dinner and games")
        #expect(m.selectedEvent?.title == "Flat dinner")
    }

    /// CodeRabbit: when "this and following" made the new series but could not end the old one, the new series is deleted again,
    /// so a second Send does not make a third series.
    @Test func aFailedSplitDeletesTheNewSeries() async throws {
        let master = GEvent(id: "g1", summary: "Long run", start: GDateTime(dateTime: "2026-09-06T09:45:00+02:00", timeZone: "Europe/Berlin"),
                            end: GDateTime(dateTime: "2026-09-06T11:30:00+02:00", timeZone: "Europe/Berlin"), recurrence: ["RRULE:FREQ=WEEKLY;BYDAY=SU"])
        let server = DemoGoogleServer()
        let http = FakeHTTPClient { r in
            if r.method == "GET" && r.path.hasSuffix("/events/g1") { return ((try? JSONEncoder().encode(master)) ?? Data(), 200) }
            if r.method == "PATCH" { return (Data(), 500) }
            return server.handle(r)
        }
        let s = await store(http)
        var e = try #require(event(s, "g1"))
        e.start.addTimeInterval(3600); e.end.addTimeInterval(3600)
        var answer: String?
        try s.update(e, base: try #require(event(s, "g1")), span: .future, notify: true) { answer = $0 }
        await s.idle()
        let made = try #require(http.sent.firstIndex { $0.method == "POST" && $0.path.hasSuffix("/events") })
        let gone = try #require(http.sent.lastIndex { $0.method == "DELETE" })
        #expect(gone > made && !http.sent[gone].path.hasSuffix("/events/g1") && http.sent[gone].query["sendUpdates"] == "all")
        #expect(answer?.hasPrefix("Google did not take the change") == true)
    }

    /// CodeRabbit: the old series ended but the answer was lost: the new series stays, and the send counts as done.
    /// `reordered`: Google keeps the ended rule with its parts in another order; it still ended, so nothing is deleted (HORION-59).
    @Test(arguments: [false, true]) func aLostAnswerAfterTheSplitKeepsTheNewSeries(reordered: Bool) async throws {
        let master = GEvent(id: "g1", summary: "Long run", start: GDateTime(dateTime: "2026-09-06T09:45:00+02:00", timeZone: "Europe/Berlin"),
                            end: GDateTime(dateTime: "2026-09-06T11:30:00+02:00", timeZone: "Europe/Berlin"), recurrence: ["RRULE:FREQ=WEEKLY;BYDAY=SU"])
        let server = DemoGoogleServer()
        let ended = Box()
        let http = FakeHTTPClient { r in
            if r.method == "GET" && r.path.hasSuffix("/events/g1") {
                var m = master
                if let rule = ended.get() { m.recurrence = [rule] }
                return ((try? JSONEncoder().encode(m)) ?? Data(), 200)
            }
            if r.method == "PATCH" && r.path.hasSuffix("/events/g1") {
                // Google applies it, the answer is lost
                if let rule = (r.json?["recurrence"] as? [String])?.first {
                    ended.set(reordered ? rule.replacingOccurrences(of: "BYDAY=SU;", with: "") + ";BYDAY=SU" : rule)
                }
                return (Data(), 503)
            }
            return server.handle(r)
        }
        let s = await store(http)
        let base = try #require(event(s, "g1"))
        var e = base
        e.start.addTimeInterval(3600); e.end.addTimeInterval(3600)
        var answer: String?? = .none
        try s.update(e, base: base, span: .future, notify: true) { answer = .some($0) }
        await s.idle()
        #expect(ended.get() != nil && !http.sent.contains { $0.method == "DELETE" } && answer == .some(nil))
    }

    /// G14: a sync round that ends before our write's answer does not show the old copy meanwhile.
    @Test func anOpenWriteSurvivesASyncThatEndsFirst() async throws {
        let gate = Gate()
        let server = DemoGoogleServer()
        let s = await store(FakeHTTPClient { r in
            if r.method == "PATCH" { gate.wait() }
            return server.handle(r)
        })
        var e = try #require(event(s, "wg"))
        e.title = "Written, not answered yet"
        try s.update(e, span: .this, notify: false)
        s.sync()
        while s.isSyncing { try? await Task.sleep(nanoseconds: 2_000_000) }
        #expect(event(s, "wg")?.title == "Written, not answered yet")
        gate.open()
        await s.idle()
        #expect(event(s, "wg")?.title == "Written, not answered yet")
    }

    /// A follow-up round asked for while a round runs starts when that one ends: the running one may have read the calendar already.
    @Test func aFollowUpRoundIsNotLostWhileARoundRuns() async throws {
        let gate = Gate(), hold = Held(false)
        let server = DemoGoogleServer()
        let http = FakeHTTPClient { r in
            if hold.value, r.path.hasSuffix("/calendarList") { hold.value = false; let a = server.handle(r); gate.wait(); return a }
            return server.handle(r)
        }
        let s = await store(http)
        let rounds = { http.sent.filter { $0.path.hasSuffix("/calendarList") }.count }
        let before = rounds()
        var e = try #require(event(s, "wg"))
        hold.value = true
        s.sync()                                     // waits at the gate
        e.location = "Elsewhere"
        try s.update(e, span: .all, notify: false)   // its answer asks for a round after 0.5 s
        try await waitOnMainLoop("the write is answered") { s.inFlight == 1 }
        let asked = Date().addingTimeInterval(0.8)
        try await waitOnMainLoop("the follow-up was asked for") { Date() > asked }
        #expect(rounds() == before + 1)
        gate.open()
        try await waitOnMainLoop("the follow-up round ran") { rounds() == before + 2 && s.inFlight == 0 }
    }

    /// The events are read by their place in the list: one that began long before the range is still found.
    @Test func aLongEventIsFoundOnEachOfItsDays() async throws {
        let s = await store(DemoGoogleServer().client)
        var trip = try #require(event(s, "wg")); let start = trip.start
        trip.title = "Trip"; trip.seriesID = nil; trip.recurrence = nil; trip.end = start.addingTimeInterval(40 * 86400)
        let id = try s.create(trip, notify: false).id
        func found(_ day: Double) -> Bool { s.events(in: DateInterval(start: start.addingTimeInterval(day * 86400), duration: 86400)).contains { $0.id == id } }
        #expect(found(0) && found(39) && !found(41) && !found(-2))
        await s.idle()
        #expect(found(0) && found(39) && !found(41) && !found(-2))
    }

    /// HORION-77: the Mac changes its time zone while a new all-day event is on its way to Google. Its day does not move.
    @Test func anAllDayEventOnItsWayKeepsItsDay() async throws {
        let gate = Gate(), server = DemoGoogleServer()
        let http = FakeHTTPClient { r in if r.method == "POST" { gate.wait() }; return server.handle(r) }
        let s = await store(http), day = DemoDataV4.math.date(year: 2026, month: 10, day: 5)
        var e = try s.create(CalendarEvent(id: "", calendarID: try #require(s.defaultCalendarID), title: "Fair", start: day, end: day.addingTimeInterval(86400), isAllDay: true), notify: false)
        e.title = "Fair in town"
        _ = try s.update(e, span: .this, notify: false)      // waits for the insert
        let away = CalendarMath(timeZone: TimeZone(identifier: "America/New_York")!)
        s.timeZoneChanged(to: away.timeZone)
        func start() -> Date? { s.searchCorpus(around: .now).first { $0.id == e.id }?.start }
        #expect(start() == away.date(year: 2026, month: 10, day: 5))
        gate.open(); await s.idle()
        let patch = try #require(http.sent.last { $0.method == "PATCH" })
        #expect(patch.json?["summary"] as? String == "Fair in town" && patch.json?["start"] == nil && start() == away.date(year: 2026, month: 10, day: 5))
    }

    /// Several calls at once with an expired access token make one refresh.
    @Test func callsSideBySideShareOneTokenRefresh() async throws {
        let http = FakeHTTPClient { _ in (Data(#"{"access_token":"new","expires_in":3600}"#.utf8), 200) }
        let p = GoogleTokenProvider(clientID: "id", refreshToken: "r", http: http)
        let tokens = try await withThrowingTaskGroup(of: String.self) { g in
            for _ in 0..<8 { g.addTask { try await p.token() } }
            return try await g.reduce(into: []) { $0.append($1) }
        }
        #expect(tokens == Array(repeating: "new", count: 8) && http.sent.count == 1)
        // a late 401 for an older token does not throw the new one away
        await p.dropAccess("old"); _ = try await p.token()
        #expect(http.sent.count == 1)
    }
}

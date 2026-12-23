import Testing
import Foundation
import HorionKit
@testable import Horion

/// v4 Phase 8b: GoogleStore against a fake HTTP client (DemoGoogleServer: the v4 fixture's sam.rivera@example.com). No network.
@MainActor
@Suite("Google store")
struct GoogleStoreTests {
    let zone = DemoDataV4.math.timeZone

    /// A store on the demo server, synced. `wrap` may answer some requests itself (a 410, an error).
    func store(_ wrap: (@Sendable (FakeHTTPClient.Sent) -> (Data, Int)?)? = nil) async -> (GoogleStore, FakeHTTPClient) {
        let server = DemoGoogleServer()
        let http = FakeHTTPClient { s in wrap?(s) ?? server.handle(s) }
        let s = GoogleStore(email: DemoGoogleServer.email, api: GoogleCalendarAPI(http: http, token: { "test-token" }), zone: zone)
        s.deliver = GoogleStore.taskDeliver
        s.sync()
        await s.idle()
        return (s, http)
    }
    func event(_ s: GoogleStore, _ gid: String) -> CalendarEvent? { s.searchCorpus(around: .now).first { $0.id.hasSuffix("/\(gid)") } }

    @Test func syncMapsTheAccount() async {
        let (s, http) = await store()
        #expect(s.accounts.first?.calendars.map(\.title) == ["Personal", "Family", "Tasks", "Running club"])
        #expect(s.defaultCalendarID == "google:sam.rivera@example.com/v4.personal")
        let wg = event(s, "wg")
        #expect(wg?.title == "Flat dinner" && wg?.iAmOrganizer == true && wg?.attendees.count == 5 && CallLink.parse(wg!)?.kind == .meet)
        #expect(http.sent.first?.path.hasSuffix("/users/me/calendarList") == true)
        #expect(http.sent.contains { $0.query["singleEvents"] == "true" && $0.query["syncToken"] == nil })
        #expect(s.canSendUpdates && s.canRespond && s.canEditParticipants)
    }

    @Test func replyPatchesMyEntryOnly() async throws {
        let (s, http) = await store()
        var e = try #require(event(s, "w8"))          // Family dinner: Nina invited me, not answered
        #expect(e.status == .needsAction && !e.iAmOrganizer)
        e.status = .confirmed
        try s.update(e, span: .this)
        await s.idle()
        let p = try #require(http.sent.last { $0.method == "PATCH" })
        #expect(p.path.hasSuffix("/events/w8") && p.query["sendUpdates"] == nil)
        let atts = p.json?["attendees"] as? [[String: Any]]
        #expect(atts?.count == 1 && atts?.first?["email"] as? String == "sam.rivera@example.com" && atts?.first?["responseStatus"] as? String == "accepted")
        #expect(p.json?["attendeesOmitted"] as? Bool == true && p.json?["summary"] == nil)
        #expect(event(s, "w8")?.status == .confirmed)
        #expect(s.api.log.lines.last?.hasPrefix("PATCH /calendars/…/events/w8") == true)
    }

    @Test func sendUpdateAllAndSaveWithoutSendingNone() async throws {
        let (s, http) = await store()
        var e = try #require(event(s, "wg"))
        e.title = "Flat dinner and games"
        try s.update(e, span: .this, notify: true)
        await s.idle()
        var p = try #require(http.sent.last { $0.method == "PATCH" })
        #expect(p.query["sendUpdates"] == "all" && p.json?["summary"] as? String == "Flat dinner and games" && p.json?["location"] == nil)
        e.location = "Market Hall"
        try s.update(e, span: .this, notify: false)
        await s.idle()
        p = try #require(http.sent.last { $0.method == "PATCH" })
        #expect(p.query["sendUpdates"] == "none" && p.json?.keys.sorted() == ["location"])
        #expect(event(s, "wg")?.title == "Flat dinner and games" && event(s, "wg")?.location == "Market Hall")
    }

    @Test func guestsAreWritten() async throws {
        let (s, http) = await store()
        var e = try #require(event(s, "wg"))
        e.attendees.append(Attendee.parse("Kim Lindqvist <kim.lindqvist@example.org>")!)
        try s.update(e, span: .this, notify: true)
        await s.idle()
        let p = try #require(http.sent.last { $0.method == "PATCH" })
        let atts = p.json?["attendees"] as? [[String: Any]]
        let mails = atts?.compactMap { $0["email"] as? String }
        // the five guests, Kim, and the kitchen (a resource: sent back so the room stays booked)
        #expect(mails?.count == 7 && mails?.contains("kim.lindqvist@example.org") == true)
        #expect(atts?.contains { $0["email"] as? String == DemoGoogleServer.room && $0["resource"] as? Bool == true } == true)
        #expect(event(s, "wg")?.attendees.contains { $0.email == "kim.lindqvist@example.org" && $0.name == "Kim Lindqvist" } == true)
    }

    /// HORION-45: an email reminder shows no notification, and a change to the reminders keeps it at Google.
    @Test func emailRemindersStayWhenTheRemindersChange() async throws {
        let seeded = DemoGoogleServer()
        let (s, http) = await store { sent in
            // the event list, with an email reminder one day before Flat dinner
            guard sent.method == "GET", sent.path.hasSuffix("/events"), case let (data, 200) = seeded.handle(sent),
                  var page = try? JSONDecoder().decode(GEventsPage.self, from: data) else { return nil }
            for i in (page.items ?? []).indices where page.items?[i].id == "wg" {
                page.items?[i].reminders?.overrides?.append(GReminder(method: "email", minutes: 1440))
            }
            return ((try? JSONEncoder().encode(page)) ?? data, 200)
        }
        var e = try #require(event(s, "wg"))
        #expect(!e.reminders.isEmpty && !e.reminders.contains(1440))
        e.reminders = [5]
        try s.update(e, span: .this, notify: false)
        await s.idle()
        let p = try #require(http.sent.last { $0.method == "PATCH" })
        let overrides = (p.json?["reminders"] as? [String: Any])?["overrides"] as? [[String: Any]]
        #expect(overrides?.map { "\($0["method"] ?? "") \($0["minutes"] ?? "")" } == ["popup 5", "email 1440"])
    }

    /// #72 with #69: a refused held send says why through its own answer, not `onError`, and still counts as refused (quit stays).
    @Test func aRefusedHeldSendCountsAsRefused() async throws {
        let (s, _) = await store { $0.method == "PATCH" ? (Data(), 500) : nil }
        var refused = 0, errors = 0, why: String?
        s.onRefused = { refused += 1 }
        s.onError = { _ in errors += 1 }
        let base = try #require(event(s, "g1"))
        var e = base
        e.title = "Long walk"
        try s.update(e, base: base, span: .this, notify: false) { why = $0 }
        await s.idle()
        #expect(refused == 1 && errors == 0 && why != nil)
    }

    /// #80 review: Google keeps at most five reminders, the email ones included. A sixth is not sent at all.
    @Test func aSixthReminderWithTheEmailOneIsNotSent() async throws {
        let seeded = DemoGoogleServer()
        let (s, http) = await store { sent in
            guard sent.method == "GET", sent.path.hasSuffix("/events"), case let (data, 200) = seeded.handle(sent),
                  var page = try? JSONDecoder().decode(GEventsPage.self, from: data) else { return nil }
            for i in (page.items ?? []).indices where page.items?[i].id == "wg" {
                page.items?[i].reminders?.overrides?.append(GReminder(method: "email", minutes: 1440))
            }
            return ((try? JSONEncoder().encode(page)) ?? data, 200)
        }
        var e = try #require(event(s, "wg"))
        e.reminders = [0, 5, 10, 15, 30]
        #expect(throws: GoogleStore.TooManyReminders.self) { try s.update(e, span: .this, notify: false) }
        e.reminders = [0, 5, 10, 15]
        try s.update(e, span: .this, notify: false)
        await s.idle()
        #expect(http.sent.filter { $0.method == "PATCH" }.count == 1)
    }

    @Test func newMeetLinkUsesConferenceDataVersion1() async throws {
        let (s, http) = await store()
        var e = try #require(event(s, "g1"))     // Long run: no call
        e.conferencing = GoogleMapping.newMeetLink
        try s.update(e, span: .this, notify: false)
        await s.idle()
        let p = try #require(http.sent.last { $0.method == "PATCH" })
        #expect(p.query["conferenceDataVersion"] == "1")
        let cr = (p.json?["conferenceData"] as? [String: Any])?["createRequest"] as? [String: Any]
        #expect((cr?["conferenceSolutionKey"] as? [String: Any])?["type"] as? String == "hangoutsMeet" && cr?["requestId"] != nil)
        // the server's link replaces the placeholder
        let link = try #require(event(s, "g1")?.conferencing)
        #expect(link != GoogleMapping.newMeetLink && CallLink.parse(conferencing: link)?.kind == .meet)
    }

    @Test func createAndDeleteChooseWhetherGuestsHear() async throws {
        let (s, http) = await store()
        let cal = "google:sam.rivera@example.com/v4.personal"
        let start = DemoDataV4.now.addingTimeInterval(3600)
        let made = try s.create(CalendarEvent(calendarID: cal, title: "Planning", start: start, end: start.addingTimeInterval(1800),
                                              attendees: [Attendee(email: "sam.rivera@example.com", isOrganizer: true, isMe: true, status: .confirmed),
                                                          Attendee(email: "mara.hoffmann@example.com")]), notify: true)
        #expect(made.id.hasPrefix("\(made.calendarID)/"))
        await s.idle()
        // create without notify (undo) emails nobody
        let post = try #require(http.sent.last { $0.method == "POST" })
        #expect(post.query["sendUpdates"] == "all" && post.json?["summary"] as? String == "Planning")
        let saved = try #require(s.searchCorpus(around: .now).first { $0.title == "Planning" })
        // the id the editor holds stays the event's id after Google answered
        #expect(saved.id == made.id)
        try s.delete(saved, span: .this, notify: false)
        await s.idle()
        let del = try #require(http.sent.last { $0.method == "DELETE" })
        #expect(del.query["sendUpdates"] == "none" && s.searchCorpus(around: .now).first { $0.title == "Planning" } == nil)
    }

    @Test func goneTriggersAFullResync() async throws {
        let first = LockedFlag()
        let (s, http) = await store { r in
            // the first incremental request gets 410 Gone
            if r.query["syncToken"] != nil && first.take() { return (Data(#"{"error":{"code":410}}"#.utf8), 410) }
            return nil
        }
        let before = http.sent.filter { $0.path.hasSuffix("/events") && $0.query["syncToken"] == nil }.count
        s.sync()
        await s.idle()
        let gets = http.sent.filter { $0.path.hasSuffix("/events") }
        #expect(gets.contains { $0.query["syncToken"] != nil })
        // the calendar that got 410 synced in full again (with a time window)
        let full = gets.filter { $0.query["syncToken"] == nil }
        #expect(full.count == before + 1 && full.last?.query["timeMin"] != nil)
        #expect(event(s, "wg") != nil && s.lastError == nil)
    }

    @Test func failedWriteRestoresTheEvent() async throws {
        let (s, _) = await store { r in r.method == "PATCH" ? (Data(), 500) : nil }
        var errors: [String] = []
        s.onError = { errors.append($0) }
        var e = try #require(event(s, "wg"))
        e.title = "Nope"
        try s.update(e, span: .this, notify: true)
        #expect(event(s, "wg")?.title == "Nope")      // at once, locally
        await s.idle()
        #expect(event(s, "wg")?.title == "Flat dinner" && errors.count == 1)
    }

    /// HORION-22: a new event that Google refuses comes back to the model with what was typed.
    @Test func aRefusedInsertHandsTheEventBack() async throws {
        let (s, _) = await store { r in r.method == "POST" ? (Data(), 403) : nil }
        var back: CalendarEvent?
        s.onInsertFailed = { e, _ in back = e }
        let start = DemoDataV4.now.addingTimeInterval(3600)
        let draft = CalendarEvent(calendarID: "google:sam.rivera@example.com/v4.personal", title: "Planning", start: start,
                                  end: start.addingTimeInterval(1800), notes: "Agenda")
        var made = try s.create(draft, notify: false)
        made.title = "Planning with Sam"           // edited while the insert is on the way
        try s.update(made, span: .this, notify: false)
        await s.idle()
        #expect(back?.id == draft.id && back?.title == "Planning with Sam" && back?.notes == "Agenda")
        #expect(s.searchCorpus(around: .now).first { $0.title.hasPrefix("Planning") } == nil)
        // deleted (or undone) while on the way: it does not come back
        back = nil
        try s.delete(try s.create(draft, notify: false), span: .this, notify: false)
        await s.idle()
        #expect(back == nil)
    }

    /// HORION-22: an edit made while the insert is on the way comes back also when a sync round ran in between.
    @Test func aRefusedInsertKeepsItsEditOverASyncRound() async throws {
        let (s, _) = await store { r in
            guard r.method == "POST" else { return nil }
            Thread.sleep(forTimeInterval: 0.5)          // the refusal comes after the sync round below
            return (Data(), 403)
        }
        var back: CalendarEvent?
        s.onInsertFailed = { e, _ in back = e }
        let start = DemoDataV4.now.addingTimeInterval(3600)
        var made = try s.create(CalendarEvent(calendarID: "google:sam.rivera@example.com/v4.personal", title: "Planning", start: start,
                                              end: start.addingTimeInterval(1800)), notify: false)
        made.title = "Renamed"
        try s.update(made, span: .this, notify: false)
        s.sync()
        await s.idle()
        #expect(back?.title == "Renamed")
    }

    /// HORION-22: quit waits for a write on the way, not for a sync round or the People read.
    @Test func quitWaitsForWritesOnly() async throws {
        let (s, _) = await store()
        s.sync()
        s.track(1)
        #expect(!s.isWriting && s.inFlight > 0)
        s.track(-1)
        var e = try #require(event(s, "wg"))
        e.title = "Flat dinner and games"
        try s.update(e, span: .this, notify: false)
        #expect(s.isWriting)
        await s.idle()
        #expect(!s.isWriting)
    }

    @Test func diskCacheShowsEventsBeforeTheFirstSync() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("horion-google-\(UUID().uuidString)")
        let url = dir.appendingPathComponent("cache.json")
        let server = DemoGoogleServer()
        let s = GoogleStore(email: DemoGoogleServer.email, api: GoogleCalendarAPI(http: server.client, token: { "t" }), zone: zone, cacheURL: url)
        s.deliver = GoogleStore.taskDeliver
        s.sync(); await s.idle()
        let offline = GoogleStore(email: DemoGoogleServer.email, api: GoogleCalendarAPI(http: FakeHTTPClient { _ in (Data(), 503) }, token: { "t" }), zone: zone, cacheURL: url)
        #expect(offline.searchCorpus(around: .now).count == s.searchCorpus(around: .now).count && offline.accounts == s.accounts)
        try? FileManager.default.removeItem(at: dir)
    }

    /// HORION-45: a cache from before still has the email default in the sync's minutes; the calendar list (with methods) wins.
    @Test func anOldCacheShowsNoEmailDefault() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("horion-google-\(UUID().uuidString)")
        let url = dir.appendingPathComponent("cache.json")
        let s = GoogleStore(email: DemoGoogleServer.email, api: GoogleCalendarAPI(http: DemoGoogleServer().client, token: { "t" }), zone: zone, cacheURL: url)
        s.deliver = GoogleStore.taskDeliver
        s.sync(); await s.idle()
        // the cache as an older Horion wrote it: Flat dinner uses the defaults, 10 min popup and an email one day before
        var json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var cals = try #require(json["calendars"] as? [[String: Any]])
        for i in cals.indices { cals[i]["defaultReminders"] = [["method": "popup", "minutes": 10], ["method": "email", "minutes": 1440]] }
        var syncs = try #require(json["syncs"] as? [String: [String: Any]])
        for (k, var v) in syncs {
            v["defaultReminders"] = [10, 1440]
            if var items = v["items"] as? [String: [String: Any]], items["wg"] != nil { items["wg"]?["reminders"] = ["useDefault": true]; v["items"] = items }
            syncs[k] = v
        }
        json["calendars"] = cals; json["syncs"] = syncs
        try JSONSerialization.data(withJSONObject: json).write(to: url)
        let offline = GoogleStore(email: DemoGoogleServer.email, api: GoogleCalendarAPI(http: FakeHTTPClient { _ in (Data(), 503) }, token: { "t" }), zone: zone, cacheURL: url)
        #expect(event(offline, "wg")?.reminders == [10])
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: CompositeStore

    @Test func compositeHidesTheCalDAVDuplicateAndRoutesWrites() async throws {
        let base = DemoStore()
        let c = CompositeStore(base: base)
        let (g, http) = await store()
        #expect(c.accounts.map(\.name) == ["sam.rivera@example.com", "sam@northwind.example", "sam@sideproject.example"])
        c.add(g)
        // EventKit's copy of the Google account is hidden; the Google account comes from the API
        #expect(c.accounts.map(\.name) == ["sam@northwind.example", "sam@sideproject.example", "sam.rivera@example.com"])
        #expect(c.hiddenBaseAccounts.map(\.name) == ["sam.rivera@example.com"])
        let week = DateInterval(start: DemoDataV4.weekStart, duration: 7 * 86400)
        let titles = c.events(in: week).filter { $0.title == "Flat dinner" }
        #expect(titles.count == 1 && titles[0].id.hasPrefix("google:"))
        // capabilities per calendar: Google yes; the base store (demo here, EventKit in the app) its own
        base.canSendUpdates = false; base.canRespond = false
        #expect(c.canSendUpdates(calendarID: g.defaultCalendarID!) && !c.canSendUpdates(calendarID: DemoDataV4.work))
        #expect(c.canRespond(calendarID: g.defaultCalendarID!) && !c.canRespond(calendarID: DemoDataV4.work))
        var e = titles[0]
        e.title = "Flat dinner, routed"
        try c.update(e, span: .this, notify: true)
        await g.idle()
        #expect(http.sent.last?.method == "PATCH")
        var w = try #require(c.events(in: week).first { $0.calendarID == DemoDataV4.work })
        w.title = "Work, routed"
        try c.update(w, span: .this)
        #expect(base.events(in: week).contains { $0.title == "Work, routed" })
        c.remove(email: DemoGoogleServer.email)
        #expect(c.accounts.count == 3 && c.events(in: week).contains { $0.title == "Flat dinner" && !$0.id.hasPrefix("google:") })
    }

    // MARK: Accounts and config

    @Test func configReadsOnlyARealClientID() {
        #expect(GoogleConfig.load(info: nil, env: [:]).clientID == nil)
        #expect(GoogleConfig.load(info: ["HorionGoogleClientID": ""], env: [:]).clientID == nil)
        #expect(GoogleConfig.load(info: ["HorionGoogleClientID": "$(GOOGLE_ID)"], env: [:]).clientID == nil)
        let c = GoogleConfig.load(info: nil, env: ["HORION_GOOGLE_CLIENT_ID": "1234-abc.apps.googleusercontent.com"])
        #expect(c.clientID == "1234-abc.apps.googleusercontent.com")
    }

    @Test func modelUsesThePerCalendarCapabilities() async throws {
        let base = DemoStore()
        base.canSendUpdates = false; base.canRespond = false
        let o = LaunchOptions.parse(["Horion", "--fixture", "v4", "--freeze-clock"])
        let m = AppModel(store: CompositeStore(base: base), options: o, persist: false)
        _ = try await m.connectDemoGoogleAndWait()
        #expect(m.services.google.accounts.map(\.email) == ["sam.rivera@example.com"])
        let flat = try #require(m.store.searchCorpus(around: m.now).first { $0.title == "Flat dinner" })
        let hours = try #require(m.store.searchCorpus(around: m.now).first { $0.title == "Office hours" })     // the base store's Side project calendar
        #expect(m.buffersUpdates(flat) && !m.buffersUpdates(hours))
        #expect(m.canRespond(m.store.searchCorpus(around: m.now).first { $0.title == "Family dinner" }!) && !m.canRespond(hours))
    }
}

extension GoogleStoreTests {
    @Test func moveKeepsTheEventAndItsGuests() async throws {
        let (s, http) = await store()
        var e = try #require(event(s, "wg"))
        e.calendarID = "google:sam.rivera@example.com/\(DemoDataV4.family)"
        e.title = "Flat dinner (family)"
        let moved = try s.update(e, span: .this, notify: false)
        await s.idle()
        let mv = try #require(http.sent.first { $0.path.hasSuffix("/events/wg/move") })
        #expect(mv.method == "POST" && mv.query["destination"] == DemoDataV4.family && mv.query["sendUpdates"] == "none")
        #expect(!http.sent.contains { $0.method == "DELETE" || $0.method == "POST" && $0.path.hasSuffix("/events") })
        let now = try #require(s.searchCorpus(around: .now).first { $0.id == moved.id })
        #expect(now.calendarID.hasSuffix(DemoDataV4.family) && now.title == "Flat dinner (family)" && now.attendees.count == 5 && CallLink.parse(now)?.kind == .meet)
        #expect(s.searchCorpus(around: .now).filter { $0.title.hasPrefix("Flat dinner") }.count == 1)
    }

    @Test func moveToAnotherStoreIsRefusedWithoutAWrite() async throws {
        let (s, http) = await store()
        var e = try #require(event(s, "wg"))
        let before = http.sent.count
        e.calendarID = DemoDataV4.work          // a macOS Calendar calendar
        e.title = "Elsewhere"
        #expect(throws: GoogleStore.NotGoogle.self) { try s.update(e, span: .this, notify: false) }
        #expect(http.sent.count == before && event(s, "wg")?.title == "Flat dinner")
    }

    @Test func editAndDeleteBeforeTheInsertReturns() async throws {
        let gate = Gate()
        let server = DemoGoogleServer()
        let http = FakeHTTPClient { r in
            if r.method == "POST" && r.path.hasSuffix("/events") { gate.wait() }
            return server.handle(r)
        }
        let s = GoogleStore(email: DemoGoogleServer.email, api: GoogleCalendarAPI(http: http, token: { "t" }), zone: zone)
        s.deliver = GoogleStore.taskDeliver
        s.sync(); await s.idle()
        let cal = "google:sam.rivera@example.com/v4.personal"
        let start = DemoDataV4.now.addingTimeInterval(7200)
        var made = try s.create(CalendarEvent(calendarID: cal, title: "Draft", start: start, end: start.addingTimeInterval(1800)), notify: false)
        made.title = "Draft, renamed"
        try s.update(made, span: .this, notify: false)            // the insert has not come back
        #expect(s.searchCorpus(around: .now).first { $0.id == made.id }?.title == "Draft, renamed")
        gate.open()
        await s.idle()
        let patch = try #require(http.sent.last { $0.method == "PATCH" })
        #expect(patch.json?["summary"] as? String == "Draft, renamed" && made.id.hasSuffix(patch.path.split(separator: "/").last ?? "?"))
        // and a delete that waits for its insert
        gate.close()
        let other = try s.create(CalendarEvent(calendarID: cal, title: "Gone", start: start, end: start.addingTimeInterval(600)), notify: false)
        try s.delete(other, span: .this, notify: false)
        gate.open()
        await s.idle()
        #expect(http.sent.last?.method == "DELETE" && !s.searchCorpus(around: .now).contains { $0.title == "Gone" })
    }

    @Test func writesDuringASyncSurviveItsResult() async throws {
        let slow = Gate()
        let server = DemoGoogleServer()
        let http = FakeHTTPClient { r in
            // the events list is read now, but answered only after the write below
            if r.method == "GET" && r.path.hasSuffix("/events") && r.query["syncToken"] != nil {
                let answer = server.handle(r)
                slow.wait()
                return answer
            }
            return server.handle(r)
        }
        let s = GoogleStore(email: DemoGoogleServer.email, api: GoogleCalendarAPI(http: http, token: { "t" }), zone: zone)
        s.deliver = GoogleStore.taskDeliver
        s.sync(); await s.idle()
        slow.close()
        defer { slow.open() }
        s.sync()
        var e = try #require(event(s, "g1"))
        e.title = "Written during the sync"
        try s.update(e, span: .this, notify: false)
        try await waitOnMainLoop("the write was answered") { http.sent.contains { $0.method == "PATCH" } && s.inFlight <= 1 }
        slow.open()
        await s.idle()
        #expect(event(s, "g1")?.title == "Written during the sync")
    }

    @Test func oneFailingCalendarKeepsTheOthers() async throws {
        let breakFamily = LockedFlag()
        let (s, _) = await store { r in
            r.path.contains("/calendars/\(DemoDataV4.family)/events") && !breakFamily.isOn ? (Data(#"{"error":{"code":500}}"#.utf8), 500) : nil
        }
        // the first round failed for Family only
        #expect(s.lastError == "1 calendar did not sync" && event(s, "wg") != nil && event(s, "w8") == nil)
        breakFamily.set()
        s.sync(); await s.idle()
        #expect(event(s, "w8") != nil && s.lastError == nil)
    }

    @Test func aPlainCallLinkGoesIntoTheLocation() async throws {
        let (s, http) = await store()
        var e = try #require(event(s, "a5"))      // Evening walk: no location, no call
        e.conferencing = "https://zoom.us/j/5551234567"
        try s.update(e, span: .this, notify: false)
        await s.idle()
        let p = try #require(http.sent.last { $0.method == "PATCH" })
        #expect(p.json?["conferenceData"] == nil && p.query["conferenceDataVersion"] == nil && p.json?["location"] as? String == "https://zoom.us/j/5551234567")
        #expect(CallLink.parse(event(s, "a5")!)?.kind == .zoom)
    }

    @Test func queryValuesArePercentEncoded() async throws {
        let r = GoogleCalendarAPI.request("GET", ["calendars", "a#b@example.com", "events"], query: [("syncToken", "CP+a/b=="), ("pageToken", "x y")], token: "t")
        let raw = r.url!.absoluteString
        #expect(raw.contains("syncToken=CP%2Ba%2Fb%3D%3D") && raw.contains("pageToken=x%20y") && raw.contains("/calendars/a%23b@example.com/events"))
        #expect(FakeHTTPClient.Sent(method: "GET", url: r.url!, body: nil).query["syncToken"] == "CP+a/b==")
    }

    @Test func removingRevokesAndLeavesNoCache() async throws {
        let m = makeModelV4Composite()
        let g = try await m.connectDemoGoogleAndWait()
        let http = try #require(g.api.http as? FakeHTTPClient)
        m.disconnectGoogle(DemoGoogleServer.email)
        try await waitOnMainLoop("Google was asked to end the access") { http.sent.contains { $0.url.host == "oauth2.googleapis.com" } }
        let rv = try #require(http.sent.first { $0.url.path == "/revoke" })
        #expect(rv.method == "POST" && String(decoding: rv.body ?? Data(), as: UTF8.self) == "token=demo")
        #expect(g.isClosed && m.services.google.accounts.isEmpty)
    }

    @Test func thisAndFollowingSplitsTheSeries() async throws {
        // the demo server has no main events and no `recurringEventId` on g1: answer its GET as the series' main event
        let master = GEvent(id: "g1", summary: "Long run", start: GDateTime(dateTime: "2026-09-06T09:45:00+02:00", timeZone: "Europe/Berlin"),
                            end: GDateTime(dateTime: "2026-09-06T11:30:00+02:00", timeZone: "Europe/Berlin"), recurrence: ["RRULE:FREQ=WEEKLY;BYDAY=SU"])
        let (s, http) = await store { r in
            r.method == "GET" && r.path.hasSuffix("/events/g1") ? ((try? JSONEncoder().encode(master)) ?? Data(), 200) : nil
        }
        let old = try #require(event(s, "g1"))
        var e = old
        e.start = old.start.addingTimeInterval(3600); e.end = old.end.addingTimeInterval(3600)
        try s.update(e, span: .future, notify: false)
        await s.idle()
        let insert = try #require(http.sent.last { $0.method == "POST" && $0.path.hasSuffix("/events") })
        #expect(insert.json?["summary"] as? String == "Long run" && (insert.json?["recurrence"] as? [String]) == ["RRULE:FREQ=WEEKLY;BYDAY=SU"])
        #expect((insert.json?["start"] as? [String: Any])?["dateTime"] as? String == RFC3339.string(e.start, zone: zone))
        let trim = try #require(http.sent.last { $0.method == "PATCH" && $0.path.hasSuffix("/events/g1") })
        let rule = try #require((trim.json?["recurrence"] as? [String])?.first.flatMap(RRule.parse))
        #expect(rule.until == old.start.addingTimeInterval(-1) && trim.query["sendUpdates"] == "none")
    }

    /// HORION-45: a series change keeps the main event's email reminder, not the opened occurrence's own one.
    @Test func seriesChangesKeepTheMainEventsEmailReminders() async throws {
        let master = GEvent(id: "g1", summary: "Long run", start: GDateTime(dateTime: "2026-09-06T09:45:00+02:00", timeZone: "Europe/Berlin"),
                            end: GDateTime(dateTime: "2026-09-06T11:30:00+02:00", timeZone: "Europe/Berlin"),
                            reminders: GReminders(useDefault: false, overrides: [GReminder(minutes: 10), GReminder(method: "email", minutes: 1440)]),
                            recurrence: ["RRULE:FREQ=WEEKLY;BYDAY=SU"])
        let seeded = DemoGoogleServer()
        for span in [EditSpan.all, .future] {
            let (s, http) = await store { r in
                if r.method == "GET" && r.path.hasSuffix("/events/g1") { return ((try? JSONEncoder().encode(master)) ?? Data(), 200) }
                // the opened occurrence has its own email reminder one hour before
                guard r.method == "GET", r.path.hasSuffix("/events"), case let (data, 200) = seeded.handle(r),
                      var page = try? JSONDecoder().decode(GEventsPage.self, from: data) else { return nil }
                for i in (page.items ?? []).indices where page.items?[i].id == "g1" {
                    page.items?[i].reminders?.overrides?.append(GReminder(method: "email", minutes: 60))
                }
                return ((try? JSONEncoder().encode(page)) ?? data, 200)
            }
            var e = try #require(event(s, "g1"))
            e.reminders = [5]
            try s.update(e, span: span, notify: false)
            await s.idle()
            let sent = try #require(http.sent.last { span == .all ? $0.method == "PATCH" && $0.json?["reminders"] != nil : $0.method == "POST" })
            let overrides = (sent.json?["reminders"] as? [String: Any])?["overrides"] as? [[String: Any]]
            #expect(overrides?.map { "\($0["method"] ?? "") \($0["minutes"] ?? "")" } == ["popup 5", "email 1440"], "\(span)")
        }
    }

    /// `moved`: the opened 4 Oct occurrence is the 11 Oct place, moved a week earlier: the series splits at its place (#71 review).
    @Test(arguments: [false, true]) func thisAndFollowingOfACountedSeriesRepeatsOnlyWhatIsLeft(moved: Bool) async throws {
        let master = GEvent(id: "g1", summary: "Long run", start: GDateTime(dateTime: "2026-09-06T09:45:00+02:00", timeZone: "Europe/Berlin"),
                            end: GDateTime(dateTime: "2026-09-06T11:30:00+02:00", timeZone: "Europe/Berlin"), recurrence: ["RRULE:FREQ=WEEKLY;BYDAY=SU;COUNT=10"])
        // all ten Sundays from 6 Sep: four lie before the 4 Oct occurrence; the first was moved after it and still counts
        let page = GEventsPage(items: (0..<10).map { i in
            let day = RFC3339.date("2026-09-06T07:45:00Z")!.addingTimeInterval(Double(i) * 7 * 86400)
            var g = GEvent(id: "g1_\(i)", start: GDateTime(dateTime: RFC3339.string(i == 0 ? day.addingTimeInterval(60 * 86400) : day, zone: TimeZone(identifier: "UTC")!)))
            g.originalStartTime = GDateTime(dateTime: RFC3339.string(day, zone: TimeZone(identifier: "UTC")!))
            return g
        })
        let seeded = DemoGoogleServer()
        let (s, http) = await store { r in
            if r.method == "GET" && r.path.hasSuffix("/events/g1") { return ((try? JSONEncoder().encode(master)) ?? Data(), 200) }
            if r.method == "GET" && r.path.hasSuffix("/events/g1/instances") { return ((try? JSONEncoder().encode(page)) ?? Data(), 200) }
            guard moved, r.method == "GET", r.path.hasSuffix("/events"), case let (data, 200) = seeded.handle(r),
                  var list = try? JSONDecoder().decode(GEventsPage.self, from: data) else { return nil }
            for i in (list.items ?? []).indices where list.items?[i].id == "g1" {
                list.items?[i].originalStartTime = GDateTime(dateTime: "2026-10-11T07:45:00Z")
            }
            return ((try? JSONEncoder().encode(list)) ?? data, 200)
        }
        let old = try #require(event(s, "g1"))
        var e = old
        e.title = "Long run (new route)"
        try s.update(e, span: .future, notify: false)
        await s.idle()
        let asked = try #require(http.sent.last { $0.path.hasSuffix("/events/g1/instances") })
        #expect(asked.query["timeMax"] == nil, "all instances: a moved one counts by its place")
        #expect(old.start == RFC3339.date("2026-10-04T07:45:00Z"))
        let insert = try #require(http.sent.last { $0.method == "POST" && $0.path.hasSuffix("/events") })
        #expect((insert.json?["recurrence"] as? [String]) == ["RRULE:FREQ=WEEKLY;BYDAY=SU;COUNT=\(moved ? 5 : 6)"], moved ? "5 of 10 are past" : "4 of 10 are past")
        let trim = try #require(http.sent.last { $0.method == "PATCH" && $0.path.hasSuffix("/events/g1") })
        #expect((trim.json?["recurrence"] as? [String])?.first?.contains("COUNT") == false)
    }

    @Test func undoOfADeleteEmailsNobody() async throws {
        let m = makeModelV4Composite()
        let g = try await m.connectDemoGoogleAndWait()
        let http = try #require(g.api.http as? FakeHTTPClient)
        let wg = try #require(m.store.searchCorpus(around: m.now).first { $0.title == "Flat dinner" })
        #expect(m.delete(wg, span: .this, notify: false) && m.toast?.undo == true)
        m.undo()
        try await waitOnMainLoop("the undo reached Google") { g.inFlight == 0 }
        // the event itself comes back, with its guests' replies, its Meet link and its id: a new one would invite everybody again
        let patch = try #require(http.sent.last { $0.method == "PATCH" })
        #expect(patch.query["sendUpdates"] == "none" && patch.json as? [String: String] == ["status": "confirmed"] && !http.sent.contains { $0.method == "POST" })
        let back = try #require(m.event(id: wg.id))
        #expect(back.attendees == wg.attendees && back.conferencing == wg.conferencing && back.location == wg.location)
        #expect(m.store.searchCorpus(around: m.now).filter { $0.title == "Flat dinner" }.count == 1)
    }

    /// HORION-67: "All events" of a Google series can be undone: the deleted main event is confirmed again, without mail. The undo
    /// also works while the delete is still on its way.
    @Test(arguments: [false, true]) func undoOfADeletedSeriesConfirmsItAgain(atOnce: Bool) async throws {
        let (s, http) = await seriesStore()
        let all = s.series(of: try #require(event(s, "yoga_1"))).count
        let e = try #require(event(s, "yoga_2"))
        try s.delete(e, span: .all, notify: true)
        #expect(s.series(of: e).isEmpty)
        if !atOnce { await s.idle() }
        s.restoreDeletedSeries(e)
        await s.idle()
        let patch = try #require(http.sent.last { $0.method == "PATCH" })
        #expect(patch.path.hasSuffix("/events/yoga") && patch.json?["status"] as? String == "confirmed" && patch.query["sendUpdates"] == "none")
        #expect(s.series(of: e).count == all && all == 3)
        s.sync(); await s.idle()
        #expect(s.series(of: e).count == all)
    }

    /// "This and following": the old series gets its old rule back.
    @Test func undoOfThisAndFollowingPutsTheRuleBack() async throws {
        let (s, http) = await seriesStore()
        let e = try #require(event(s, "yoga_2"))
        try s.delete(e, span: .future, notify: false)
        #expect(s.series(of: e).map(\.id).allSatisfy { $0.hasSuffix("yoga_1") })
        await s.idle()
        s.restoreDeletedSeries(e)
        await s.idle()
        let rules = http.sent.filter { $0.method == "PATCH" }.compactMap { ($0.json?["recurrence"] as? [String])?.first }
        #expect(rules.count == 2 && rules[0].contains("UNTIL=") && rules[1] == "RRULE:FREQ=WEEKLY")
        #expect(s.series(of: e).count == 3)
    }

    /// HORION-62: undo of a new repeating event after the next sync brought its occurrences deletes the series at Google.
    @Test func undoOfANewSeriesAfterTheNextRoundDeletesIt() async throws {
        let (s, http) = await seriesStore(seeded: false)
        let start = DemoDataV4.now.addingTimeInterval(86400)
        let made = try s.create(CalendarEvent(calendarID: s.calendarKey(DemoDataV4.personal), title: "Yoga", start: start, end: start.addingTimeInterval(3600),
                                              recurrence: Recurrence(frequency: .weekly)), notify: false)
        await s.idle()
        s.sync(); await s.idle()
        try #require(event(s, "yoga_1") != nil && !s.events(in: DateInterval(start: start, duration: 60)).contains { $0.id == made.id })
        try s.delete(made, span: .all, notify: false)
        await s.idle()
        let del = try #require(http.sent.last { $0.method == "DELETE" })
        #expect(del.path.hasSuffix("/events/yoga") && del.query["sendUpdates"] == "none")
        #expect(!s.searchCorpus(around: .now).contains { $0.title == "Yoga" })
    }

    /// Deleted on another device meanwhile: nothing left to do, and no error.
    @Test func deletingWhatIsGoneAlreadyIsNoError() async throws {
        let (s, _) = await store { $0.method == "DELETE" ? (Data(), 410) : nil }
        var refused = 0
        s.onRefused = { refused += 1 }
        try s.delete(try #require(event(s, "wg")), span: .this, notify: false)
        await s.idle()
        #expect(refused == 0 && event(s, "wg") == nil)
    }

    /// HORION-42: a sync that brought nothing maps nothing, writes no file and tells nobody.
    @Test func aRoundWithoutNewsWritesNothing() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("horion-google-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("cache.json")
        let s = GoogleStore(email: DemoGoogleServer.email, api: GoogleCalendarAPI(http: DemoGoogleServer().client, token: { "t" }), zone: zone, cacheURL: url)
        s.deliver = GoogleStore.taskDeliver
        s.sync(); await s.idle()
        try FileManager.default.removeItem(at: url)
        var changes = 0
        s.onChange = { changes += 1 }
        s.sync(); await s.idle()
        #expect(changes == 0 && !FileManager.default.fileExists(atPath: url.path))
    }

    /// A small Google with one weekly series, "yoga", of three occurrences. An insert makes that series (like Google, the next
    /// round then lists the occurrences and not the main event).
    func seriesStore(seeded: Bool = true, rule: String = "RRULE:FREQ=WEEKLY") async -> (GoogleStore, FakeHTTPClient) {
        let there = LockedRule(seeded ? "yes" : ""), zone = zone
        let main = GEvent(id: "yoga", status: "confirmed", summary: "Yoga", start: GDateTime(dateTime: "2026-10-01T08:00:00+02:00", timeZone: zone.identifier),
                          end: GDateTime(dateTime: "2026-10-01T09:00:00+02:00", timeZone: zone.identifier), recurrence: [rule])
        let http = FakeHTTPClient { r in
            func json<T: Encodable>(_ v: T) -> (Data, Int) { ((try? JSONEncoder().encode(v)) ?? Data(), 200) }
            if r.path.hasSuffix("/calendarList") { return json(GCalendarList(items: [GCalendarListEntry(id: DemoDataV4.personal, summary: "Personal", accessRole: "owner", primary: true)])) }
            switch r.method {
            case "GET" where r.path.hasSuffix("/events"):
                let items = there.value.isEmpty ? [] : [1, 8, 15].enumerated().map { i, day in
                    GEvent(id: "yoga_\(i + 1)", status: "confirmed", summary: "Yoga", start: GDateTime(dateTime: String(format: "2026-10-%02dT08:00:00+02:00", day)),
                           end: GDateTime(dateTime: String(format: "2026-10-%02dT09:00:00+02:00", day)), recurringEventId: "yoga")
                }
                return json(GEventsPage(items: items, nextSyncToken: "t"))
            case "DELETE": there.value = ""; return (Data(), 204)
            case "POST", "PATCH": there.value = "yes"; return json(main)
            default: return json(main)
            }
        }
        let s = GoogleStore(email: DemoGoogleServer.email, api: GoogleCalendarAPI(http: http, token: { "t" }), zone: zone)
        s.deliver = GoogleStore.taskDeliver
        s.sync(); await s.idle()
        return (s, http)
    }

    /// HORION-78: a whole series dragged into the all-day row is written as days, and the time it had is cleared.
    @Test func aSeriesThatBecomesAllDayIsSentAsDays() async throws {
        let (s, http) = await seriesStore()
        var e = try #require(event(s, "yoga_2"))
        let m = CalendarMath(timeZone: zone)
        e.isAllDay = true; e.start = m.addDays(m.startOfDay(e.start), 1); e.end = m.addDays(e.start, 1)
        try s.update(e, span: .all, notify: false)
        await s.idle()
        let p = try #require(http.sent.last { $0.method == "PATCH" && $0.path.hasSuffix("/events/yoga") })
        let start = try #require(p.json?["start"] as? [String: Any]), end = try #require(p.json?["end"] as? [String: Any])
        #expect(start["date"] as? String == "2026-10-02" && end["date"] as? String == "2026-10-03")
        #expect(start["dateTime"] is NSNull && end["dateTime"] is NSNull)
    }

    /// HORION-82: Thursday to Wednesday, and the rule says Wednesday too.
    @Test(arguments: [EditSpan.all, .future]) func aSeriesMovedToAnotherWeekdayRepeatsThere(span: EditSpan) async throws {
        let (s, http) = await seriesStore(rule: "RRULE:FREQ=WEEKLY;BYDAY=TH;COUNT=3")
        var e = try #require(event(s, "yoga_2"))
        e.start.addTimeInterval(-86400); e.end.addTimeInterval(-86400)
        try s.update(e, span: span, notify: false)
        await s.idle()
        let p = try #require(http.sent.last { span == .all ? $0.method == "PATCH" : $0.method == "POST" })
        #expect(p.json?["recurrence"] as? [String] == ["RRULE:FREQ=WEEKLY;BYDAY=WE;COUNT=3"])
        #expect((p.json?["start"] as? [String: Any])?["dateTime"] as? String == (span == .all ? "2026-09-30T08:00:00+02:00" : "2026-10-07T08:00:00+02:00"))
    }

    @Test func aRuleThatCannotMoveIsLeftAloneAndSaysSo() async throws {
        let (s, http) = await seriesStore(rule: "RRULE:FREQ=MONTHLY;BYDAY=MO,TU,WE,TH,FR;BYSETPOS=1")
        var said: String?
        s.onError = { said = $0 }
        var e = try #require(event(s, "yoga_1"))
        e.start.addTimeInterval(86400); e.end.addTimeInterval(86400)
        try s.update(e, span: .all, notify: false)
        await s.idle()
        #expect(!http.sent.contains { $0.method == "PATCH" } && said?.contains("cannot move the day") == true)
        #expect(event(s, "yoga_1")?.start == e.start.addingTimeInterval(-86400))
    }

    @Test func undoOfOneDeletedOccurrenceMakesNoSecondSeries() async throws {
        let m = makeModelV4Composite()
        let g = try await m.connectDemoGoogleAndWait()
        let http = try #require(g.api.http as? FakeHTTPClient)
        // an occurrence carries its series' rule (`loadRecurrence`)
        var run = try #require(g.searchCorpus(around: m.now).first { $0.title == "Long run" })
        run.seriesID = run.seriesID ?? "series"; run.recurrence = Recurrence(frequency: .weekly, weekdays: [1])
        #expect(m.delete(run, span: .this, notify: false))
        m.undo()
        try await waitOnMainLoop("the undo reached Google") { g.inFlight == 0 }
        #expect(http.sent.last { $0.method == "PATCH" }?.path.hasSuffix("/events/g1") == true && !http.sent.contains { $0.method == "POST" })
    }

    @Test func compositeIsAuthorizedWithGoogleAlone() async {
        let c = CompositeStore(base: DemoStore(authorization: .denied))
        #expect(c.authorization == .denied)
        let (g, _) = await store()
        c.add(g)
        #expect(c.authorization == .authorized)
    }

    @Test func eventKitCopiesAreHiddenByICalUID() async throws {
        let base = DemoStore()
        let c = CompositeStore(base: base)
        let (g, _) = await store()
        c.add(g)
        // an EventKit copy of Flat dinner in a calendar named differently from the Google address
        var copy = CalendarEvent(calendarID: DemoDataV4.work, title: "Flat dinner (CalDAV copy)", start: DemoDataV4.now, end: DemoDataV4.now.addingTimeInterval(3600))
        copy.externalID = "wg@google.com"
        _ = try base.create(copy, notify: false)
        let week = DateInterval(start: DemoDataV4.weekStart, duration: 7 * 86400)
        #expect(!c.events(in: week).contains { $0.title == "Flat dinner (CalDAV copy)" })
        #expect(base.events(in: week).contains { $0.title == "Flat dinner (CalDAV copy)" })
        // the Google calendar hidden in the sidebar: the copy shows
        let flat = try #require(g.searchCorpus(around: .now).first { $0.externalID == "wg@google.com" })
        c.hiddenCalendarIDs = [flat.calendarID]
        #expect(c.events(in: week).contains { $0.title == "Flat dinner (CalDAV copy)" })
    }

    @Test func aMoveIntoAHiddenCalendarShowsTheCopyAtOnce() async throws {
        let gate = Gate()
        let (g, _) = await store { r in if r.path.hasSuffix("/move") { gate.wait() }; return nil }
        let base = DemoStore()
        let c = CompositeStore(base: base)
        c.add(g)
        var copy = CalendarEvent(calendarID: DemoDataV4.work, title: "Flat dinner (CalDAV copy)", start: DemoDataV4.now, end: DemoDataV4.now.addingTimeInterval(3600))
        copy.externalID = "wg@google.com"
        _ = try base.create(copy, notify: false)
        let family = g.calendarKey(DemoDataV4.family)
        c.hiddenCalendarIDs = [family]
        var flat = try #require(g.searchCorpus(around: .now).first { $0.externalID == "wg@google.com" })
        flat.calendarID = family
        _ = try c.update(flat, span: .this)
        // Google has not answered the move yet
        let week = DateInterval(start: DemoDataV4.weekStart, duration: 7 * 86400)
        #expect(c.events(in: week).contains { $0.title == "Flat dinner (CalDAV copy)" })
        gate.open()
        await g.idle()
        #expect(c.events(in: week).contains { $0.title == "Flat dinner (CalDAV copy)" })
    }
}

@MainActor func makeModelV4Composite() -> AppModel {
    let o = LaunchOptions.parse(["Horion", "--fixture", "v4", "--freeze-clock"])
    return AppModel(store: CompositeStore(base: DemoStore()), options: o, persist: false)
}

/// Blocks a fake server answer until opened.
final class Gate: @unchecked Sendable {
    private let c = NSCondition()
    private var shut = true
    func wait() { c.lock(); while shut { c.wait() }; c.unlock() }
    func open() { c.lock(); shut = false; c.broadcast(); c.unlock() }
    func close() { c.lock(); shut = true; c.unlock() }
}

final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var fired = false
    /// True once.
    func take() -> Bool { lock.withLock { defer { fired = true }; return !fired } }
    var isOn: Bool { lock.withLock { fired } }
    func set() { lock.withLock { fired = true } }
}

/// Review fix 8: refresh tokens.
@Suite("Google tokens")
struct GoogleTokenTests {
    func tokenJSON(_ access: String, refresh: String? = nil) -> Data {
        Data((refresh.map { #"{"access_token":"\#(access)","expires_in":3600,"refresh_token":"\#($0)"}"# } ?? #"{"access_token":"\#(access)","expires_in":3600}"#).utf8)
    }

    @Test func invalidGrantNeedsReconnectAndIsNotRetried() async {
        let http = FakeHTTPClient { _ in (Data(#"{"error":"invalid_grant","error_description":"Token has been expired or revoked."}"#.utf8), 400) }
        let p = GoogleTokenProvider(clientID: "c", refreshToken: "r", http: http, retryDelay: 0)
        await #expect(throws: GoogleCalendarAPI.APIError.needsReconnect) { try await p.token() }
        #expect(http.sent.count == 1)
    }

    @Test func serverErrorsAreRetriedAndARotatedTokenIsKept() async throws {
        let n = Counter()
        let http = FakeHTTPClient { _ in n.next() < 2 ? (Data(), 503) : (self.tokenJSON("A1", refresh: "R2"), 200) }
        let rotated = Box()
        let p = GoogleTokenProvider(clientID: "c", refreshToken: "R1", http: http, retryDelay: 0) { rotated.set($0) }
        #expect(try await p.token() == "A1")
        let kept = await p.refreshToken
        #expect(http.sent.count == 3 && rotated.get() == "R2" && kept == "R2")
        // cached until it expires
        #expect(try await p.token() == "A1" && http.sent.count == 3)
    }

    @Test func aStoreThatLosesItsTokenAsksToReconnect() async {
        let http = FakeHTTPClient { r in r.url.host == "oauth2.googleapis.com" ? (Data(#"{"error":"invalid_grant"}"#.utf8), 400) : (Data(), 500) }
        let p = GoogleTokenProvider(clientID: "c", refreshToken: "r", http: http, retryDelay: 0)
        let s = await GoogleStore(email: "a@example.com", api: GoogleCalendarAPI(http: http, token: { try await p.token() }))
        await MainActor.run { s.deliver = GoogleStore.taskDeliver; s.sync() }
        await s.idle()
        #expect(await s.needsReconnect)
        let info = await MainActor.run { GoogleAccountInfo(email: "a", accountID: "x", calendarCount: 0, peopleCount: 0, needsReconnect: s.needsReconnect).statusLine }
        #expect(info.contains("Connect it again"))
    }
}

final class Counter: @unchecked Sendable {
    private let l = NSLock(); private var n = 0
    func next() -> Int { l.withLock { defer { n += 1 }; return n } }
}
final class Box: @unchecked Sendable {
    private let l = NSLock(); private var v: String?
    func set(_ s: String) { l.withLock { v = s } }
    func get() -> String? { l.withLock { v } }
}

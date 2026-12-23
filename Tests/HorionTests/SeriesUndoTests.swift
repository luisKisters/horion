import Testing
import Foundation
import EventKit
import HorionKit
@testable import Horion

/// Google with one weekly series, as strict as it can be: a new time or rule of the main event throws away every day that was changed
/// or taken out alone.
final class SeriesServer: @unchecked Sendable {
    static let zone = DemoDataV4.math.timeZone
    private let lock = NSLock()
    private var mains: [String: GEvent] = [:], days: [String: GEvent] = [:], sent: [String: GEvent] = [:]
    private var _refuses: @Sendable (FakeHTTPClient.Sent) -> Bool = { _ in false }
    /// These requests fail.
    var refuses: @Sendable (FakeHTTPClient.Sent) -> Bool { get { lock.withLock { _refuses } } set { lock.withLock { _refuses = newValue } } }
    private var _loses: @Sendable (FakeHTTPClient.Sent) -> Bool = { _ in false }
    /// These are taken, but the answer is lost.
    var loses: @Sendable (FakeHTTPClient.Sent) -> Bool { get { lock.withLock { _loses } } set { lock.withLock { _loses = newValue } } }
    func edit(_ change: (inout GEvent) -> Void) { lock.withLock { change(&mains["yoga"]!) } }
    static func at(_ d: Date) -> GDateTime { GDateTime(dateTime: RFC3339.string(d, zone: zone), timeZone: zone.identifier) }
    static func date(_ t: GDateTime?) -> Date { GoogleMapping.date(t!, zone: zone)! }

    init(first: Date) {
        mains["yoga"] = GEvent(id: "yoga", status: "confirmed", summary: "Yoga", location: "Hall", start: Self.at(first), end: Self.at(first + 3600), recurrence: ["RRULE:FREQ=WEEKLY;COUNT=6"])
        mains["yoga"]?.iCalUID = "yoga@google.com"
    }
    var main: GEvent? { lock.withLock { mains["yoga"] } }
    var count: Int { lock.withLock { mains.values.count { $0.status != "cancelled" } } }

    private func occurrences() -> [GEvent] {
        mains.values.filter { $0.status != "cancelled" }.flatMap { m -> [GEvent] in
            let first = Self.date(m.start), length = Self.date(m.end).timeIntervalSince(first), line = m.recurrence![0], count = line.split(separator: ";").first { $0.hasPrefix("COUNT=") }.flatMap { Int($0.dropFirst(6)) } ?? 99
            let rule = RRule.recurrence([line.split(separator: ";").filter { !$0.hasPrefix("COUNT") }.joined(separator: ";")])!
            return RepeatRules.starts(rule, first: first, through: first + 60 * 86400, math: DemoDataV4.math).prefix(count).map { s in
                let id = "\(m.id!)_\(Int(s.timeIntervalSince1970))"
                var g = m
                g.id = id; g.recurrence = nil; g.recurringEventId = m.id; g.start = Self.at(s); g.end = Self.at(s + length); g.originalStartTime = g.start
                return days[id] ?? g
            }
        }
    }
    private static func merge(_ g: inout GEvent, _ p: GEvent) {
        for f in [\GEvent.summary, \.location, \.description, \.status] { if let v = p[keyPath: f] { g[keyPath: f] = v.isEmpty ? nil : v } }
        g.start = p.start ?? g.start; g.end = p.end ?? g.end; g.recurrence = p.recurrence ?? g.recurrence
        g.attendees = p.attendees ?? g.attendees; g.reminders = p.reminders ?? g.reminders
    }

    func handle(_ r: FakeHTTPClient.Sent) -> (Data, Int) {
        let answer = answer(r)
        return loses(r) ? (Data(), 0) : answer
    }
    private func answer(_ r: FakeHTTPClient.Sent) -> (Data, Int) {
        lock.lock(); defer { lock.unlock() }
        func json<T: Encodable>(_ v: T) -> (Data, Int) { (try! JSONEncoder().encode(v), 200) }
        let id = r.path.split(separator: "/").last.map(String.init)!, body = r.body.flatMap { try? JSONDecoder().decode(GEvent.self, from: $0) }
        if _refuses(r) { return (Data(), 500) }
        if id == "calendarList" { return json(GCalendarList(items: [GCalendarListEntry(id: "me", summary: "Me", accessRole: "owner", primary: true)])) }
        switch r.method {
        case "GET" where id == "events":
            if let uid = r.query["iCalUID"] {
                let m = mains.values.filter { $0.iCalUID == uid }
                return json(GEventsPage(items: m + days.values.filter { d in m.contains { $0.id == d.recurringEventId } }))
            }
            // what changed since the last round; nothing about a day that Google did not touch
            let now = Dictionary(occurrences().map { ($0.id!, $0) }, uniquingKeysWith: { a, _ in a }), was = r.query["syncToken"] == nil ? [:] : sent
            sent = now
            return json(GEventsPage(items: now.values.filter { was[$0.id!] != $0 } + was.keys.filter { now[$0] == nil }.map { GEvent(id: $0, status: "cancelled") }, nextSyncToken: "t"))
        case "GET" where id == "instances":
            return json(GEventsPage(items: occurrences().filter { r.path.contains("/\($0.recurringEventId!)/") }))
        case "GET":
            return (mains[id] ?? occurrences().first { $0.id == id }).map(json) ?? (Data(), 404)
        case "POST":
            var g = body!; g.status = "confirmed"; g.iCalUID = "\(g.id!)@google.com"
            mains[g.id!] = g
            return json(g)
        case "PATCH":
            let takesCallOff = r.json?["conferenceData"] is NSNull
            if var m = mains[id] {
                if takesCallOff { m.conferenceData = nil }
                Self.merge(&m, body!)
                if body!.start != nil || body!.recurrence != nil { days = days.filter { $0.value.recurringEventId != id } }
                mains[id] = m
                return json(m)
            }
            guard var g = occurrences().first(where: { $0.id == id }) else { return (Data(), 404) }
            Self.merge(&g, body!); days[id] = g
            return json(g)
        case "DELETE":
            if mains[id] != nil { mains[id]?.status = "cancelled"; days = days.filter { $0.value.recurringEventId != id } }
            else if var g = occurrences().first(where: { $0.id == id }) { g.status = "cancelled"; days[id] = g }
            return (Data(), 204)
        default: return (Data(), 400)
        }
    }
}

@MainActor
@Suite("Undo of a change to a whole series")
struct SeriesUndoTests {
    let first = DemoDataV4.math.date(on: DemoDataV4.day(10, 1), minutes: 8 * 60)
    enum Slip: CaseIterable { case time, title, following, rule, deleteAll, deleteFollowing }

    /// The series with one day moved, one renamed and one taken out.
    func google() async throws -> (GoogleStore, SeriesServer, FakeHTTPClient) {
        let server = SeriesServer(first: first), http = FakeHTTPClient { server.handle($0) }
        let s = GoogleStore(email: "me@example.com", api: GoogleCalendarAPI(http: http, token: { "t" }), zone: SeriesServer.zone)
        s.deliver = GoogleStore.taskDeliver
        await round(s)
        var moved = all(s)[2]; moved.start += 86400; moved.end += 86400
        try s.update(moved, span: .this)
        var renamed = all(s)[4]; renamed.title = "Yoga outside"
        try s.update(renamed, span: .this)
        try s.delete(all(s)[3], span: .this, notify: false)
        await round(s)
        return (s, server, http)
    }
    func round(_ s: GoogleStore) async { await s.idle(); s.sync(); await s.idle() }
    func all(_ s: CalendarStore) -> [CalendarEvent] { s.events(in: DateInterval(start: first - 40 * 86400, duration: 140 * 86400)).filter { $0.title.contains("oga") } }
    func seen(_ s: CalendarStore) -> [String] { all(s).map { "\($0.id) \($0.title) \($0.start) \($0.location)" } }

    func slip(_ k: Slip, _ s: CalendarStore, on e: CalendarEvent) throws {
        var e = e
        switch k {
        case .time: e.start += 7200; e.end += 7200; _ = try s.update(e, span: .all)
        case .title: e.title = "Hot yoga"; e.location = ""; _ = try s.update(e, span: .all)
        case .following: e.start += 7200; e.end += 7200; _ = try s.update(e, span: .future)
        case .rule: e.recurrence = Recurrence(frequency: .daily); _ = try s.update(e, span: .all)
        case .deleteAll: try s.delete(e, span: .all, notify: false)
        case .deleteFollowing: try s.delete(e, span: .future, notify: false)
        }
    }

    /// `atOnce`: before Google has answered the change.
    @Test(arguments: Slip.allCases, [false, true]) func googleHasTheSeriesAsItWas(kind: Slip, atOnce: Bool) async throws {
        let (s, server, http) = try await google()
        let before = seen(s), main = server.main
        #expect(before.count == 5)
        let e = all(s)[1]
        try slip(kind, s, on: e)
        let change = try #require(s.seriesChange)
        if !atOnce { await round(s); #expect(seen(s) != before) }
        let sent = http.sent.count
        #expect(s.undoSeries(change))
        #expect(seen(s) == before, "at once on screen")
        await round(s)
        #expect(seen(s) == before)
        #expect(server.main?.recurrence == main?.recurrence && server.main?.start == main?.start && server.main?.summary == "Yoga" && server.main?.location == "Hall")
        #expect(server.count == 1, "no second series")
        #expect(http.sent.dropFirst(sent).filter { $0.method != "GET" && $0.path.contains("/events/") }.allSatisfy { $0.query["sendUpdates"] == "none" } || atOnce)
    }

    @Test(arguments: [false, true]) func twoChangesAreUndoneOneAfterTheOther(atOnce: Bool) async throws {
        let (s, _, _) = try await google()
        let before = seen(s), e = all(s)[1]
        try slip(.title, s, on: e); let title = try #require(s.seriesChange)
        if !atOnce { await round(s) }
        try slip(.time, s, on: all(s)[1]); let time = try #require(s.seriesChange)
        if !atOnce { await round(s) }
        #expect(s.undoSeries(time))
        if !atOnce { await round(s); #expect(all(s)[1].title == "Hot yoga" && all(s)[1].start == e.start) }
        #expect(s.undoSeries(title))
        await round(s)
        #expect(seen(s) == before)
        #expect(!s.undoSeries(title), "only once")
    }

    /// A change Google refused is not undone, and nothing older in its place.
    @Test func aRefusedChangeHasNothingToUndo() async throws {
        let (s, server, _) = try await google()
        try slip(.title, s, on: all(s)[1]); await round(s)
        let hot = seen(s)
        server.refuses = { $0.method == "PATCH" }
        try slip(.time, s, on: all(s)[1]); let refused = try #require(s.seriesChange)
        await round(s)
        server.refuses = { _ in false }
        #expect(s.undoSeries(refused)); await round(s)
        #expect(seen(s) == hot)
    }

    /// Google did not tell how it was, or stops in the middle: said so, and no day is lost.
    @Test func anUndoThatFailsLosesNothing() async throws {
        let (s, server, _) = try await google()
        var said: String?
        s.onError = { said = $0 }
        server.refuses = { $0.method == "GET" && $0.path.hasSuffix("/events/yoga") }
        try slip(.title, s, on: all(s)[1]); var change = try #require(s.seriesChange); await round(s)
        let changed = seen(s)
        #expect(s.undoSeries(change)); await round(s)
        #expect(said?.contains("did not come back") == true && seen(s) == changed)
        server.refuses = { _ in false }; said = nil
        try slip(.following, s, on: all(s)[1]); change = try #require(s.seriesChange); await round(s)
        let days = all(s).count
        server.refuses = { $0.method == "PATCH" }
        #expect(s.undoSeries(change)); await round(s)
        #expect(said != nil && all(s).count == days)
    }

    /// Who answered since keeps the answer; a guest, a reminder and a Meet link that came with the change go.
    @Test func repliesSinceTheChangeStay() async throws {
        let (s, server, _) = try await google()
        let me = GAttendee(email: "me@example.com", organizer: true, isSelf: true, responseStatus: "accepted"), lea = GAttendee(email: "lea.brandt@example.org", responseStatus: "needsAction")
        server.edit { $0.attendees = [me, lea]; $0.organizer = GPerson(email: "me@example.com", isSelf: true); $0.reminders = GReminders(useDefault: true) }
        try slip(.title, s, on: all(s)[1]); let change = try #require(s.seriesChange); await round(s)
        server.edit { m in
            m.attendees = [me, GAttendee(email: lea.email, responseStatus: "accepted"), GAttendee(email: "theo.park@example.com")]
            m.reminders = GReminders(useDefault: false, overrides: [GReminder(minutes: 5)])
            m.conferenceData = GConferenceData(entryPoints: [GEntryPoint(entryPointType: "video", uri: "https://meet.google.com/abc-defg-hij")])
        }
        #expect(s.undoSeries(change)); await round(s)
        let m = try #require(server.main)
        #expect(m.attendees?.map(\.email) == [me.email, lea.email] && m.attendees?.last?.responseStatus == "accepted")
        #expect(m.reminders == GReminders(useDefault: true, overrides: []) && m.conferenceData == nil && m.summary == "Yoga")
    }

    /// A day renamed after the change is not part of it.
    @Test func aDayChangedSinceStaysAsItIs() async throws {
        let (s, _, _) = try await google()
        try slip(.title, s, on: all(s)[1]); let change = try #require(s.seriesChange); await round(s)
        var day = all(s)[0]; day.title = "First yoga"
        try s.update(day, span: .this); await round(s)
        #expect(s.undoSeries(change)); await round(s)
        #expect(all(s).map(\.title) == ["First yoga", "Yoga", "Yoga", "Yoga outside", "Yoga"])
    }

    /// Google took the change, but its answer was lost.
    @Test(arguments: [Slip.time, .following, .deleteAll]) func aLostAnswerCanBeUndoneToo(kind: Slip) async throws {
        let (s, server, _) = try await google()
        let before = seen(s)
        server.loses = { $0.method == (kind == .deleteAll ? "DELETE" : "PATCH") && $0.path.hasSuffix("/events/yoga") }
        try slip(kind, s, on: all(s)[1]); let change = try #require(s.seriesChange); await s.idle()
        server.loses = { _ in false }
        #expect(s.undoSeries(change)); await round(s)
        #expect(seen(s) == before && server.count == 1)
    }

    /// Somebody else's series: only what is mine is sent back.
    @Test func othersSeriesGetNoSharedField() {
        var old = GEvent(summary: "Yoga", organizer: GPerson(email: "lea.brandt@example.org"), colorId: "3"), now = old
        now.summary = "New name"; now.colorId = nil
        #expect(GoogleMapping.back(to: old, from: now) == GEvent(colorId: "3"))
        old.organizer?.isSelf = true
        #expect(GoogleMapping.back(to: old, from: now)?.summary == "Yoga")
    }

    // MARK: The demo, and what the app says

    @Test(arguments: Slip.allCases) func theDemoHasTheSeriesAsItWas(kind: Slip) throws {
        let store = DemoStore()
        _ = try store.create(CalendarEvent(calendarID: DemoDataV4.personal, title: "Yoga", start: first, end: first + 3600, recurrence: Recurrence(frequency: .weekly)), notify: false)
        var moved = all(store)[2]; moved.start += 86400; moved.end += 86400
        _ = try store.update(moved, span: .this)
        let before = seen(store), e = all(store)[1]
        try slip(kind, store, on: e)
        let change = try #require(store.seriesChange)
        #expect(seen(store) != before && store.undoSeries(change))
        #expect(seen(store) == before)
    }

    @Test func theToastOffersUndoOnlyWhereItIsSure() throws {
        func model(_ store: CalendarStore) throws -> (AppModel, CalendarEvent) {
            let m = AppModel(store: store, options: LaunchOptions.parse(["Horion", "--demo", "--freeze-clock"]), persist: false)
            m.storeChanged()
            let e = try #require(all(store).dropFirst().first)
            m.go(to: e.start); m.select(eventID: e.id); m.setSelectedStart(10 * 60)
            m.chooseEdit(e.id, .all)
            return (m, e)
        }
        let demo = DemoStore()
        _ = try demo.create(CalendarEvent(calendarID: DemoDataV4.personal, title: "Yoga", start: first, end: first + 3600, recurrence: Recurrence(frequency: .weekly)), notify: false)
        let before = seen(demo), (m, _) = try model(demo)
        #expect(m.toast?.text == "All events changed" && m.toast?.undo == true)
        m.undo()
        #expect(seen(demo) == before)
        // a store that cannot promise it
        let other = RenamingStore()
        for i in 0..<3 { other.add(CalendarEvent(id: "", seriesID: "y", calendarID: DemoDataV4.personal, title: "Yoga", start: first + Double(i) * 604800, end: first + Double(i) * 604800 + 3600, recurrence: Recurrence(frequency: .weekly))) }
        let (n, _) = try model(other)
        #expect(n.toast?.text == "All events changed. This cannot be undone." && n.toast?.undo == false)
        n.undo()
        #expect(n.toast?.text == "Nothing to undo")
    }

    // MARK: This Mac's calendars. Nothing is saved, and no calendar is read.

    @Test func onlyASeriesWithoutItsOwnDaysIsSure() {
        let math = DemoDataV4.math, rule = Recurrence(frequency: .weekly), end = math.addDays(first, 400)
        let days = (0..<58).map { (start: math.addDays(first, $0 * 7), detached: false) }
        func sure(_ r: Recurrence?, _ d: [(start: Date, detached: Bool)]) -> Bool { EventKitStore.isRegular(r, first: first, days: d, end: end, math: math) }
        #expect(sure(rule, days), "also over the change of the clocks")
        #expect(!sure(rule, Array(days.dropLast())), "a day was taken out")
        #expect(!sure(rule, days.dropLast() + [(days.last!.start, true)]), "a day was changed alone")
        var other = rule; other.original = ["RRULE:FREQ=WEEKLY;COUNT=3"]
        #expect(!sure(other, days) && !sure(nil, days))
        // the longest list there is: every day for three years and one ahead
        let far = math.addDays(first, 1460), daily = (0..<1460).map { (start: math.addDays(first, $0), detached: false) }
        #expect(EventKitStore.isRegular(Recurrence(frequency: .daily), first: first, days: daily, end: far, math: math))
    }

    @Test func aSeriesOfThisMacGetsItsValuesBack() {
        let math = DemoDataV4.math, ek = EKEvent(eventStore: EKEventStore())
        ek.title = "Yoga"; ek.location = "Hall"; ek.startDate = first; ek.endDate = first + 3600
        ek.recurrenceRules = [EventKitStore.rule(Recurrence(frequency: .weekly))]
        let was = EventKitStore.makeEvent(ek, math: math), before = EventKitSeries(ek)
        var e = was; e.title = "Hot yoga"; e.location = ""; e.start += 7200; e.end += 7200; e.recurrence = Recurrence(frequency: .daily)
        EventKitStore.apply(e, to: ek, was: was)
        #expect(ek.title == "Hot yoga" && ek.startDate == first + 7200)
        before.putBackWords(onto: ek)
        #expect(ek.title == "Yoga" && ek.location == "Hall" && ek.startDate == first + 7200 && ek.recurrenceRules?.first?.frequency == .daily, "only the words")
        #expect(!EventKitStore.onlyWords(e, was: was), "so another time or rule has no undo")
        var words = was; words.title = "Hot yoga"; words.location = ""; words.reminders = [5]
        #expect(EventKitStore.onlyWords(words, was: was))
        words.timeZoneID = "Asia/Tokyo"
        #expect(!EventKitStore.onlyWords(words, was: was))
    }

    /// An undo during the check keeps the series: the delete never begins. At quit the check is left out, but not the delete.
    @Test func anUndoStopsADeleteThatWaits() {
        let stops = DeleteStops(), a = UUID(), b = UUID()
        stops.undo(a)
        #expect(stops.isUndone(a) && stops.skipsCheck(a) && !stops.isUndone(b) && !stops.skipsCheck(b))
        stops.quit()
        #expect(stops.skipsCheck(b) && !stops.isUndone(b))
    }

    /// Known without a list of its days.
    @Test func anOldSeriesIsNotOfferedAtAll() {
        let ek = EKEvent(eventStore: EKEventStore())
        ek.startDate = Date() - 86400; ek.endDate = ek.startDate + 3600
        #expect(!EventKitStore.canBeRegular(ek), "no rule")
        ek.recurrenceRules = [EventKitStore.rule(Recurrence(frequency: .weekly))]
        #expect(EventKitStore.canBeRegular(ek))
        ek.startDate = Date() - 4 * 365 * 86400; ek.endDate = ek.startDate + 3600
        #expect(!EventKitStore.canBeRegular(ek))
    }

    /// This Mac's calendars find out off the main thread, when the days are already gone from the grid, that a series cannot come back.
    @Test func anUndoThatIsNotSureIsTakenBack() throws {
        let demo = DemoStore()
        _ = try demo.create(CalendarEvent(calendarID: DemoDataV4.personal, title: "Yoga", start: first, end: first + 3600, recurrence: Recurrence(frequency: .weekly)), notify: false)
        let m = AppModel(store: demo, options: LaunchOptions.parse(["Horion", "--demo", "--freeze-clock"]), persist: false)
        m.storeChanged()
        #expect(m.delete(try #require(all(demo).first), span: .all))
        let change = try #require(demo.seriesChange)
        let other = CalendarEvent(calendarID: DemoDataV4.personal, title: "Made while the store looked", start: first, end: first + 3600)
        m.edits.undoStack.push(.created(other))
        #expect(m.toast?.undo == true)
        m.cannotUndo(change)
        #expect(m.toast?.text == "Deleted \u{201C}Yoga\u{201D}. This cannot be undone." && m.toast?.undo == false)
        #expect(m.edits.undoStack.changes.count == 1, "\u{2318}Z does not try it, and the change after it stays")
        m.toast = nil; m.cannotUndo(change)
        #expect(m.toast == nil, "Undo was faster: the store says that it did not work")
    }
}

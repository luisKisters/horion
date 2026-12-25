import Testing
import Foundation
import HorionKit
@testable import Horion

/// HORION-73: which calendars show, and the way in for a new user. Fake servers and a fake browser only.
@MainActor
@Suite("Calendars that show")
struct CalendarsShownTests {
    let week = DateInterval(start: DemoDataV4.weekStart, duration: 7 * 86400)

    /// An account on its own small server: `calendars` in the list, one event "<name> event" in each.
    func account(_ mail: String, _ calendars: @escaping @Sendable () -> [GCalendarListEntry]) async -> GoogleStore {
        let http = FakeHTTPClient { r in
            if r.path.hasSuffix("/calendarList") { return ((try? JSONEncoder().encode(GCalendarList(items: Self.named(calendars())))) ?? Data(), 200) }
            guard let cal = calendars().first(where: { r.path.contains("/calendars/\($0.id)/") }) else { return (Data(), 404) }
            let start = DemoDataV4.now, f = { RFC3339.string($0, zone: DemoDataV4.math.timeZone) }
            let e = GEvent(id: "e1", status: "confirmed", summary: "\(cal.id) event", start: GDateTime(dateTime: f(start)), end: GDateTime(dateTime: f(start.addingTimeInterval(3600))))
            return ((try? JSONEncoder().encode(GEventsPage(items: r.query["syncToken"] == nil ? [e] : [], nextSyncToken: "t"))) ?? Data(), 200)
        }
        let s = GoogleStore(email: mail, api: GoogleCalendarAPI(http: http, token: { "t" }), zone: DemoDataV4.math.timeZone)
        s.deliver = GoogleStore.taskDeliver
        s.sync(); await s.idle()
        return s
    }

    /// The permission given or taken away in System Settings, with a fake one. Coming to the front without a change reads nothing.
    @Test func aPermissionChangedInSystemSettingsIsNoticed() async {
        for google in [false, true] {
            let mac = DemoStore(authorization: .denied)
            let c = CompositeStore(base: mac)
            if google { c.add(await account("a@x.example") { [GCalendarListEntry(id: "main", accessRole: "owner", primary: true)] }) }
            let m = AppModel(store: c, options: LaunchOptions.parse(["Horion", "--fixture", "v4", "--freeze-clock"]), persist: false)
            m.settings.macCalendars = true; c.showsBase = true; m.storeChanged()
            #expect(m.macCalendarsBlocked && (google || m.authState == .denied))
            m.rereadCalendarAccess()
            #expect(mac.refreshCount == 0)
            let version = m.storeVersion
            mac.authorization = .authorized
            m.storeChanged()        // a Google sync in between must not hide the change
            m.rereadCalendarAccess()
            #expect(!m.macCalendarsBlocked && m.authState == .authorized && mac.refreshCount == 1 && m.storeVersion > version)
            m.rereadCalendarAccess()
            #expect(mac.refreshCount == 1)
            mac.authorization = .denied
            m.rereadCalendarAccess()
            #expect(m.macCalendarsBlocked && mac.refreshCount == 2 && (google || m.authState == .denied))
        }
    }

    /// Google leaves `selected` out for a calendar the user unticked: it starts hidden here too. The main calendar always shows.
    @Test func aCalendarUntickedAtGoogleStartsHidden() async {
        let s = await account("a@x.example") { [GCalendarListEntry(id: "main", accessRole: "owner", primary: true), GCalendarListEntry(id: "on", accessRole: "owner", selected: true),
                                                GCalendarListEntry(id: "off", accessRole: "owner")] }
        #expect(s.accounts[0].calendars.map(\.isVisibleByDefault) == [true, true, false])
    }

    /// One calendar shared between two connected accounts: shown once, where it can be changed.
    @Test func aCalendarOfTwoAccountsShowsOnce() async {
        let a = await account("a@x.example") { [GCalendarListEntry(id: "a", accessRole: "owner", primary: true), GCalendarListEntry(id: "shared", accessRole: "reader", selected: true)] }
        let b = await account("b@x.example") { [GCalendarListEntry(id: "b", accessRole: "owner", primary: true), GCalendarListEntry(id: "shared", accessRole: "writer")] }
        let c = CompositeStore(base: DemoStore(), google: [a, b])
        c.showsBase = false
        #expect(c.events(in: week).map(\.title).sorted() == ["a event", "b event", "shared event"])
        #expect(c.searchCorpus(around: DemoDataV4.now).count == 3)
        let shared = c.allCalendars.filter { $0.title == "shared" }
        #expect(shared.count == 1 && shared[0].accountID == b.accountID && shared[0].isWritable)
        // hidden by hand in one account before (to not see it twice): it still shows; a hide now hides it for good
        let m = AppModel(store: c, options: LaunchOptions.parse(["Horion", "--fixture", "v4", "--freeze-clock"]), persist: false)
        m.settings.calendarShown[shared[0].id] = false
        m.storeChanged()
        #expect(!m.hiddenCalendars.contains(shared[0].id))
        m.toggleCalendar(shared[0].id)
        #expect(m.hiddenCalendars == [shared[0].id])
        c.showsBase = false
        c.remove(email: "b@x.example")
        #expect(c.allCalendars.map(\.title) == ["a", "shared"])
    }

    @Test func aCalendarAddedOrRemovedAtGoogleFollows() async {
        let list = Held([GCalendarListEntry(id: "main", accessRole: "owner", primary: true), GCalendarListEntry(id: "old", accessRole: "owner", selected: true)])
        let s = await account("a@x.example") { list.value }
        #expect(s.events(in: week).count == 2)
        list.value = [list.value[0], GCalendarListEntry(id: "new", accessRole: "owner", selected: true)]
        s.sync(); await s.idle()
        #expect(s.accounts[0].calendars.map(\.title) == ["main", "new"] && s.events(in: week).map(\.title).sorted() == ["main event", "new event"])
        // unticked at Google while Horion runs
        list.value[1].selected = nil
        s.sync(); await s.idle()
        #expect(s.accounts[0].calendars.map(\.isVisibleByDefault) == [true, false])
    }

    /// No network, then a refused sign-in: the last events stay, and the reason is a sentence.
    @Test func eventsStayWithoutNetworkAndAfterASignOut() async {
        let error = Held<Error?>(nil)
        let server = DemoGoogleServer()
        let s = GoogleStore(email: DemoGoogleServer.email, api: GoogleCalendarAPI(http: server.client, token: { if let e = error.value { throw e }; return "t" }), zone: DemoDataV4.math.timeZone)
        s.deliver = GoogleStore.taskDeliver
        s.sync(); await s.idle()
        let n = s.events(in: week).count
        error.value = URLError(.notConnectedToInternet)
        s.sync(); await s.idle()
        #expect(n > 0 && s.events(in: week).count == n && !s.needsReconnect && s.lastError == "No connection to Google. You see the events of the last sync.")
        error.value = GoogleCalendarAPI.APIError.needsReconnect
        s.sync(); await s.idle()
        #expect(s.events(in: week).count == n && s.needsReconnect)
        error.value = nil
        s.sync(); await s.idle()
        #expect(!s.needsReconnect && s.lastError == nil)
    }

    /// A main calendar that is also shared to the account connected before it stays the default calendar of its own account.
    @Test func aSharedMainCalendarStaysWithItsAccount() async {
        let b = await account("b@x.example") { [GCalendarListEntry(id: "a", accessRole: "writer", selected: true)] }
        let a = await account("a@x.example") { [GCalendarListEntry(id: "a", accessRole: "owner", primary: true)] }
        let c = CompositeStore(base: DemoStore(), google: [b, a])
        c.showsBase = false
        #expect(c.allCalendars.map(\.id) == ["google:a@x.example/a"] && c.defaultCalendarID == "google:a@x.example/a")
    }

    /// Each calendar is called like its id.
    nonisolated static func named(_ l: [GCalendarListEntry]) -> [GCalendarListEntry] { l.map { c in var c = c; c.summary = c.id; return c } }

    // MARK: Missing or odd calendars

    /// A server whose requests can wait or fail.
    struct Server: HTTPClient {
        let answer: @Sendable (FakeHTTPClient.Sent) async throws -> (Data, Int)
        func send(_ r: URLRequest) async throws -> (Data, Int) { try await answer(.init(method: r.httpMethod ?? "GET", url: r.url!, body: r.httpBody)) }
    }

    /// A store on a small server that was never synced. `before`: called before each answer with the calendar's id ("": the list).
    func fresh(_ mail: String, _ calendars: [GCalendarListEntry], cache: URL? = nil, before: @escaping @Sendable (String) async throws -> Void = { _ in }) -> GoogleStore {
        let http = Server { r in
            let cal = calendars.first { r.path.contains("/calendars/\($0.id)/") }?.id ?? ""
            try await before(cal)
            if cal.isEmpty { return ((try? JSONEncoder().encode(GCalendarList(items: Self.named(calendars)))) ?? Data(), 200) }
            let f = { RFC3339.string($0, zone: DemoDataV4.math.timeZone) }
            let e = GEvent(id: "e-\(cal)", status: "confirmed", summary: "\(cal) event", start: GDateTime(dateTime: f(DemoDataV4.now)), end: GDateTime(dateTime: f(DemoDataV4.now.addingTimeInterval(3600))))
            return ((try? JSONEncoder().encode(GEventsPage(items: r.query["syncToken"] == nil ? [e] : [], nextSyncToken: "t"))) ?? Data(), 200)
        }
        let s = GoogleStore(email: mail, api: GoogleCalendarAPI(http: http, token: { "t" }), zone: DemoDataV4.math.timeZone, cacheURL: cache)
        s.deliver = GoogleStore.taskDeliver
        return s
    }
    /// The other calendars answer only once the main one is on screen.
    func mainFirst(_ s: GoogleStore, _ shown: Held<Bool>) { s.onChange = { [unowned s] in if s.events(in: self.week).contains(where: { $0.title == "main event" }) { shown.value = true } } }
    static func wait(_ shown: Held<Bool>) async { for _ in 0..<5000 where !shown.value { try? await Task.sleep(nanoseconds: 1_000_000) } }
    static let three = [GCalendarListEntry(id: "other", accessRole: "owner"), GCalendarListEntry(id: "main", accessRole: "owner", primary: true), GCalendarListEntry(id: "on", accessRole: "reader", selected: true)]

    /// A large account fills in calendar by calendar, the main one first, instead of staying empty until all is read.
    @Test func theFirstSyncShowsEachCalendarAsItArrives() async {
        let shown = Held(false)
        let s = fresh("a@x.example", Self.three) { if $0 == "on" || $0 == "other" { await Self.wait(shown) } }
        var seen: [[String]] = []
        s.onChange = { [unowned s] in
            seen.append(s.events(in: self.week).map(\.title).sorted())
            if seen.last == ["main event"] { shown.value = true }
        }
        s.sync(); await s.idle()
        #expect(seen.first == [] && seen.contains(["main event"]) && seen.last == ["main event", "on event", "other event"])
        #expect(s.accounts[0].calendars.map(\.title) == ["other", "main", "on"], "the list keeps Google's order")
    }

    /// Stopped after the main calendar: its events stay, also over a new start of Horion.
    @Test func aStoppedFirstSyncKeepsWhatItHad() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("horion-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let shown = Held(false)
        let s = fresh("a@x.example", Self.three, cache: file) { if $0 == "on" || $0 == "other" { await Self.wait(shown); throw GoogleCalendarAPI.APIError.needsReconnect } }
        mainFirst(s, shown)
        s.sync(); await s.idle()
        #expect(s.needsReconnect && s.events(in: week).map(\.title) == ["main event"])
        #expect(fresh("a@x.example", [], cache: file).events(in: week).map(\.title) == ["main event"])
    }

    /// The network goes away in the middle: said as that, not as "2 calendars did not sync".
    @Test func aRoundThatLosesTheNetworkSaysSo() async {
        let s = fresh("a@x.example", Self.three) { if $0 == "on" || $0 == "other" { throw URLError(.networkConnectionLost) } }
        s.sync(); await s.idle()
        #expect(s.lastError?.hasPrefix("No connection to Google") == true)
    }

    /// macOS has the same account: its events show until Google's are here (first sync, offline), then only Google's.
    @Test func macOSShowsTheAccountUntilGoogleHasIt() async {
        let base = DemoStore()
        let offline = Held(true)
        let g = fresh(DemoGoogleServer.email, Self.three) { _ in if offline.value { throw URLError(.notConnectedToInternet) } }
        let c = CompositeStore(base: base, google: [g])
        let before = base.events(in: week).count
        g.sync(); await g.idle()
        #expect(c.events(in: week).count == before && c.hiddenBaseAccounts.isEmpty)
        offline.value = false
        g.sync(); await g.idle()
        #expect(c.hiddenBaseAccounts.map(\.name) == [DemoGoogleServer.email])
    }

    /// Google refuses one calendar for good: macOS's copy of the account still goes, else all calendars would be listed twice.
    @Test func aRefusedCalendarDoesNotKeepTheMacCopy() async {
        let g = fresh(DemoGoogleServer.email, Self.three) { if $0 == "on" { throw GoogleCalendarAPI.APIError.status(404, "") } }
        let c = CompositeStore(base: DemoStore(), google: [g])
        g.sync(); await g.idle()
        #expect(g.lastError == "1 calendar did not sync" && c.hiddenBaseAccounts.map(\.name) == [DemoGoogleServer.email])
    }

    /// The account that would show a shared calendar has not read it yet: the other account's copy stays.
    @Test func aSharedCalendarStaysWhileTheSecondAccountSyncs() async {
        let a = fresh("a@x.example", [GCalendarListEntry(id: "shared", accessRole: "reader", selected: true)])
        a.sync(); await a.idle()
        let slow = Held(true)
        let b = fresh("b@x.example", [GCalendarListEntry(id: "shared", accessRole: "owner", primary: true)]) { if $0 == "shared", slow.value { throw URLError(.timedOut) } }
        let c = CompositeStore(base: DemoStore(), google: [a, b])
        c.showsBase = false
        b.sync(); await b.idle()
        #expect(c.events(in: week).map(\.title) == ["shared event"] && c.allCalendars.map(\.accountID) == [a.accountID])
        slow.value = false
        b.sync(); await b.idle()
        #expect(c.events(in: week).map(\.title) == ["shared event"] && c.allCalendars.map(\.accountID) == [b.accountID])
    }

    /// Google keeps an account's window of days from its first sync. A round after 90 days reads all again and keeps the old until then.
    @Test func anOldFullSyncIsDoneAgain() async throws {
        let s = fresh("a@x.example", Self.three)
        func round(_ start: [String: GoogleCalendarSync]) async throws -> [String: GoogleCalendarSync] {
            try await GoogleStore.fetch(s.api, since: start, window: week, part: { _, _ in }).syncs
        }
        let first = try await round([:])
        let kept = first.mapValues { v in var v = v; v.fullAt = Date().addingTimeInterval(-89 * 86400); return v }
        #expect(try await round(kept)["main"]?.fullAt == kept["main"]?.fullAt)
        let old = first.mapValues { v in var v = v; v.fullAt = Date().addingTimeInterval(-91 * 86400); return v }
        let again = try await round(old)["main"]
        #expect(again?.fullAt.map { -$0.timeIntervalSinceNow < 60 } == true && again?.items.count == 1)
    }

    /// A colleague's private event has no title in a calendar I only read: "Busy". My own untitled one stays untitled.
    @Test func aPrivateEventOfSomeoneElseIsBusy() async {
        for (role, title) in [("reader", "Busy"), ("owner", "")] {
            let e = GEvent(id: "p", status: "confirmed", start: GDateTime(date: "2026-10-01"), end: GDateTime(date: "2026-10-02"), visibility: "private")
            let http = FakeHTTPClient { r in
                r.path.hasSuffix("/calendarList") ? ((try? JSONEncoder().encode(GCalendarList(items: [GCalendarListEntry(id: "c", accessRole: role, selected: true)]))) ?? Data(), 200)
                    : ((try? JSONEncoder().encode(GEventsPage(items: [e], nextSyncToken: "t"))) ?? Data(), 200)
            }
            let s = GoogleStore(email: "a@x.example", api: GoogleCalendarAPI(http: http, token: { "t" }), zone: DemoDataV4.math.timeZone)
            s.deliver = GoogleStore.taskDeliver
            s.sync(); await s.idle()
            #expect(s.events(in: week).map(\.title) == [title])
        }
    }

    /// Off: nothing of this Mac shows, and a new event goes to Google.
    @Test func theMacsCalendarsCanBeOff() async {
        let c = CompositeStore(base: DemoStore(), google: [await account("a@x.example") { [GCalendarListEntry(id: "a", accessRole: "owner", primary: true)] }])
        #expect(c.accounts.count == 4)
        c.showsBase = false
        #expect(c.accounts.map(\.name) == ["a@x.example"] && c.events(in: week).count == 1 && c.defaultCalendarID == "google:a@x.example/a")
    }

    /// A new event never goes to a hidden calendar while there is a visible one: it would vanish when saved.
    @Test func aNewEventGoesToACalendarThatShows() async {
        let c = CompositeStore(base: DemoStore(), google: [await account("a@x.example") { [GCalendarListEntry(id: "a", accessRole: "owner", primary: true)] }])
        let mac = c.defaultCalendarID!
        c.hiddenCalendarIDs = [mac]
        #expect(c.defaultCalendarID == "google:a@x.example/a")
    }
}

final class Held<T>: @unchecked Sendable {
    private let lock = NSLock(); private var v: T
    init(_ v: T) { self.v = v }
    var value: T { get { lock.withLock { v } } set { lock.withLock { v = newValue } } }
}

extension GoogleSignInTests {
    /// A new user: nothing connected, macOS has not been asked.
    func newUser(cancel: Bool = false) -> AppModel {
        let (g, _) = GoogleAccountFixTests.accounts(http: GoogleAccountFixTests.server(), cancel: cancel)
        let o = LaunchOptions.parse(["Horion", "--onboarding", "--freeze-clock"])
        return AppModel(store: CompositeStore(base: DemoStore(authorization: .notDetermined)), options: o, persist: false,
                        services: Services(contacts: FakeContacts([:], access: .notDetermined), google: g))
    }
    func settle(_ m: AppModel) async throws { try await waitOnMainLoop("the sign-in ended") { !m.services.google.connecting } }
    static let enter = KeyInput(characters: "\r", keyCode: ShortcutResolver.keyReturn), esc = KeyInput(characters: "", keyCode: ShortcutResolver.keyEscape)

    @Test func signInThenReadyThenTheCalendar() async throws {
        let m = newUser()
        #expect(m.onboarding == .signIn && !m.usesMacCalendars)
        // no key reaches the calendar underneath
        #expect(KeyRouter().handle(KeyInput(characters: "c", keyCode: 8), typing: false, window: nil, model: m) && m.draft == nil)
        _ = KeyRouter().handle(Self.enter, typing: false, window: nil, model: m)
        try await settle(m)
        #expect(m.onboarding == .ready && m.services.google.accounts.map(\.email) == [GoogleAccountFixTests.mail])
        _ = KeyRouter().handle(Self.enter, typing: false, window: nil, model: m)
        #expect(m.onboarding == nil)
        m.disconnectGoogle(GoogleAccountFixTests.mail)
        #expect(m.onboarding == .signIn, "without an account there is nothing to show")
    }

    @Test func cancelReturnsToTheCard() async throws {
        let m = newUser(cancel: true)
        m.onboardingSignIn(); try await settle(m)
        #expect(m.onboarding == .signIn && m.services.google.connectProblem == nil)
        // the tab was closed: only Horion's own Cancel can end it
        m.services.google.openURL = { _ in true }
        m.onboardingSignIn()
        await Task.yield()
        #expect(m.services.google.connecting)
        _ = m.onboardingKey(Self.esc); try await settle(m)
        #expect(!m.services.google.connecting && m.onboarding == .signIn && m.services.google.connectProblem == nil)
    }

    @Test func aProblemSaysWhatToDoUntilTheNextTry() async throws {
        let m = newUser()
        let works = m.services.google.openURL
        m.services.google.openURL = { _ in false }
        m.onboardingSignIn(); try await settle(m)
        #expect(m.services.google.connectProblem?.contains("then try again") == true && m.onboarding == .signIn)
        m.services.google.openURL = works
        m.onboardingSignIn(); try await settle(m)
        #expect(m.services.google.connectProblem == nil && m.onboarding == .ready)
    }

    @Test func aFoundAccountIsFilledIn() async throws {
        let m = newUser()
        var hint: String?
        m.services.google.openURL = { hint = FakeHTTPClient.Sent(method: "GET", url: $0, body: nil).query["login_hint"]; return false }
        m.services.onboarding.found = ["kim@gmail.com", "sam@example.com"]
        _ = m.onboardingKey(KeyInput(characters: "", keyCode: ShortcutResolver.keyUp))
        _ = m.onboardingKey(Self.enter); try await settle(m)
        #expect(hint == "sam@example.com")
    }

    /// Who sees the calendars of this Mac today keeps them and is not asked to sign in.
    @Test func peopleWhoUseThisMacsCalendarsKeepThem() {
        let o = LaunchOptions.parse(["Horion", "--onboarding", "--freeze-clock"])
        let m = AppModel(store: CompositeStore(base: DemoStore()), options: o, persist: false)
        #expect(m.usesMacCalendars && m.onboarding == nil && !m.store.accounts.isEmpty)
    }

    /// Yes on an invitation in the column answers it, and it leaves the column at once.
    @Test func anInvitationIsAnsweredFromTheColumn() throws {
        let m = makeModelV4()
        m.setNow(DemoDataV4.weekStart.addingTimeInterval(34 * 3600))
        let e = try #require(m.openInvitations.first)
        m.answerInvitation(e, .confirmed)
        #expect(m.event(id: e.id)?.status == .confirmed && !m.openInvitations.contains { $0.id == e.id })
        // four weeks ahead, outside the loaded period; and one moved date of a series I accepted
        func invite(_ id: String, days: Int, _ s: ResponseStatus, series: String? = nil) -> CalendarEvent {
            var x = e; x.id = id; x.seriesID = series; x.recurrence = nil; x.status = s
            x.start = m.math.addDays(e.start, days); x.end = m.math.addDays(e.end, days)
            return x
        }
        for x in [invite("far", days: 28, .needsAction), invite("w1", days: 7, .confirmed, series: "w"), invite("w2", days: 14, .needsAction, series: "w")] { try m.store.create(x, notify: false) }
        for id in ["far", "w2"] { m.answerInvitation(try #require(m.openInvitations.first { $0.id == id }), .declined) }
        let all = m.store.searchCorpus(around: m.now)
        #expect(["far", "w1", "w2"].map { id in all.first { $0.id == id }?.status } == [.declined, .confirmed, .declined])
    }
}

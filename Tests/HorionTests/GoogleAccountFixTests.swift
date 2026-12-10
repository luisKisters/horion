import Testing
import Foundation
import HorionKit
@testable import Horion

/// HORION-43 and HORION-60: small Google fixes around sign-in, tokens and the Keychain. Fake servers and a fake browser only:
/// no network, no Keychain, no real account.
@MainActor
@Suite("Google account fixes", .serialized)
struct GoogleAccountFixTests {
    static let clientID = "1234-abc.apps.googleusercontent.com"
    static let mail = "sam@example.com"
    nonisolated static let allScopes = GoogleOAuth.scopes.joined(separator: " ")
    static var alive: [CompositeStore] = []

    /// A token server: sign-in answers with an id token for sam@example.com and `scope`; a refresh answers `refresh` (gated when
    /// a gate is given); revoke answers `revoke`. Everything else is 404.
    static func server(scope: String? = allScopes, refresh: (Data, Int) = (Data(#"{"access_token":"A2","expires_in":3600,"refresh_token":"R2"}"#.utf8), 200),
                       gate: Gate? = nil, revoke: (Data, Int) = (Data(), 200)) -> FakeHTTPClient {
        let payload = Data(#"{"email":"\#(mail)"}"#.utf8).base64EncodedString()
            .replacingOccurrences(of: "=", with: "").replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        let scopeField = scope.map { #","scope":"\#($0)""# } ?? ""
        // expires at once: the first request refreshes (a rotation test needs one)
        let signIn = #"{"access_token":"A1","expires_in":0,"refresh_token":"R1","id_token":"h.\#(payload).s"\#(scopeField)}"#
        return FakeHTTPClient { r in
            if r.url == GoogleOAuth.revokeEndpoint { return revoke }
            guard r.url == GoogleOAuth.tokenEndpoint else { return (Data(), 404) }
            if String(decoding: r.body ?? Data(), as: UTF8.self).contains("grant_type=refresh_token") { gate?.wait(); return refresh }
            return (Data(signIn.utf8), 200)
        }
    }

    /// Accounts on a composite store, with a fake browser that answers the sign-in page with `redirect` (a code, or a cancel).
    static func accounts(http: FakeHTTPClient, tokens: TokenStore = MemoryTokenStore(), cancel: Bool = false,
                         opened: @escaping (URL) -> Void = { _ in }) -> (GoogleAccounts, CompositeStore) {
        let g = GoogleAccounts(config: GoogleConfig(clientID: clientID), tokens: tokens, http: http)
        g.cacheURL = { _ in nil }
        g.openURL = { url in
            opened(url)
            let state = FakeHTTPClient.Sent(method: "GET", url: url, body: nil).query["state"] ?? ""
            let answer = cancel ? "error=access_denied&state=\(state)" : "code=C1&state=\(state)"
            Task { @MainActor in _ = GoogleAuth.handleRedirect(URL(string: "com.googleusercontent.apps.1234-abc:/oauth2redirect?\(answer)")!) }
            return true
        }
        let c = CompositeStore(base: DemoStore())
        alive.append(c)   // `GoogleAccounts` holds its store weakly
        g.attach(c, zone: DemoDataV4.math.timeZone, restore: true)
        return (g, c)
    }

    /// Runs the main run loop (store answers come back through it) until `done` or 2 s.
    static func pump(for seconds: Double = 2, until done: () -> Bool = { false }) {
        let until = Date().addingTimeInterval(seconds)
        while !done() && Date() < until { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
    }

    /// Starts a sign-in and waits until it ended (at most 2 s).
    static func signIn(_ g: GoogleAccounts, reconnect: Bool = false) async {
        if reconnect { g.reconnect(mail) } else { g.connect() }
        let until = Date().addingTimeInterval(2)
        while g.connecting && Date() < until { await Task.yield(); pump(for: 0.01) }
    }

    // MARK: G7

    /// The Keychain does not give a token back (for example after a new build). macOS prompts can not be made in a test, so a
    /// token store that fails stands in for the Keychain.
    final class UnreadableTokens: TokenStore {
        var list: [String]
        init(_ list: [String]) { self.list = list }
        func refreshToken(for email: String) -> String? { nil }
        func save(refreshToken: String, for email: String) -> Bool { list.append(email); return true }
        func remove(_ email: String) { list.removeAll { $0 == email } }
        func emails() -> [String] { list }
    }

    @Test func anUnreadableTokenKeepsTheAccountWithConnectAgainAndRemoveDeletesItsCache() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("horion-g7-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let cache = dir.appendingPathComponent("cache.json")
        try JSONEncoder().encode(GoogleStore.Cache(calendars: [GCalendarListEntry(id: "c1", summary: "Work", accessRole: "owner")], syncs: [:])).write(to: cache)
        let http = Self.server()
        let tokens = UnreadableTokens([Self.mail])
        let g = GoogleAccounts(config: GoogleConfig(clientID: Self.clientID), tokens: tokens, http: http)
        g.cacheURL = { _ in cache }
        var revokeFailed: [String] = [], listedAtDialog = true
        g.onRevokeFailed = { revokeFailed.append($0); listedAtDialog = !g.accounts.isEmpty }
        let composite = CompositeStore(base: DemoStore())   // `GoogleAccounts` holds it weakly
        g.attach(composite, zone: DemoDataV4.math.timeZone, restore: true)
        Self.pump { g.isIdle }
        let info = try #require(g.accounts.first)
        #expect(g.accounts.count == 1 && info.email == Self.mail && info.needsReconnect && info.tokenUnreadable)
        #expect(info.statusLine == "Horion could not open the saved sign-in. Connect it again to keep syncing.")
        // its calendars come from the cache; no request reached Google
        #expect(g.stores.first?.accounts.first?.calendars.count == 1 && http.sent.isEmpty)
        g.disconnect(Self.mail)
        #expect(g.accounts.isEmpty && tokens.list.isEmpty && !FileManager.default.fileExists(atPath: cache.path))
        // the token could not be read, so it could not be revoked: the user is told
        #expect(revokeFailed == [Self.mail] && !listedAtDialog)
    }

    // MARK: G9

    @Test func a401GetsANewAccessTokenOnce() async throws {
        let n = Counter()
        let http = FakeHTTPClient { r in
            if r.url == GoogleOAuth.tokenEndpoint { return (Data(#"{"access_token":"A2","expires_in":3600}"#.utf8), 200) }
            return n.next() == 0 ? (Data(), 401) : (Data(#"{"items":[]}"#.utf8), 200)
        }
        let p = GoogleTokenProvider(clientID: "c", refreshToken: "r", http: http, initial: .init(access_token: "A1", expires_in: 3600), retryDelay: 0)
        let api = GoogleCalendarAPI(http: http, token: { try await p.token() }, dropToken: { await p.dropAccess() })
        _ = try await api.calendarList()
        #expect(http.sent.map(\.url.host) == ["www.googleapis.com", "oauth2.googleapis.com", "www.googleapis.com"])
    }

    @Test func a401WhoseRefreshIsRefusedAsksToConnectAgain() async {
        let http = FakeHTTPClient { r in r.url == GoogleOAuth.tokenEndpoint ? (Data(#"{"error":"invalid_grant"}"#.utf8), 400) : (Data(), 401) }
        let p = GoogleTokenProvider(clientID: "c", refreshToken: "r", http: http, initial: .init(access_token: "A1", expires_in: 3600), retryDelay: 0)
        let api = GoogleCalendarAPI(http: http, token: { try await p.token() }, dropToken: { await p.dropAccess() })
        await #expect(throws: GoogleCalendarAPI.APIError.needsReconnect) { try await api.calendarList() }
    }

    // MARK: G11 (G10 and the other sign-in tests are in `extension GoogleSignInTests` below)

    @Test func missingScopesAreNamed() {
        #expect(GoogleOAuth.missingAccess(granted: Self.allScopes) == nil)
        #expect(GoogleOAuth.missingAccess(granted: nil) == nil)
        // Google names `email` as a URL: only the https scopes count
        let calendarOnly = "openid https://www.googleapis.com/auth/userinfo.email https://www.googleapis.com/auth/calendar.events https://www.googleapis.com/auth/calendar.calendarlist.readonly"
        let noContacts = GoogleOAuth.missingAccess(granted: calendarOnly)
        #expect(noContacts?.blocks == false && noContacts?.text == "Connected. Google did not allow access to your contacts, so some guests show only their address.")
        let none = GoogleOAuth.missingAccess(granted: "openid email")
        #expect(none?.blocks == true && none?.text == "Horion needs access to your events and your calendar list. Connect again and allow it.")
    }

    // MARK: G12

    @Test func revokeSaysWhetherGoogleTookIt() async {
        for (answer, ok) in [((Data(), 200), true), ((Data(#"{"error":"invalid_token"}"#.utf8), 400), true), ((Data(), 503), false)] {
            let p = GoogleTokenProvider(clientID: "c", refreshToken: "r", http: FakeHTTPClient { _ in answer }, retryDelay: 0)
            #expect(await p.revoke() == ok)
        }
    }

    // MARK: G15

    /// The audit feared a crash here (`alphanumerics` holds non-ASCII letters); on macOS 15 they are encoded anyway. A guard.
    @Test func aNonASCIICalendarIDIsEncoded() {
        let r = GoogleCalendarAPI.request("GET", ["calendars", "kalender-ü@example.com", "events"], query: [("q", "Café")], token: "t")
        #expect(r.url?.absoluteString.contains("/calendars/kalender-%C3%BC@example.com/events?q=Caf%C3%A9") == true)
        #expect(String(decoding: GoogleOAuth.form(["token": "ü"]), as: UTF8.self) == "token=%C3%BC")
    }

    // MARK: HORION-60

    @Test func aFailedRuleReadIsNoRefusedWrite() async throws {
        let server = DemoGoogleServer()
        let http = FakeHTTPClient { r in r.method == "GET" && r.path.hasSuffix("/events/wg") ? (Data(), 503) : server.handle(r) }
        let s = GoogleStore(email: DemoGoogleServer.email, api: GoogleCalendarAPI(http: http, token: { "t" }), zone: DemoDataV4.math.timeZone)
        s.deliver = GoogleStore.taskDeliver
        s.sync(); await s.idle()
        var errors = 0, refused = 0
        s.onError = { _ in errors += 1 }
        s.onRefused = { refused += 1 }
        s.loadRecurrence(try #require(s.searchCorpus(around: .now).first { $0.id.hasSuffix("/wg") }))
        await s.idle()
        #expect(http.sent.contains { $0.method == "GET" && $0.path.hasSuffix("/events/wg") })
        #expect(errors == 0 && refused == 0)
    }
}

private typealias F = GoogleAccountFixTests

/// The tests that sign in share `GoogleAuth`'s one waiting sign-in with `GoogleSignInTests`: they run in that serialized suite,
/// so two sign-ins never run at the same time.
extension GoogleSignInTests {
    @Test func cancelOnGooglesPageIsNoError() async {
        var errors: [String] = []
        let (g, composite) = F.accounts(http: F.server(), cancel: true)
        g.onError = { errors.append($0) }
        await F.signIn(g)
        #expect(errors.isEmpty && g.accounts.isEmpty && composite.google.isEmpty)
    }

    @Test func aSignInWithoutTheCalendarIsNotKept() async {
        var errors: [String] = []
        let tokens = MemoryTokenStore()
        let (g, _) = F.accounts(http: F.server(scope: "openid email https://www.googleapis.com/auth/calendar.calendarlist.readonly"), tokens: tokens)
        g.onError = { errors.append($0) }
        await F.signIn(g)
        #expect(errors == ["Horion needs access to your events. Connect again and allow it."])
        #expect(tokens.emails().isEmpty && g.accounts.isEmpty)
    }

    @Test func aSignInWithoutContactsConnectsAndSaysSo() async {
        var errors: [String] = []
        let tokens = MemoryTokenStore()
        let scope = "openid email https://www.googleapis.com/auth/calendar.events https://www.googleapis.com/auth/calendar.calendarlist.readonly"
        let (g, _) = F.accounts(http: F.server(scope: scope), tokens: tokens)
        g.onError = { errors.append($0) }
        await F.signIn(g)
        #expect(tokens.emails() == [F.mail] && g.accounts.map(\.email) == [F.mail])
        #expect(errors.first?.hasPrefix("Connected. Google did not allow access to your contacts") == true)
    }

    @Test func aFailedRevokeTellsTheUser() async {
        let (g, _) = F.accounts(http: F.server(revoke: (Data(), 503)))
        var failed: [String] = []
        g.onRevokeFailed = { failed.append($0) }
        await F.signIn(g)
        g.disconnect(F.mail)
        F.pump { !failed.isEmpty }
        #expect(failed == [F.mail] && g.accounts.isEmpty)
    }

    @Test func connectAgainFillsInTheAddress() async {
        var pages: [URL] = []
        let (g, _) = F.accounts(http: F.server()) { pages.append($0) }
        await F.signIn(g, reconnect: true)
        #expect(pages.count == 1 && FakeHTTPClient.Sent(method: "GET", url: pages[0], body: nil).query["login_hint"] == F.mail)
    }

    @Test func aRefreshThatEndsAfterRemoveDoesNotBringTheAccountBack() async throws {
        let gate = Gate()
        defer { gate.open() }   // a failed expectation must not leave threads waiting at the gate
        let tokens = MemoryTokenStore()
        let (g, _) = F.accounts(http: F.server(gate: gate), tokens: tokens)
        await F.signIn(g)
        try #require(tokens.emails() == [F.mail])
        let s = try #require(g.stores.first)
        // the first sync refreshes the token (it expired at once) and waits at the gate; Remove happens meanwhile
        g.disconnect(F.mail)
        gate.open()
        F.pump { s.inFlight == 0 }
        // the rotated token's save is a main-actor task: give it time to run
        for _ in 0..<10 { try? await Task.sleep(nanoseconds: 20_000_000); F.pump(for: 0.01) }
        #expect(tokens.emails().isEmpty && g.accounts.isEmpty)
    }
}

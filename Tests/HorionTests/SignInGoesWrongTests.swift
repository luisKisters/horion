import Testing
import Foundation
import HorionKit
@testable import Horion

private typealias F = GoogleAccountFixTests

/// HORION-91: the first minutes of a new user when something goes wrong. A fake Google and a fake browser only.
/// In the serialized suite of the other sign-in tests: they share the one waiting sign-in.
extension GoogleSignInTests {
    /// A client whose answers can wait or fail.
    struct Client: HTTPClient {
        let answer: @Sendable (URLRequest) async throws -> (Data, Int)
        func send(_ r: URLRequest) async throws -> (Data, Int) { try await answer(r) }
    }

    /// A new user whose browser answers with `redirect` and whose Google answers with `answer`.
    func user(redirect: String = "code=C1", tokens: MemoryTokenStore = MemoryTokenStore(), _ answer: @escaping @Sendable (URLRequest) async throws -> (Data, Int)) -> AppModel {
        let g = GoogleAccounts(config: GoogleConfig(clientID: F.clientID), tokens: tokens, http: Client(answer: answer))
        g.cacheURL = { _ in nil }
        g.openURL = { url in
            let state = self.query(url)["state"] ?? ""
            Task { @MainActor in _ = GoogleAuth.handleRedirect(URL(string: "com.googleusercontent.apps.1234-abc:/oauth2redirect?\(redirect)&state=\(state)")!) }
            return true
        }
        return AppModel(store: CompositeStore(base: DemoStore(authorization: .notDetermined)), options: LaunchOptions.parse(["Horion", "--onboarding", "--freeze-clock"]),
                        persist: false, services: Services(contacts: FakeContacts([:], access: .notDetermined), google: g))
    }

    nonisolated static func signedIn(_ mail: String) -> (Data, Int) {
        let payload = Data(#"{"email":"\#(mail)"}"#.utf8).base64EncodedString()
        return (Data(#"{"access_token":"A1","expires_in":3600,"refresh_token":"R1","id_token":"h.\#(payload).s"}"#.utf8), 200)
    }

    /// Every way the sign-in itself can fail: one sentence on the card, nothing waits, nothing is kept, and it is not said twice.
    @Test func aFailedSignInSaysWhyOnTheCard() async throws {
        let cases: [(redirect: String, answer: @Sendable (URLRequest) async throws -> (Data, Int), says: String)] = [
            ("code=C1", { _ in throw URLError(.notConnectedToInternet) }, "No connection to Google. Check your internet connection, then try again."),
            ("code=C1", { _ in throw URLError(.timedOut) }, "Google does not answer. Try again in a minute."),
            ("code=C1", { _ in (Data(), 503) }, "Google is busy right now. Try again in a minute."),
            ("code=C1", { _ in (Data(#"{"error":"admin_policy_enforced"}"#.utf8), 400) }, "Your organization does not let Horion use this account. Ask its admin, or use another account."),
            ("error=admin_policy_enforced", { _ in (Data(), 500) }, "Your organization does not let Horion use this account. Ask its admin, or use another account."),
            ("error=server_error", { _ in (Data(), 500) }, "Google did not finish the sign-in. Try again."),
        ]
        for c in cases {
            let m = user(redirect: c.redirect, c.answer)
            m.onboardingSignIn(); try await settle(m)
            #expect(m.services.google.connectProblem == c.says && m.onboarding == .signIn && m.toast == nil)
            #expect(m.services.google.accounts.isEmpty && !m.services.google.finishing && m.services.google.gaveUp)
        }
    }

    /// Google takes its time after the browser is done: the card no longer sends the user to the browser, and Cancel works.
    @Test func aSlowAnswerCanBeCancelled() async throws {
        let m = user { _ in try await Task.sleep(nanoseconds: 60_000_000_000); return (Data(), 200) }, g = m.services.google
        m.onboardingSignIn()
        try await waitOnMainLoop("the browser answered") { g.finishing }
        #expect(g.connectingLine == "Signing you in\u{2026}")
        g.cancelConnect(); try await settle(m)
        #expect(!g.finishing && g.gaveUp && g.connectProblem == nil && m.onboarding == .signIn)
    }

    /// The same account again changes nothing and says so. Another account than the one to connect again: both are named.
    @Test func theSameOrAnotherAccountIsSaid() async throws {
        let mail = Held("a@x.example"), revoked = Held(false)
        let tokens = MemoryTokenStore()
        let m = user(tokens: tokens) { r in
            if r.url == GoogleOAuth.tokenEndpoint {
                if String(decoding: r.httpBody ?? Data(), as: UTF8.self).contains("grant_type=refresh_token") { return (Data(#"{"error":"invalid_grant"}"#.utf8), 400) }
                return Self.signedIn(mail.value)
            }
            return revoked.value ? (Data(), 401) : (Data(#"{"items":[]}"#.utf8), 200)
        }
        let g = m.services.google
        func signIn(as address: String, asked: String? = nil) async throws {
            mail.value = address; m.toast = nil
            g.connect(loginHint: asked); try await settle(m)
            try await waitOnMainLoop("the sync ended") { g.isIdle }
        }
        try await signIn(as: "a@x.example"); try await signIn(as: "b@x.example")
        #expect(m.toast == nil && g.accounts.map(\.email) == ["a@x.example", "b@x.example"])
        try await signIn(as: "a@x.example")
        #expect(m.toast?.text == "a@x.example was connected already.")
        #expect(g.accounts.map(\.email) == ["a@x.example", "b@x.example"] && tokens.emails() == ["a@x.example", "b@x.example"], "the first account stays the first")
        // access taken away at Google
        revoked.value = true
        g.stores[0].sync(); try await waitOnMainLoop("the sign-out is known") { g.isIdle }
        g.refreshInfo()
        #expect(g.accounts[0].needsReconnect)
        try await signIn(as: "c@x.example", asked: "a@x.example")
        #expect(m.toast?.text == "You signed in as c@x.example. a@x.example is still signed out.")
        revoked.value = false
        try await signIn(as: "a@x.example", asked: "a@x.example")
        #expect(m.toast == nil && !g.accounts[0].needsReconnect && g.accounts.count == 3)
    }

    /// Signed in, but the first sync fails: the reason fits, and never speaks of events that are not there.
    @Test func aFirstSyncThatFailsSaysWhy() async throws {
        let quota = #"{"error":{"code":403,"message":"Rate Limit Exceeded","errors":[{"reason":"rateLimitExceeded"}]}}"#
        let list = try JSONEncoder().encode(GCalendarList(items: [GCalendarListEntry(id: "main", accessRole: "owner", primary: true)]))
        let cases: [(@Sendable () throws -> (Data, Int), String)] = [
            ({ throw URLError(.notConnectedToInternet) }, "No connection to Google. Horion tries again in a minute."),
            ({ throw URLError(.timedOut) }, "Google does not answer. Horion tries again in a minute."),
            ({ (Data(), 503) }, "Google is busy. Horion tries again in a minute."),
            ({ (Data(quota.utf8), 403) }, "Google is busy. Horion tries again in a minute."),
            ({ (Data(#"{"error":{"errors":[{"reason":"accessNotConfigured"}]}}"#.utf8), 403) }, "Google did not give the calendars (error 403). Horion tries again in a minute."),
            ({ (Data(), 403) }, "Google blocks Horion here. Ask this account\u{2019}s admin."),
        ]
        for (answer, says) in cases {
            let m = user { r in r.url == GoogleOAuth.tokenEndpoint ? Self.signedIn("a@x.example") : try answer() }
            m.onboardingSignIn(); try await settle(m)
            try await waitOnMainLoop("the sync ended") { m.services.google.isIdle }
            m.services.google.refreshInfo()
            let a = try #require(m.services.google.accounts.first)
            #expect(a.statusLine == says && a.gotNothing && m.onboarding == .ready)
            _ = m.onboardingKey(Self.enter)
            #expect(m.onboarding == nil, "the calendar opens anyway")
        }
        // the list came, then nothing more
        let m = user { r in
            if r.url == GoogleOAuth.tokenEndpoint { return Self.signedIn("a@x.example") }
            return r.url?.path.hasSuffix("/calendarList") == true ? (list, 200) : (Data(), 503)
        }
        m.onboardingSignIn(); try await settle(m)
        try await waitOnMainLoop("the sync ended") { m.services.google.isIdle }
        m.services.google.refreshInfo()
        #expect(m.services.google.accounts.first?.gotNothing == true)
    }

    /// Without Google: the calendars of this Mac. Without their permission: Google again.
    @Test func thereIsAWayOnWithoutGoogleAndBack() async throws {
        let m = user { _ in Self.signedIn("a@x.example") }
        #expect(!m.services.google.gaveUp, "offered only after a try")
        m.setMacCalendars(true)
        #expect(m.onboarding == nil && m.usesMacCalendars)
        m.continueWithGoogle(); try await settle(m)
        #expect(m.onboarding == .ready && m.usesMacCalendars && !m.services.google.gaveUp, "their setting stays")
    }
}

import Testing
import Foundation
import HorionKit
@testable import Horion

/// HORION-28: Google sign-in opens in the default browser (an injected `openURL`, not the system sheet that opens Safari) and
/// finishes when macOS hands Horion the redirect. PKCE and the state check stay. Tokens come from a fake server, never the network.
@MainActor
@Suite("Google sign-in in the default browser", .serialized)
struct GoogleSignInTests {
    let config = GoogleConfig(clientID: "1234-abc.apps.googleusercontent.com")

    /// The fake token endpoint: an id token for sam@example.com.
    func server() -> FakeHTTPClient {
        let payload = Data(#"{"email":"sam@example.com"}"#.utf8).base64EncodedString()
            .replacingOccurrences(of: "=", with: "").replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        let body = #"{"access_token":"A1","expires_in":3600,"refresh_token":"R1","id_token":"h.\#(payload).s"}"#
        return FakeHTTPClient { $0.url == GoogleOAuth.tokenEndpoint ? (Data(body.utf8), 200) : (Data(), 404) }
    }

    func query(_ url: URL) -> [String: String] { FakeHTTPClient.Sent(method: "GET", url: url, body: nil).query }

    func form(_ body: Data?) -> [String: String] {
        Dictionary(uniqueKeysWithValues: String(decoding: body ?? Data(), as: UTF8.self).split(separator: "&").map {
            let kv = $0.split(separator: "=", maxSplits: 1).map(String.init)
            return (kv[0], kv.count > 1 ? kv[1].removingPercentEncoding ?? kv[1] : "")
        })
    }

    @Test func theSignInPageOpensInTheBrowserAndOnlyItsRedirectFinishesIt() async throws {
        let http = server()
        var opened: [URL] = []
        var ignored: [Bool] = []
        let auth = GoogleAuth(config: config, http: http) { url in
            opened.append(url)
            let state = self.query(url)["state"] ?? ""
            Task { @MainActor in
                // no state, then a wrong state (a forged redirect): both are ignored and the sign-in keeps waiting
                ignored.append(GoogleAuth.handleRedirect(URL(string: "com.googleusercontent.apps.1234-abc:/oauth2redirect?code=X")!))
                ignored.append(GoogleAuth.handleRedirect(URL(string: "com.googleusercontent.apps.1234-abc:/oauth2redirect?code=X&state=other")!))
                #expect(GoogleAuth.handleRedirect(URL(string: "com.googleusercontent.apps.1234-abc:/oauth2redirect?code=C1&state=\(state)")!))
                // the sign-in got its answer: a second copy of the redirect is not taken
                ignored.append(GoogleAuth.handleRedirect(URL(string: "com.googleusercontent.apps.1234-abc:/oauth2redirect?code=C1&state=\(state)")!))
            }
            return true
        }
        let (email, tokens) = try await auth.signIn()
        #expect(email == "sam@example.com" && tokens.refresh_token == "R1")
        #expect(ignored == [false, false, false])
        // the Google sign-in page, with PKCE
        let page = try #require(opened.first)
        #expect(opened.count == 1 && page.host == "accounts.google.com")
        let q = query(page)
        #expect(q["redirect_uri"] == "com.googleusercontent.apps.1234-abc:/oauth2redirect" && q["code_challenge_method"] == "S256")
        // the code from the redirect, with the verifier whose challenge was on the page
        #expect(http.sent.count == 1)
        let f = form(http.sent.first?.body)
        #expect(f["code"] == "C1")
        #expect(PKCE.challenge(for: f["code_verifier"] ?? "") == q["code_challenge"])
    }

    /// The browser cannot say that the tab was closed: "Connect" pressed again opens the same page, and its redirect finishes it.
    @Test func connectAgainOpensTheWaitingSignInAgain() async throws {
        var opened: [URL] = []
        let auth = GoogleAuth(config: config, http: server()) { opened.append($0); return true }
        let signIn = Task { try await auth.signIn() }
        try await waitOnMainLoop("the page opened") { !opened.isEmpty }
        GoogleAuth.reopenWaiting()
        #expect(opened.count == 2 && opened[0] == opened[1])
        #expect(GoogleAuth.handleRedirect(URL(string: "com.googleusercontent.apps.1234-abc:/oauth2redirect?code=C&state=\(query(opened[0])["state"] ?? "")")!))
        #expect(try await signIn.value.email == "sam@example.com")
        GoogleAuth.reopenWaiting()
        #expect(opened.count == 2)
    }

    /// A continuation is never left behind: a second sign-in ends the waiting one as cancelled, and only its own redirect counts.
    @Test func aSecondSignInCancelsTheWaitingOne() async throws {
        var states: [String] = []
        let auth = GoogleAuth(config: config, http: server()) { states.append(self.query($0)["state"] ?? ""); return true }
        let first = Task { try await auth.signIn() }
        try await waitOnMainLoop("the page opened") { !states.isEmpty }
        let second = Task { try await auth.signIn() }
        await #expect(throws: GoogleAuth.AuthError.cancelled) { try await first.value }
        #expect(!GoogleAuth.handleRedirect(URL(string: "com.googleusercontent.apps.1234-abc:/oauth2redirect?code=C&state=\(states[0])")!))
        #expect(GoogleAuth.handleRedirect(URL(string: "com.googleusercontent.apps.1234-abc:/oauth2redirect?code=C&state=\(states[1])")!))
        #expect(try await second.value.email == "sam@example.com")
    }

    /// No browser opened the page: no redirect can come, so the sign-in ends with an error and nothing is left waiting.
    @Test func aPageThatDoesNotOpenEndsTheSignIn() async throws {
        var opened = 0
        let auth = GoogleAuth(config: config, http: server()) { _ in opened += 1; return false }
        await #expect(throws: GoogleAuth.AuthError.noBrowser) { try await auth.signIn() }
        GoogleAuth.reopenWaiting()
        #expect(opened == 1)
    }
}

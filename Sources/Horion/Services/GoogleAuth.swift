import Foundation
import AppKit
import Security
import HorionKit

/// Where refresh tokens live: the Keychain, one item per Google account. Tests and demo runs use `MemoryTokenStore`.
protocol TokenStore: AnyObject {
    func refreshToken(for email: String) -> String?
    /// False when the token could not be stored: the account is then not recorded.
    @discardableResult func save(refreshToken: String, for email: String) -> Bool
    func remove(_ email: String)
    /// The connected accounts, in the order they were added.
    func emails() -> [String]
}

final class KeychainTokenStore: TokenStore {
    let service: String
    private let orderKey = "googleAccounts"
    init(service: String = "com.luiskisters.horion.google") { self.service = service }

    func refreshToken(for email: String) -> String? {
        var out: AnyObject?
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: email,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    @discardableResult
    func save(refreshToken: String, for email: String) -> Bool {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: email]
        SecItemDelete(q as CFDictionary)
        var add = q
        add[kSecValueData as String] = Data(refreshToken.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        add[kSecAttrLabel as String] = "Horion Google account \(email)"
        // the account list only records an account whose token is in the Keychain
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else { Log.error(.auth, "keychain save failed", .n("status", Int(status))); return false }
        // a known account keeps its place: the first one gives the default calendar
        if !emails().contains(email) { UserDefaults.standard.set(emails() + [email], forKey: orderKey) }
        return true
    }

    func remove(_ email: String) {
        deleteToken(email)
        UserDefaults.standard.set(emails().filter { $0 != email }, forKey: orderKey)
    }

    /// The Keychain item alone: the account stays in the list.
    func deleteToken(_ email: String) {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: email] as CFDictionary)
    }

    func emails() -> [String] { UserDefaults.standard.stringArray(forKey: orderKey) ?? [] }
}

final class MemoryTokenStore: TokenStore {
    private var tokens: [(String, String)] = []
    func refreshToken(for email: String) -> String? { tokens.first { $0.0 == email }?.1 }
    var failsSaves = false
    @discardableResult
    func save(refreshToken: String, for email: String) -> Bool {
        guard !failsSaves else { return false }
        if let i = tokens.firstIndex(where: { $0.0 == email }) { tokens[i].1 = refreshToken } else { tokens.append((email, refreshToken)) }
        return true
    }
    func remove(_ email: String) { tokens.removeAll { $0.0 == email } }
    func emails() -> [String] { tokens.map(\.0) }
}

/// Access tokens for one account: refreshed with the refresh token when the cached one is about to expire.
actor GoogleTokenProvider {
    let clientID: String
    private(set) var refreshToken: String
    let http: HTTPClient
    /// Google sent a new refresh token (rotation): the caller stores it.
    let onRotate: @Sendable (String) -> Void
    /// Pause between retries (tests: zero).
    let retryDelay: UInt64
    private var access: (token: String, expires: Date)?

    init(clientID: String, refreshToken: String, http: HTTPClient, initial: GoogleOAuth.TokenResponse? = nil,
         retryDelay: UInt64 = 500_000_000, onRotate: @escaping @Sendable (String) -> Void = { _ in }) {
        self.clientID = clientID; self.refreshToken = refreshToken; self.http = http; self.onRotate = onRotate; self.retryDelay = retryDelay
        if let i = initial { access = (i.access_token, Date().addingTimeInterval(Double(i.expires_in ?? 3600) - 60)) }
    }

    /// A valid access token. Transport errors and 5xx are retried twice; `invalid_grant` (a revoked or expired refresh token) means
    /// the account must sign in again (`needsReconnect`) and is not retried.
    func token() async throws -> String {
        if let a = access, a.expires > Date() { return a.token }
        // calls run side by side: all wait for one refresh
        if let r = refreshing { return try await r.value }
        let r = Task { try await refresh() }
        refreshing = r
        defer { refreshing = nil }
        return try await r.value
    }
    private var refreshing: Task<String, Error>?

    private func refresh() async throws -> String {
        var r = URLRequest(url: GoogleOAuth.tokenEndpoint)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.timeoutInterval = GoogleAuth.patience
        r.httpBody = GoogleOAuth.refreshRequestBody(refreshToken: refreshToken, clientID: clientID)
        var attempt = 0
        while true {
            attempt += 1
            let answer: (Data, Int)
            do { answer = try await http.send(r) } catch {
                if attempt < 3 { try? await Task.sleep(nanoseconds: retryDelay); continue }
                Log.error(.auth, "token refresh failed", .error(error), .n("attempts", attempt))
                throw error
            }
            let (d, status) = answer
            if status >= 500 && attempt < 3 { try? await Task.sleep(nanoseconds: retryDelay); continue }
            if status == 200, let t = try? JSONDecoder().decode(GoogleOAuth.TokenResponse.self, from: d) {
                access = (t.access_token, Date().addingTimeInterval(Double(t.expires_in ?? 3600) - 60))
                if let rt = t.refresh_token, rt != refreshToken { refreshToken = rt; onRotate(rt) }
                Log.notice(.auth, "token refresh ok", .n("attempts", attempt))
                return t.access_token
            }
            let err = (try? JSONSerialization.jsonObject(with: d) as? [String: Any])?["error"] as? String
            if err == "invalid_grant" || status == 401 { Log.error(.auth, "token refresh refused, sign in again", .n("http", status)); throw GoogleCalendarAPI.APIError.needsReconnect }
            Log.error(.auth, "token refresh failed", .n("http", status), .n("attempts", attempt))
            throw GoogleCalendarAPI.APIError.status(status, String(decoding: d.prefix(200), as: UTF8.self))
        }
    }

    /// Google answered 401 to a call: the access token it used is no longer good (another call may have a new one by now).
    func dropAccess(_ used: String) { if access?.token == used { access = nil } }

    /// Remove account: the refresh token is revoked at Google. True when Google took it, or said the token was not valid anyway
    /// (400 `invalid_token`). False: the token may still work at Google (offline, a server error), so the user is told.
    func revoke() async -> Bool {
        var r = URLRequest(url: GoogleOAuth.revokeEndpoint)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.httpBody = GoogleOAuth.form(["token": refreshToken])
        do {
            let (d, status) = try await http.send(r)
            let err = (try? JSONSerialization.jsonObject(with: d) as? [String: Any])?["error"] as? String
            let ok = status == 200 || (status == 400 && err == "invalid_token")
            if ok { Log.notice(.auth, "token revoke", .n("http", status)) } else { Log.error(.auth, "token revoke refused", .n("http", status)) }
            return ok
        } catch { Log.error(.auth, "token revoke failed", .error(error)); return false }
    }
}

/// Sign-in in the default browser, with PKCE and a `state` check. Google redirects to the reversed-client-ID scheme, which
/// `scripts/build-app.sh` registers in Info.plist; macOS hands that URL to `AppDelegate`, which passes it to `handleRedirect`.
/// Returns the account's address and the tokens. Only runs in the real app with a client ID (`GoogleConfig`).
@MainActor
final class GoogleAuth {
    let config: GoogleConfig
    let http: HTTPClient
    /// Opens the sign-in page. The real app: the default browser. False: no page opened.
    let openURL: (URL) -> Bool

    init(config: GoogleConfig, http: HTTPClient, openURL: @escaping (URL) -> Bool = { NSWorkspace.shared.open($0) }) {
        self.config = config; self.http = http; self.openURL = openURL
    }

    enum AuthError: Error, Equatable { case noClientID, cancelled, noBrowser, noCode, blocked, tokenExchange(Int), noEmail }

    /// How long Google may take to answer a sign-in: the user waits for it.
    nonisolated static let patience: TimeInterval = 20

    /// The one sign-in that waits for Google's redirect.
    private static var waiting: (state: String, reopen: () -> Void, cont: CheckedContinuation<URL, Error>)?

    /// "Connect" pressed again while a sign-in waits: the browser cannot tell Horion that the tab was closed. Opens the same page
    /// again, so the old tab and the new one both finish the same sign-in.
    static func reopenWaiting() { waiting?.reopen() }

    /// Cancel in Horion: the tab was closed, or the user changed their mind. Its late redirect is ignored.
    static func cancelWaiting() { waiting?.cont.resume(throwing: AuthError.cancelled); waiting = nil }

    /// What went wrong and what to do now.
    static func problem(_ e: Error) -> String {
        switch e {
        case AuthError.noBrowser: "Your browser did not open. Choose a default browser in System Settings, then try again."
        case AuthError.blocked: "Your organization does not let Horion use this account. Ask its admin, or use another account."
        case let e as URLError where e.code == .timedOut: "Google does not answer. Try again in a minute."
        case is URLError: "No connection to Google. Check your internet connection, then try again."
        case AuthError.tokenExchange(let code) where code >= 500: "Google is busy right now. Try again in a minute."
        default: "Google did not finish the sign-in. Try again."
        }
    }

    /// A URL that macOS opened Horion with. True when it is the redirect the waiting sign-in expects (its state). Other URLs are
    /// ignored and the sign-in keeps waiting.
    static func handleRedirect(_ url: URL) -> Bool {
        guard let w = waiting,
              URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "state" })?.value == w.state
        else { return false }
        waiting = nil
        w.cont.resume(returning: url)
        return true
    }

    /// `loginHint`: the address Google's page fills in ("Connect again").
    /// `answered`: the browser is done and Google is asked for the tokens.
    func signIn(loginHint: String? = nil, answered: () -> Void = {}) async throws -> (email: String, tokens: GoogleOAuth.TokenResponse) {
        guard let clientID = config.clientID else { throw AuthError.noClientID }
        let verifier = PKCE.verifier()
        let state = PKCE.verifier()
        guard let url = GoogleOAuth.authorizationURL(clientID: clientID, challenge: PKCE.challenge(for: verifier), state: state, loginHint: loginHint)
        else { throw AuthError.noClientID }
        let redirect: URL = try await withCheckedThrowingContinuation { cont in
            // never two waiting sign-ins (`GoogleAccounts` reopens the waiting one instead)
            Self.waiting?.cont.resume(throwing: AuthError.cancelled)
            Self.waiting = (state, { [openURL] in _ = openURL(url) }, cont)
            // no page opened: no redirect can come, so the sign-in ends here (else "Connecting" would never end)
            if !openURL(url) {
                Self.waiting = nil
                cont.resume(throwing: AuthError.noBrowser)
            }
        }
        // Cancel on Google's page: the user changed their mind, which is not an error
        if GoogleOAuth.wasCancelled(redirect, state: state) { throw AuthError.cancelled }
        guard let code = GoogleOAuth.code(from: redirect, state: state) else { throw GoogleOAuth.isBlocked(redirect.query ?? "") ? AuthError.blocked : .noCode }
        answered()
        var r = URLRequest(url: GoogleOAuth.tokenEndpoint)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.timeoutInterval = Self.patience
        r.httpBody = GoogleOAuth.tokenRequestBody(code: code, verifier: verifier, clientID: clientID)
        let (d, status) = try await http.send(r)
        guard status == 200, let t = try? JSONDecoder().decode(GoogleOAuth.TokenResponse.self, from: d) else {
            throw GoogleOAuth.isBlocked(String(decoding: d, as: UTF8.self)) ? AuthError.blocked : .tokenExchange(status)
        }
        guard let email = t.id_token.flatMap(GoogleOAuth.email(fromIDToken:)) else { throw AuthError.noEmail }
        return (email, t)
    }
}

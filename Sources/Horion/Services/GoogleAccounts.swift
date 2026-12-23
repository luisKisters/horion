import Foundation
import AppKit
import Observation
import HorionKit

/// One connected Google account as Settings shows it.
struct GoogleAccountInfo: Equatable {
    var email: String
    var accountID: String
    var calendarCount: Int
    var peopleCount: Int
    var lastSync: Date?
    var error: String?
    var needsReconnect = false
    /// The Keychain did not give the account's sign-in back (a new build of the app, or a denied prompt).
    var tokenUnreadable = false
    /// The first sync did not work: no calendar's events are here.
    var gotNothing = false
    var isBlocked: Bool { error == GoogleStore.blockedText }
    var statusLine: String {
        if tokenUnreadable { return "Horion could not open the saved sign-in. Connect it again to keep syncing." }
        if needsReconnect { return "Google signed this account out. Connect it again to keep syncing." }
        if let error { return error }
        let cals = "\(calendarCount) calendar\(calendarCount == 1 ? "" : "s")"
        return lastSync == nil ? "Getting your calendars…" : cals
    }
}

/// Connected Google accounts (v4 Phase 8b): sign-in, the Keychain, one `GoogleStore` each inside the app's `CompositeStore`, and the
/// sync schedule (every 60 s, when the window becomes active, ⌘R). Without a client ID nothing here reaches Google.
@MainActor @Observable
final class GoogleAccounts {
    let config: GoogleConfig
    @ObservationIgnored let tokens: TokenStore
    @ObservationIgnored let http: HTTPClient
    @ObservationIgnored private(set) weak var composite: CompositeStore?
    /// "Connect Google account" was pressed without a client ID: Settings shows what is missing.
    var showsClientIDNote = false
    private(set) var accounts: [GoogleAccountInfo] = []
    private(set) var connecting = false
    /// The last sign-in of this run failed or was cancelled (true from its start: a card reads it once the sign-in is over).
    private(set) var gaveUp = false
    /// The browser is done, Google's answer is on the way.
    private(set) var finishing = false
    var connectingLine: String { finishing ? "Signing you in\u{2026}" : "Finish in your browser" }
    /// Why the last sign-in did not work and what to do, until the next one starts. Cancel is no problem.
    var connectProblem: String?
    @ObservationIgnored var onError: ((String) -> Void)?
    @ObservationIgnored var onInsertFailed: ((CalendarEvent, String) -> Void)?
    /// Every finished Google request, newest last (the demo shows it as a debug line).
    @ObservationIgnored var onRequest: ((String) -> Void)?
    /// Remove could not make Google end the account's access (offline, an error, or a token the Keychain did not give back).
    @ObservationIgnored var onRevokeFailed: ((String) -> Void)?
    /// Opens the sign-in page (tests: a fake browser).
    @ObservationIgnored var openURL: (URL) -> Bool = { NSWorkspace.shared.open($0) }
    /// Where an account's disk cache lives (tests: a temporary folder).
    @ObservationIgnored var cacheURL: (String) -> URL? = { GoogleStore.cacheURL(for: $0) }
    /// Accounts whose refresh token the Keychain did not give back: listed with "Connect again", no request reaches Google.
    @ObservationIgnored private var unreadable: Set<String> = []
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored var zone: TimeZone = .current
    @ObservationIgnored private var peopleCounts: [String: Int] = [:]

    init(config: GoogleConfig, tokens: TokenStore, http: HTTPClient) {
        self.config = config; self.tokens = tokens; self.http = http
    }

    /// The app's store: Google accounts join it. Restores the accounts the Keychain knows (real app only).
    func attach(_ c: CompositeStore, zone: TimeZone, restore: Bool) {
        composite = c
        self.zone = zone
        if restore, let id = config.clientID {
            for mail in tokens.emails() {
                if let rt = tokens.refreshToken(for: mail) {
                    add(makeStore(email: mail, provider: provider(clientID: id, email: mail, refreshToken: rt), cache: cacheURL(mail)))
                } else {
                    // kept, not skipped: Settings shows it with "Connect again", and Remove can delete its cache
                    Log.error(.auth, "token unreadable, connect again", .id(mail))
                    unreadable.insert(mail)
                    add(GoogleStore(email: mail, api: GoogleCalendarAPI(http: http, token: { throw GoogleCalendarAPI.APIError.needsReconnect }),
                                    zone: zone, cacheURL: cacheURL(mail)))
                }
            }
        }
        refreshInfo()
    }

    @ObservationIgnored private var providers: [String: GoogleTokenProvider] = [:]

    /// A token provider whose rotated refresh tokens go back to the token store.
    private func provider(clientID: String, email: String, refreshToken: String, initial: GoogleOAuth.TokenResponse? = nil) -> GoogleTokenProvider {
        GoogleTokenProvider(clientID: clientID, refreshToken: refreshToken, http: http, initial: initial) { [weak self] rt in
            Task { @MainActor in
                // only the account's current provider holds `rt`: a refresh that ends after Remove must not bring the account back
                guard let self, let p = self.providers[email], await p.refreshToken == rt, self.providers[email] === p else {
                    Log.notice(.auth, "rotated token dropped", .id(email)); return
                }
                if !self.tokens.save(refreshToken: rt, for: email) { Log.error(.auth, "rotated token not saved", .id(email)) }
            }
        }
    }

    private func makeStore(email: String, provider: GoogleTokenProvider, cache: URL?, http override: HTTPClient? = nil) -> GoogleStore {
        providers[email] = provider
        let api = GoogleCalendarAPI(http: override ?? http, token: { try await provider.token() }, dropToken: { await provider.dropAccess($0) })
        return GoogleStore(email: email, api: api, zone: zone, cacheURL: cache)
    }

    private func add(_ s: GoogleStore) {
        // "Connect again" replaces the account's old store: its late answers must not write the shared cache file
        composite?.google.first { $0.email.lowercased() == s.email.lowercased() && $0 !== s }?.isClosed = true
        s.onError = { [weak self] m in self?.onError?(m) }
        s.onRefused = { [weak self] in self?.writeErrors += 1 }
        s.onInsertFailed = { [weak self] e, temp in self?.onInsertFailed?(e, temp) }
        s.onRequest = { [weak self] line in self?.onRequest?(line) }
        composite?.add(s)
        s.sync()
        loadPeople(s)
        refreshInfo()
    }

    // MARK: People (Phase 8c)

    @ObservationIgnored private var peopleByAccount: [String: [Teammate]] = [:]
    @ObservationIgnored private var readingPeople: Set<String> = []
    /// Google contacts of every account, merged (the first account wins for an address).
    @ObservationIgnored var onPeople: (([Teammate]) -> Void)?

    /// Reads the account's contacts and other contacts (People API) in the background.
    func loadPeople(_ s: GoogleStore) {
        guard readingPeople.insert(s.email).inserted else { return }
        let api = GooglePeopleAPI(http: s.api.http, token: s.api.token)
        let email = s.email
        s.track(+1)
        Task.detached {
            let r: [Teammate]?
            do { r = try await api.people() }
            catch GoogleCalendarAPI.APIError.status(403, _) { Log.notice(.google, "people not granted", .id(email)); r = [] }      // asking again changes nothing
            catch { Log.error(.google, "people read failed", .id(email), .error(error)); r = nil }
            s.deliver { [weak self] in
                s.track(-1)
                self?.readingPeople.remove(email)
                guard let self, !s.isClosed, let r else { return }
                self.peopleByAccount[email] = r
                self.peopleCounts[email] = r.count
                self.onPeople?(PeopleMapping.merge(self.stores.map(\.email).compactMap { self.peopleByAccount[$0] }))
                self.refreshInfo()
            }
        }
    }

    /// "Connect again" after Google refused the refresh token: the same sign-in, with the address filled in on Google's page.
    func reconnect(_ email: String) { connect(loginHint: email) }

    /// "Connect Google account". Without a client ID: explains and does nothing else.
    func connect(loginHint: String? = nil) {
        guard config.clientID != nil else { showsClientIDNote = true; onError?("A Google client ID is needed first"); return }
        // the browser cannot tell Horion that the user closed the sign-in tab: open the waiting sign-in's page again
        guard !connecting else { GoogleAuth.reopenWaiting(); return }
        connecting = true; gaveUp = true
        connectProblem = nil
        let auth = GoogleAuth(config: config, http: http, openURL: openURL)
        connectTask = Task { @MainActor in
            defer { connecting = false; finishing = false }
            do {
                let (email, t) = try await auth.signIn(loginHint: loginHint) { finishing = true }
                guard !Task.isCancelled else { return }
                guard let rt = t.refresh_token, let id = config.clientID else { Log.error(.auth, "sign-in: no refresh token"); fail(GoogleAuth.problem(GoogleAuth.AuthError.noCode)); return }
                // the consent page lets the user untick a permission: without the calendars the account cannot work
                let missing = GoogleOAuth.missingAccess(granted: t.scope)
                if let missing, missing.blocks { Log.error(.auth, "sign-in: calendar access not granted"); fail(missing.text); return }
                guard tokens.save(refreshToken: rt, for: email) else {
                    Log.error(.auth, "sign-in: token not saved", .id(email))
                    fail("Your Mac did not save the sign-in. Unlock your login keychain in Keychain Access, then try again."); return
                }
                Log.notice(.auth, "sign-in ok", .id(email)); gaveUp = false
                let said = missing?.text ?? note(signedIn: email, asked: loginHint)
                unreadable.remove(email)
                add(makeStore(email: email, provider: provider(clientID: id, email: email, refreshToken: rt, initial: t), cache: cacheURL(email)))
                if missing != nil { Log.notice(.auth, "sign-in: contacts not granted") }
                if let said { onError?(said) }
            } catch {
                if error as? GoogleAuth.AuthError == .cancelled || Task.isCancelled { Log.notice(.auth, "sign-in cancelled"); return }
                Log.error(.auth, "sign-in failed", .error(error)); fail(GoogleAuth.problem(error))
            }
        }
    }
    @ObservationIgnored private var connectTask: Task<Void, Never>?

    /// The sign-in worked, but not as asked: an account that is here already, or another one than the one to connect again.
    private func note(signedIn email: String, asked: String?) -> String? {
        func known(_ m: String) -> GoogleAccountInfo? { accounts.first { $0.email.lowercased() == m.lowercased() } }
        if let asked, asked.lowercased() != email.lowercased(), known(asked)?.needsReconnect == true { return "You signed in as \(email). \(asked) is still signed out." }
        return known(email)?.needsReconnect == false ? "\(email) was connected already." : nil
    }

    private func fail(_ why: String) { connectProblem = why; onError?(why) }

    /// Cancel in Horion while a sign-in waits for the browser or for Google's answer.
    func cancelConnect() { connectTask?.cancel(); GoogleAuth.cancelWaiting() }

    /// Demo runs and snapshots: sam.rivera@example.com, answered by `DemoGoogleServer` through a fake HTTP client.
    @discardableResult
    func connectDemo(http client: FakeHTTPClient? = nil) -> GoogleStore {
        let client = client ?? DemoGoogleServer().client
        let s = makeStore(email: DemoGoogleServer.email, provider: GoogleTokenProvider(clientID: "demo", refreshToken: "demo", http: client,
                                                                                         initial: .init(access_token: "demo", expires_in: 3600)),
                          cache: nil, http: client)
        add(s)
        return s
    }

    /// Remove account: the refresh token is revoked at Google first, then the store stops (no more cache writes), its cache goes and
    /// the Keychain item goes. When Google did not take the revoke, `onRevokeFailed` tells the user.
    func disconnect(_ email: String) {
        if let p = providers.removeValue(forKey: email) {
            let s = composite?.google.first { $0.email == email }
            s?.track(+1)
            Task.detached { [weak self] in
                let ok = await p.revoke()
                s?.deliver { s?.track(-1); if !ok { self?.onRevokeFailed?(email) } }
            }
        }
        // the Keychain did not give the token back, so Horion cannot revoke it (told last: the dialog waits)
        let unrevoked = unreadable.remove(email) != nil
        if let s = composite?.google.first(where: { $0.email == email }) { s.isClosed = true; s.deleteCache() }
        composite?.remove(email: email)
        URLCache.shared.removeAllCachedResponses()      // answers that a version before HORION-89 left on disk
        tokens.remove(email)
        peopleCounts[email] = nil
        peopleByAccount[email] = nil
        onPeople?(PeopleMapping.merge(stores.compactMap { peopleByAccount[$0.email] }))
        refreshInfo()
        if unrevoked { onRevokeFailed?(email) }
    }

    /// Re-reads the stores (after a sync).
    func refreshInfo() {
        let a = (composite?.google ?? []).filter { !$0.isClosed }.map {
            GoogleAccountInfo(email: $0.email, accountID: $0.accountID, calendarCount: $0.accounts.first?.calendars.count ?? 0,
                              peopleCount: peopleCounts[$0.email] ?? 0, lastSync: $0.lastSync, error: $0.lastError,
                              needsReconnect: $0.needsReconnect || unreadable.contains($0.email), tokenUnreadable: unreadable.contains($0.email),
                              gotNothing: $0.syncs.isEmpty && $0.lastError != nil && !$0.needsReconnect)
        }
        if a != accounts { accounts = a }
    }

    var stores: [GoogleStore] { composite?.google ?? [] }

    /// Tests: every request has come back.
    var isIdle: Bool { stores.allSatisfy { $0.inFlight == 0 } }
    /// A write to Google is still on the way (quit waits for it).
    var isWriting: Bool { stores.contains { $0.isWriting } }
    /// Writes Google refused so far: quit stays when one is refused while it waits.
    @ObservationIgnored private(set) var writeErrors = 0

    /// Every 60 s and whenever the app becomes active (⌘R goes through `CalendarStore.refresh`).
    func startPolling() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.syncAll() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.syncAll() }
        }
    }

    /// An account whose token the Keychain did not give back waits for "Connect again".
    func syncAll() {
        for s in stores where !unreadable.contains(s.email) {
            s.sync()
            if peopleByAccount[s.email] == nil, !s.needsReconnect { loadPeople(s) }      // offline at the start, for example
        }
    }
}
